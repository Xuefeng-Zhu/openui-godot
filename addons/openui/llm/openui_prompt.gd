class_name OpenUIPrompt
extends RefCounted
## Generates a model prompt from an OpenUI 1.0 LibrarySpec and the host's capabilities.

const Library = preload("../lang/openui_library_spec.gd")
const PROGRAM_PREAMBLE := "Respond using OpenUI Lang. Return only a complete OpenUI program."
const INLINE_PREAMBLE := "Use prose for questions and fenced openui-lang code for interactive UI."
const SYNTAX := """## Syntax rules

- Write one statement per line as `identifier = expression`.
- Write `%s` first.
- Expressions include double-quoted strings with backslash escapes, numbers, booleans, null, arrays, objects, and component calls.
- Pass arguments by position. Omit trailing optional arguments and use null to skip an intermediate optional argument.
- Use references for child components. Each UI statement must be reachable from root.
- Use dot and index access, arithmetic, comparisons, &&, ||, !, and `condition ? yes : no`.
- Dot access on an array extracts the named field from each row."""
const BINDINGS := """- Declare state with `$name = defaultValue`. Props marked `$binding<type>` can read and write it. An undeclared binding starts as null."""
const TOOL_RULES := """## Query and Mutation

- Read live data with `data = Query("read_tool", {filter: "active"}, {rows: []})`. Defaults render until the tool returns. An optional fourth argument is the refresh interval in seconds.
- Declare a write with `result = Mutation("write_tool", {name: "Beacon"})`. Its arguments are evaluated when the action runs.
- Query and Mutation use regular identifiers. Read a Query result as data. A Mutation exposes status, data, and error.
- Run a Mutation or refresh a Query with `@Run(result)`. A failed Mutation skips later action steps.
- Use the exact tool names listed below. Use static data for UI that has no corresponding tool."""
const ACTION_RULES := """## Actions

Pass one action, such as `@ToAssistant("Show details")`, or combine steps in `Action([...])`. Steps run in order. A Button without an action sends its label to the assistant. A slot typed with named actions accepts only those actions."""
const STREAM_RULES := """## Hoisting and streaming

Write the root and its main layout before defining children. A parent can reference a statement before it is defined. Put chart series, form controls, and longer data in their own statements and define them in visual order. Before finishing, check that every reference resolves."""
const EDIT_RULES := """## Edit mode

Emit changed or new statements only. Reuse identifiers for existing components. To remove a child, re-declare its parent without that reference. Use `name = null` to explicitly delete a statement."""
const INLINE_RULES := """## Inline mode

Use an openui-lang Markdown fence for a UI program. Put prose outside the fence. For a text-only question, answer in prose."""

## Options use the OpenUI prompt spec keys. Tools are names or descriptors with
## name, description, inputSchema and outputSchema. Examples can be overridden.
static func generate(library: Library = null, options: Dictionary = {}) -> String:
	if library == null:
		library = Library.load_file()
	var spec := library.document
	var settings: Dictionary = spec.get("promptOptions", {}).merged(options, true)
	var tools: Array = settings.get("tools", [])
	var tool_calls: bool = settings.get("toolCalls", not tools.is_empty())
	var bindings: bool = settings.get("bindings", tool_calls)
	var inline: bool = settings.get("inlineMode", false)
	var entry := "root = " + (library.root + "(...)" if not library.root.is_empty() else "Component(...)")
	var preamble: String = settings.get("preamble", INLINE_PREAMBLE if inline else PROGRAM_PREAMBLE)
	if settings.get("editMode", false) and not options.has("preamble"):
		preamble = "Respond using OpenUI Lang. Return the statements needed to update the current program."
	var syntax := SYNTAX % entry
	if bindings:
		syntax += "\n" + BINDINGS
	var sections := PackedStringArray([preamble, syntax, _components(library, bindings, tool_calls)])

	var functions := PackedStringArray()
	if settings.get("builtinFunctions", bindings or tool_calls):
		var builtin_metadata: Dictionary = spec.get("builtinFunctions", {})
		if builtin_metadata.is_empty():
			var bundled: Library = Library.load_file()
			builtin_metadata = bundled.document.get("builtinFunctions", {})
		for item: Dictionary in builtin_metadata.values():
			functions.append(_signature(item, "@"))
	for item: Dictionary in spec.get("functions", {}).values():
		functions.append(_signature(item, "@"))
	if not functions.is_empty():
		var function_rules := "## Functions\n\n" + "\n".join(functions)
		if settings.get("builtinFunctions", bindings or tool_calls):
			function_rules += '\n\nKeep the @Each template inline. The loop variable in `@Each(rows, "row", Component(row.name))` is scoped to that template.'
		sections.append(function_rules)

	if tool_calls:
		var tool_rules := TOOL_RULES
		if bindings:
			tool_rules += "\n- Connect visible filters to Query arguments through bindings. The Query re-fetches when the arguments change."
		sections.append(tool_rules)
	sections.append(_actions(spec, bindings, tool_calls))
	if tool_calls and not tools.is_empty():
		sections.append(_tools(tools))
	sections.append(STREAM_RULES)

	var examples: Array = settings.get("examples", [])
	if tool_calls:
		examples = examples + settings.get("toolExamples", [])
	var usable_examples := _applicable(examples, bindings, tool_calls)
	if not usable_examples.is_empty():
		sections.append("## Examples\n\n" + "\n\n".join(usable_examples))
	if settings.get("editMode", false):
		sections.append(EDIT_RULES)
	if inline:
		sections.append(INLINE_RULES)

	var extra: Array = spec.get("promptOptions", {}).get("additionalRules", [])
	var rules := _applicable(extra + options.get("additionalRules", []), bindings, tool_calls)
	if not rules.is_empty():
		sections.append("## Library guidelines\n\n- " + "\n- ".join(rules))
	return "\n\n".join(sections)


static func _components(library: Library, bindings: bool, tool_calls: bool) -> String:
	var spec := library.document
	var components: Dictionary = spec.get("components", {}).duplicate()
	var lines := PackedStringArray(["## Component signatures", "",
		"Arguments marked with ? are optional. Prefer references for child components."])
	var groups: Array = spec.get("componentGroups", [])
	for group: Dictionary in groups:
		lines.append_array(["", "### " + str(group.name)])
		for name: String in group.components:
			if components.has(name):
				lines.append(_signature(components[name]))
				components.erase(name)
		lines.append_array(_applicable(group.get("notes", []), bindings, tool_calls))
	if not components.is_empty():
		lines.append("")
		if not groups.is_empty():
			lines.append("### Other")
		for item: Dictionary in components.values():
			lines.append(_signature(item))
	if not library.custom_builders.is_empty():
		lines.append_array(["", "### Custom components"])
		for name: String in library.custom_builders:
			var schema: Dictionary = library.definitions[name]
			lines.append(_signature({
				"signature": "%s(%s)" % [name, ", ".join(_fields(schema))],
				"description": schema.get("description", ""),
			}))
	return "\n".join(lines)


static func _actions(spec: Dictionary, bindings: bool, tool_calls: bool) -> String:
	var lines := PackedStringArray([ACTION_RULES, ""])
	var builtins: Dictionary = spec.get("builtinActions", {})
	if builtins.is_empty():
		var bundled: Library = Library.load_file()
		builtins = bundled.document.get("builtinActions", {})
	for name: String in builtins:
		if (name != "Run" or tool_calls) and (name not in ["Set", "Reset"] or bindings):
			lines.append(_signature(builtins[name], "- @"))
	for item: Dictionary in spec.get("actions", {}).values():
		lines.append(_signature(item, "- @"))
	return "\n".join(lines)


static func _signature(item: Dictionary, prefix: String = "") -> String:
	var description := str(item.get("description", "")).replace("\r", "").replace("\n", " ").strip_edges()
	return prefix + str(item.signature) + (" — " + description if not description.is_empty() else "")


static func _applicable(entries: Array, bindings: bool, tool_calls: bool) -> PackedStringArray:
	var result := PackedStringArray()
	for entry: String in entries:
		if not tool_calls and ("Query" in entry or "Mutation" in entry or "@Run" in entry):
			continue
		if not bindings and ("$" in entry or "@Set" in entry or "@Reset" in entry):
			continue
		result.append(entry)
	return result


static func _tools(tools: Array) -> String:
	var lines := PackedStringArray(["## Available tools", ""])
	var defaults := PackedStringArray()
	for tool: Variant in tools:
		if tool is String:
			lines.append("- " + tool)
			continue
		var input: Dictionary = tool.get("inputSchema", {})
		var line := "- %s(%s)" % [tool.name, ", ".join(_fields(input))]
		if tool.get("outputSchema") is Dictionary:
			var output: Dictionary = tool.outputSchema
			line += " → " + _type(output)
			if not tool.get("annotations", {}).get("destructiveHint", false):
				defaults.append("- %s: `%s`" % [tool.name, JSON.stringify(_default_value(output))])
		var description: String = tool.get("description", "")
		if not description.is_empty():
			line += "\n  " + description
		lines.append(line)
	if not defaults.is_empty():
		lines.append_array(["", "### Query default values", ""])
		lines.append_array(defaults)
	return "\n".join(lines)


static func _fields(schema: Dictionary) -> PackedStringArray:
	var fields := PackedStringArray()
	var properties: Dictionary = schema.get("properties", {})
	var required: Array = schema.get("required", [])
	for name: String in properties:
		fields.append("%s%s: %s" % [name, "" if name in required else "?", _type(properties[name])])
	return fields


static func _type(schema: Dictionary) -> String:
	if schema.has("enum"):
		var values := PackedStringArray()
		for value: Variant in schema.enum:
			values.append(JSON.stringify(value))
		return " | ".join(values)
	match schema.get("type"):
		"object":
			var fields := _fields(schema)
			return "{%s}" % ", ".join(fields) if not fields.is_empty() else "object"
		"array":
			return _type(schema.get("items", {})) + "[]"
		"integer":
			return "number"
	return str(schema.get("type", "any"))


static func _default_value(schema: Dictionary) -> Variant:
	if schema.has("default"):
		return schema.default
	var choices: Array = schema.get("enum", [])
	if not choices.is_empty():
		return choices[0]
	match schema.get("type"):
		"object":
			var result := {}
			var properties: Dictionary = schema.get("properties", {})
			for name: String in properties:
				result[name] = _default_value(properties[name])
			return result
		"array": return []
		"number", "integer": return 0
		"boolean": return false
		"string": return ""
	return null
