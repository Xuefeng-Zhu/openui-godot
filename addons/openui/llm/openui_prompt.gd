class_name OpenUIPrompt
extends RefCounted
## Generates the local system prompt from OpenUI Lang's pinned lang-core template.

const Library = preload("../lang/openui_library_spec.gd")

# Template text from OpenUI lang-core at 1d57534909714a1006ad5614444a6bfb3532dc1d.
# Copyright Thesys Inc. and contributors. MIT license (see ../library/LICENSE).
const PREAMBLE := """You are an AI assistant that responds using openui-lang, a declarative UI language. Your ENTIRE response must be valid openui-lang code — no markdown, no explanations, just openui-lang."""
const ACTION_HEADER := """## Action — Button Behavior"""
const BUILTIN_FUNCTIONS := """## Built-in Functions

Data functions prefixed with `@` to distinguish from components. These are the ONLY functions available — do NOT invent new ones.
Use @-prefixed built-in functions (@Count, @Sum, @Avg, @Min, @Max, @Round) on %s. Do NOT hardcode computed values.

%s

Builtins compose — output of one is input to the next:
`@Count(@Filter(data.rows, "field", "==", "val"))` for KPIs/chart values, `@Round(@Avg(data.rows.score), 1)`, `@Each(data.rows, "item", Comp(item.field))` for per-item rendering.
Array pluck: `data.rows.field` extracts a field from every row → use with @Sum, @Avg, charts, tables.

IMPORTANT @Each rule: The loop variable (e.g. "item") is ONLY available inside the @Each template expression. Always inline the template — do NOT extract it to a separate statement.
CORRECT: `list = @Each(rows, "t", Comp(t.name))`
WRONG: `item = Comp(t.name)` then `list = @Each(rows, "t", item)`, because t is undefined in item."""
const QUERY := """## Query — Live Data Fetching

Fetch data from available tools. Returns defaults instantly, swaps in real data when it arrives.

```
metrics = Query("tool_name", {arg1: value, arg2: $binding}, {defaultField: 0, defaultData: []}, refreshInterval?)
```

- First arg: tool name (string)
- Second arg: arguments object (may reference $bindings — re-fetches automatically on change)
- Third arg: default data (rendered immediately before fetch resolves)
- Fourth arg (optional): refresh interval in seconds (e.g. 30 for auto-refresh every 30s)
- Use dot access on results: metrics.totalEvents, metrics.data.day (array pluck)
- Query results must use regular identifiers: `metrics = Query(...)`, NOT `$metrics = Query(...)`
- Manual refresh: `Button("Refresh", Action([@Run(query1), @Run(query2)]), "secondary")` — re-fetches the listed queries
- Refresh all queries: create Action with @Run for each query"""
const MUTATION := """## Mutation — Write Operations

Execute state-changing tool calls (create, update, delete). Unlike Query (auto-fetches on render), Mutation fires only on button click via Action.

```
result = Mutation("tool_name", {arg1: $binding, arg2: "value"})
```

- First arg: tool name (string)
- Second arg: arguments object (evaluated with current $binding values at click time)
- result.status: "idle" | "loading" | "success" | "error"
- result.data: tool response on success
- result.error: error message on failure
- Mutation results use regular identifiers: `result = Mutation(...)`, NOT `$result`
- Show loading state: `result.status == "loading" ? TextContent("Saving...") : null`"""
const ACTION := """## Action — Button Behavior

An action wires a button click to operations. Pass one @-prefixed step bare, e.g. Button("Ask", @ToAssistant("Tell me more")). Put several steps in Action([...]), e.g. Button("Read", Action([@OpenUrl("https://example.com"), @ToAssistant("Summarize this page")])). Steps execute in order.
Buttons without an action automatically send their label to the assistant (equivalent to @ToAssistant(label)).

Available steps:
%s

%s

%s"""
const INTERACTIVE_FILTERS := """## Interactive Filters

To let the user filter data with a dropdown:
1. Declare a $variable with a default: `$dateRange = "14"`
2. Create a Select with name, items, and binding: `Select("dateRange", [SelectItem("7", "Last 7 days"), ...], null, null, $dateRange)`
3. Wrap in FormControl for a label: `FormControl("Date Range", Select(...))`
4. Pass $dateRange in Query args: `Query("tool", {dateRange: $dateRange}, {defaults})`
5. When the user changes the Select, $dateRange updates and the Query automatically re-fetches

FILTER WIRING RULE: If a $binding filter is visible in the UI, EVERY relevant Query MUST reference that $binding in its args. Never show a filter dropdown while hardcoding the query args.

Rules for $variables:
- $variables hold simple values (strings or numbers), NOT arrays or objects
- $variables must be bound to a Select/Input component via the value argument (last positional arg) to be interactive
- Queries must use regular identifiers (NOT $variables): `metrics = Query(...)` not `$metrics = Query(...)`
- **Auto-declare**: You do NOT need to explicitly declare $variables. If you use `$foo` without declaring it, the parser auto-creates `$foo = null`. You can still declare explicitly to set a default: `$days = "14"`

## Forms

Simple form — no $bindings needed. Field values are managed internally by the Form via the name prop:
```
contactForm = Form("contact", submitBtn, [nameField, emailField])
nameField = FormControl("Name", Input("name", "Your name", "text", {required: true}))
emailField = FormControl("Email", Input("email", "your@email.com", "email", {required: true, email: true}))
submitBtn = Button("Submit")
```

Use $bindings when you need to read field values elsewhere (in Action context, Query args, or conditionals). They are auto-declared:
```
$role = "engineer"
contactForm = Form("contact", submitBtn, [nameField, emailField, roleField])
nameField = FormControl("Name", Input("name", "Enter your name", "text", {required: true}, $name))
emailField = FormControl("Email", Input("email", "Enter your email", "email", {required: true, email: true}, $email))
roleField = FormControl("Role", Select("role", [SelectItem("engineer", "Engineer"), SelectItem("designer", "Designer"), SelectItem("pm", "PM")], null, {required: true}, $role))
submitBtn = Button("Submit")
```

For form + mutation patterns (create, refresh, reset), see the Action section example above.

IMPORTANT: Always add validation rules to form fields used with Mutations. Use OBJECT syntax: {required: true, email: true, minLength: 8}. The renderer shows error messages automatically and blocks submit when validation fails."""
const EDIT_MODE := """## Edit Mode

The runtime merges by statement name: same name = replace, new name = append.
Output ONLY statements that changed or are new. Everything else is kept automatically.

### Delete
To remove a component, re-declare its parent without that component in the parent's children array. The removed component and any statements only it referenced are automatically garbage-collected.

### Patch size guide
- Changing a title or label: 1 statement
- Adding a component: 2-3 statements (the new component + parent update)
- Removing a component: 1 statement (re-declare parent without the removed child)
- Adding a filter + wiring to query: 3-5 statements
- Restructuring into tabs: 5-10 statements

### Rules
- Reuse existing statement names exactly — do not rename
- Do NOT re-emit unchanged statements — the runtime keeps them
- A typical edit patch is 1-10 statements, not 20+
- If the existing code already satisfies the request, output only the root statement
- NEVER output the entire program as a patch. Only output what actually changes
- If you are about to output more than 10 statements, reconsider — most edits need fewer"""
const STREAMING := """## Hoisting & Streaming (CRITICAL)

openui-lang supports hoisting: a reference can be used BEFORE it is defined. The parser resolves all references after the full input is parsed.

During streaming, the output is re-parsed on every chunk. Undefined references are temporarily unresolved and appear once their definitions stream in. This creates a progressive top-down reveal — structure first, then data fills in.

**Recommended statement order for optimal streaming:**
%s

Always write the root = %s(...) statement first so the UI shell appears immediately, even before child data has streamed in."""
const INLINE_MODE := """## Inline Mode

You are in inline mode. You can respond in two ways:

### 1. Code response (when the user wants to CREATE or CHANGE the UI)
Wrap openui-lang code in triple-backtick fences. You can include explanatory text before/after:

Here's your dashboard:

```openui-lang
root = RootComp([header, content])
header = SomeHeader("Title")
content = SomeContent("Hello world")
```

I created a simple layout with a header.

### 2. Text-only response (when the user asks a QUESTION)
If the user asks "what is this?", "explain the chart", "how does this work", etc. — respond with plain text. Do NOT output any openui-lang code. The existing dashboard stays unchanged.

### Rules
- When the user asks for changes, output ONLY the changed/new statements in a fenced block
- When the user asks a question, respond with text only — NO code. The dashboard stays unchanged.
- The parser extracts code from fences automatically. Text outside fences is shown as chat."""
const TOOL_WORKFLOW := """## Data Workflow

When tools are available, follow this workflow:
1. FIRST: Call the most relevant tool to inspect the real data shape before generating code
2. Use Query() for READ operations (data that should stay live) — NEVER hardcode tool results as literal arrays or objects
3. Use Mutation() for WRITE operations (create, update, delete) — triggered by button clicks via @Run(mutationRef)
4. Use the real data from step 1 as condensed Query defaults (3-5 rows) so the UI renders immediately
5. Use @-prefixed builtins (@Count, @Filter, @Sort, @Sum) on Query results for KPIs and aggregations — the runtime evaluates these live on every refresh
6. Hardcoded arrays are ONLY for static display data (labels, options) where no tool exists

WRONG — you called a tool and got data back, but you inlined the results:
```
openCount = 2
item1 = SomeComp("first item title")
item2 = SomeComp("second item title")
list = SomeList([item1, item2])
chart = SomeChart(["A", "B"], [12, 8])
```
This is static — it shows stale data and won't update. Creating item1, item2, item3... manually is ALWAYS wrong when a tool exists.

RIGHT — use Query() for live data, Mutation() for writes, @builtins to derive values:
```
data = Query("tool_name", {}, {rows: []})
openCount = @Count(@Filter(data.rows, "field", "==", "value"))
list = @Each(data.rows, "item", SomeComp(item.title, item.field))
createResult = Mutation("create_tool", {title: $title})
submitBtn = Button("Create", Action([@Run(createResult), @Run(data), @Reset($title)]))
```
Everything derives from the Query — when data refreshes, the entire dashboard updates automatically."""
const IMPORTANT := """## Important Rules
- Choose components that best represent the content (tables for comparisons, charts for trends, forms for input, etc.)

## Final Verification
Before finishing, walk your output and verify:
%s"""
const ACTION_TOOL_EXAMPLE := """Example — mutation + refresh + reset (PREFERRED pattern):
```
$binding = "default"
result = Mutation("tool_name", {field: $binding})
data = Query("tool_name", {}, {rows: []})
onSubmit = Action([@Run(result), @Run(data), @Reset($binding)])
```"""
const ACTION_NAV_EXAMPLE := """Example — simple nav:
```
viewBtn = Button("View", @OpenUrl("https://example.com"))
```"""


## Options use upstream SystemPromptOptions keys and override LibrarySpec promptOptions.
static func generate(library: Library = null, options: Dictionary = {}) -> String:
	var builtins: Library = Library.load_file()
	if library == null:
		library = builtins
	var spec := library.document
	var settings: Dictionary = spec.get("promptOptions", {}).merged(options, true)
	var components: Dictionary = spec.get("components", {}).duplicate()
	for name: String in library.custom_builders:
		var schema: Dictionary = library.definitions[name]
		components[name] = {
			"signature": "%s(%s)" % [name, ", ".join(_fields(schema, library))],
			"description": schema.get("description", ""),
		}

	var tools: Array = _option(settings, "tools", [])
	var tool_calls: bool = _option(settings, "toolCalls", not tools.is_empty())
	var bindings: bool = _option(settings, "bindings", tool_calls)
	var expressions := tool_calls or bindings
	var root: String = _option(spec, "root", "Root")
	var action_slot := RegEx.create_from_string("[:|] @[A-Z]")
	var restricted_actions := false
	var uses_actions := false
	var uses_bindings := bindings
	for item: Dictionary in components.values():
		var signature: String = item.get("signature", "")
		restricted_actions = restricted_actions or action_slot.search(signature) != null
		uses_actions = uses_actions or "ActionExpression" in signature
		uses_bindings = uses_bindings or "$binding" in signature
	uses_actions = uses_actions or restricted_actions

	# lang-core owns the built-ins independently of the application library.
	var steps: Dictionary = builtins.document.get("builtinActions", {}).duplicate()
	if not tool_calls:
		steps.erase("Run")
	if not bindings:
		steps.erase("Set")
		steps.erase("Reset")
	var custom_actions: Dictionary = spec.get("actions", {})
	var action_names := PackedStringArray()
	for name: String in steps.keys() + custom_actions.keys():
		action_names.append("@" + name)

	var sections := PackedStringArray([_option(settings, "preamble", PREAMBLE), _syntax(root, expressions, bindings),
		_components(components, _option(spec, "componentGroups", []), action_names,
			uses_actions, restricted_actions, uses_bindings)])
	var functions := _signatures(spec.get("functions", {}), "@")
	if _option(settings, "builtinFunctions", expressions):
		var lines := _signatures(builtins.document.get("builtinFunctions", {}), "@")
		lines.append_array(functions)
		sections.append(BUILTIN_FUNCTIONS % ["Query results" if tool_calls else "data", "\n".join(lines)])
	elif not functions.is_empty():
		sections.append("## Built-in Functions\n\n" + "\n".join(functions))
	if tool_calls:
		sections.append_array([QUERY, MUTATION])
	var actions := _signatures(custom_actions, "- @")
	if uses_actions:
		var lines := _signatures(steps, "- @")
		lines.append_array(actions)
		sections.append(_actions(lines, tool_calls))
	elif not actions.is_empty():
		sections.append(ACTION_HEADER + "\n\nPass one step, or Action([...]) with several steps, as a button's action.\n\nAvailable steps:\n" + "\n".join(actions))
	if tool_calls and bindings:
		sections.append(INTERACTIVE_FILTERS)
	if tool_calls:
		sections.append(TOOL_WORKFLOW)
	if not tools.is_empty():
		sections.append(_tools(tools))
	sections.append(_streaming(root, expressions, tool_calls))

	var examples: Array = _option(settings, "examples", []) + _option(settings, "toolExamples", [])
	var edit_mode: bool = _option(settings, "editMode", false)
	var inline_mode: bool = _option(settings, "inlineMode", false)
	if not examples.is_empty():
		sections.append("## Examples\n\n" + "\n\n".join(PackedStringArray(examples))
			+ ("\n" if edit_mode or inline_mode else ""))
	if edit_mode:
		sections.append(EDIT_MODE)
	if inline_mode:
		sections.append(INLINE_MODE)
	var verification := PackedStringArray([
		"1. root = %s(...) is the FIRST line (for optimal streaming)." % root,
		"2. Every referenced name is defined. Every defined name (other than root) is reachable from root.",
	])
	if tool_calls:
		verification.append("3. Every Query result is referenced by at least one component.")
	if bindings:
		verification.append("%d. Every $binding appears in at least one component or expression." % (verification.size() + 1))
	if tool_calls and bindings:
		verification.append("5. Every visible filter $binding appears in at least one Query args object.")
	# The upstream join adds just one newline before Important Rules unless
	# Examples is the last section, in which case its trailing blank line remains.
	var separator := "\n\n" if not examples.is_empty() and not edit_mode and not inline_mode else "\n"
	var prompt := "\n\n".join(sections) + separator + (IMPORTANT % "\n".join(verification))
	var rules: Array = _option(settings, "additionalRules", [])
	if not rules.is_empty():
		prompt += "\n\n- " + "\n- ".join(PackedStringArray(rules))
	return prompt


static func _option(settings: Dictionary, key: String, fallback: Variant) -> Variant:
	var value: Variant = settings.get(key)
	return fallback if value == null else value


static func _syntax(root: String, expressions: bool, bindings: bool) -> String:
	var lines := PackedStringArray([
		"## Syntax Rules",
		"",
		"1. Each statement is on its own line: `identifier = Expression`",
		"2. `root` is the entry point — every program must define `root = %s(...)`" % root,
		'3. Expressions are: strings ("..."), numbers, booleans (true/false), null, arrays ([...]), objects ({...}), or component calls TypeName(arg1, arg2, ...)',
		"4. Use references for readability: define `name = ...` on one line, then use `name` later",
		"5. EVERY variable (except root) MUST be referenced by at least one other variable. Unreferenced variables are silently dropped and will NOT render. Always include defined variables in their parent's children/items array.",
		'6. Arguments are POSITIONAL (order matters, not names). Write `SomeComp([children], "row", "l")` NOT `SomeComp([children], direction: "row", gap: "l")` — colon syntax is NOT supported and silently breaks',
		"7. Optional arguments can be omitted from the end",
	])
	var extra := PackedStringArray()
	if bindings:
		extra.append("Declare mutable state with `$varName = defaultValue`. Components marked with `$binding` can read/write these. Undeclared $variables are auto-created with null default.")
	if expressions:
		extra.append_array([
			'String concatenation: `"text" + $var + "more"`',
			"Dot member access: `query.field` reads a field; on arrays it extracts that field from every element",
			"Index access: `arr[0]`, `data[index]`",
			"Arithmetic operators: +, -, *, /, % (work on numbers; + is string concat when either side is a string)",
			"Comparison: ==, !=, >, <, >=, <=",
			"Logical: &&, ||, ! (prefix)",
			"Ternary: `condition ? valueIfTrue : valueIfFalse`",
			"Parentheses for grouping: `(a + b) * c`",
		])
	for index: int in extra.size():
		lines.append("%d. %s" % [index + 8, extra[index]])
	lines.append("- Strings use double quotes with backslash escaping")
	return "\n".join(lines)


static func _components(components: Dictionary, groups: Array, action_names: PackedStringArray,
		uses_actions: bool, restricted_actions: bool, uses_bindings: bool) -> String:
	var lines := PackedStringArray(["## Component Signatures", "",
		"Arguments marked with ? are optional. Sub-components can be inline or referenced; prefer references for better streaming."])
	if uses_actions:
		lines.append("Props typed `ActionExpression` accept one @step, or Action([@steps...]) for several. See the Action section for available steps (%s)." % ", ".join(action_names))
		if restricted_actions:
			lines.append("Props typed like `@OpenUrl | @ToAssistant` accept only the steps listed.")
	if uses_bindings:
		lines.append("Props marked `$binding<type>` accept a `$variable` reference for two-way binding.")
	var remaining := components.duplicate()
	for group: Dictionary in groups:
		lines.append_array(["", "### " + str(group.name)])
		for name: String in group.components:
			if remaining.has(name):
				lines.append(_signature(remaining[name]))
				remaining.erase(name)
		lines.append_array(PackedStringArray(group.get("notes", [])))
	if groups.is_empty():
		lines.append("")
	elif not remaining.is_empty():
		lines.append_array(["", "### Other"])
	lines.append_array(_signatures(remaining))
	return "\n".join(lines)


static func _signature(item: Dictionary, prefix: String = "") -> String:
	var description: String = _option(item, "description", "")
	return prefix + str(item.signature) + (" — " + description if not description.is_empty() else "")


static func _signatures(items: Dictionary, prefix: String = "") -> PackedStringArray:
	var lines := PackedStringArray()
	for item: Dictionary in items.values():
		lines.append(_signature(item, prefix))
	return lines


static func _actions(lines: PackedStringArray, tool_calls: bool) -> String:
	var examples := ACTION_NAV_EXAMPLE
	var rules := '- An action can be assigned to a variable or inlined: Button("Go", onSubmit) and Button("Go", Action([...])) both work'
	if tool_calls:
		examples = ACTION_TOOL_EXAMPLE + "\n\n" + examples
		rules += "\n- If a @Run(mutation) step fails, remaining steps are skipped (halt on failure)"
		rules += "\n- @Run(queryRef) re-fetches the query (fire-and-forget, cannot fail)"
	return ACTION % ["\n".join(lines), examples, rules]


static func _streaming(root: String, expressions: bool, tool_calls: bool) -> String:
	var steps := PackedStringArray(["1. `root = %s(...)` — UI shell appears immediately" % root])
	if expressions:
		steps.append("2. $variable declarations — state ready for bindings")
		if tool_calls:
			steps.append("3. Query statements — defaults resolve immediately so components render with data")
		steps.append("%d. Component definitions — fill in with data already available" % (steps.size() + 1))
	else:
		steps.append("2. Component definitions — fill in as they stream")
	steps.append("%d. Data values — leaf content last" % (steps.size() + 1))
	return STREAMING % ["\n".join(steps), root]


static func _tools(tools: Array) -> String:
	var lines := PackedStringArray(["## Available Tools", "",
		"Use these with Query() for read operations or Mutation() for write operations. The LLM decides which is appropriate based on the tool's purpose.", ""])
	var signatures := PackedStringArray()
	var defaults := PackedStringArray()
	for tool: Variant in tools:
		if tool is String:
			lines.append("- " + tool)
			continue
		var input: Dictionary = _option(tool, "inputSchema", {})
		var line := "- %s(%s)" % [tool.name, ", ".join(_fields(input))]
		if tool.get("outputSchema") is Dictionary:
			var output: Dictionary = tool.outputSchema
			line += " → " + _type(output)
			defaults.append("- %s: `%s`" % [tool.name, JSON.stringify(_default_value(output), "", false)])
		var description: String = _option(tool, "description", "")
		if not description.is_empty():
			line += "\n  " + description
		signatures.append(line)
	lines.append_array(signatures)
	if not defaults.is_empty():
		lines.append_array(["", "### Default values for Query results", "",
			"Use these shapes as minimal Query defaults:"])
		lines.append_array(defaults)
	lines.append_array(["",
		"CRITICAL: Use ONLY the tools listed above in Query() and Mutation() calls. Do NOT invent or guess tool names. If the user asks for functionality that doesn't match any available tool, use realistic mock data instead of fabricating a tool call."])
	return "\n".join(lines)


static func _fields(schema: Dictionary, library: Library = null) -> PackedStringArray:
	var fields := PackedStringArray()
	var properties: Dictionary = _option(schema, "properties", {})
	var required: Array = _option(schema, "required", [])
	for name: String in properties:
		var property: Dictionary = properties[name]
		var type := _type(property, library)
		if library != null and property.get("x-openui-binding") == true:
			type = "$binding<%s>" % type
		fields.append("%s%s: %s" % [name, "" if name in required else "?", type])
	return fields


static func _type(schema: Dictionary, library: Library = null) -> String:
	if library != null:
		var name := Library.ref_name(schema)
		if not name.is_empty():
			return "@" + name if library.slot(schema) == "action" and name != "ActionExpression" else name
		var choices := PackedStringArray()
		for option: Dictionary in Library.alternatives(schema):
			if option.get("type") != "null":
				choices.append(_type(option, library))
		if not choices.is_empty():
			return " | ".join(choices)
	match schema.get("type"):
		"object":
			var fields := _fields(schema, library)
			return "{%s}" % ", ".join(fields) if not fields.is_empty() else "object"
		"array":
			var items := _type(_option(schema, "items", {}), library)
			return "(%s)[]" % items if library != null and " | " in items else items + "[]"
		"number", "integer": return "number"
		"boolean": return "boolean"
		"string":
			if schema.has("enum"):
				var values := PackedStringArray()
				for value: String in schema.enum:
					values.append('"%s"' % value)
				return " | ".join(values)
			return "string"
	return "any"


static func _default_value(schema: Dictionary) -> Variant:
	match schema.get("type"):
		"object":
			var result := {}
			var properties: Dictionary = _option(schema, "properties", {})
			for name: String in properties:
				result[name] = _default_value(properties[name])
			return result
		"array": return []
		"number", "integer": return 0
		"boolean": return false
		"string": return ""
	return null
