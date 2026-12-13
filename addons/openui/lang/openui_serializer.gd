class_name OpenUISerializer
extends RefCounted
## Serializes the evaluated tree using positional props and named statements.

const Library = preload("openui_library_spec.gd")
const Model = preload("openui_model.gd")
const Values = preload("openui_values.gd")
const Dependencies = preload("openui_dependencies.gd")

class Writer:
	var library: Library
	var statements := {}
	var dependencies := {}
	var names := {"root": true}
	var aliases := {}
	var key_pattern := RegEx.create_from_string("^(?:[A-Za-z_][A-Za-z0-9_]*|[0-9]+)$")

	func _init(spec: Library) -> void:
		library = spec

	func collect_dependencies(item: Variant) -> void:
		if item is Model.Binding and item.transform != null:
			collect_dependencies(item.transform)
			return
		if item is Model.Deferred:
			var pending := Dependencies.references(item.expression).filter(
				func(name: String) -> bool: return not item.locals.has(name))
			while not pending.is_empty():
				var name: String = pending.pop_back()
				var statement: Dictionary = item.statements.get(name, {})
				if not dependencies.has(name) and statement.get("kind") == "value" and name != "root":
					dependencies[name] = statement.source
					names[name] = true
					pending.append_array(Dependencies.references(statement.expression))
			for local: Variant in item.locals.values():
				collect_dependencies(local)
			return
		var children: Array = []
		if item is Model.Element:
			children = item.props.values()
		elif item is Model.Action:
			for step: Model.Step in item.steps:
				children.append_array(step.args)
		elif item is Dictionary:
			children = item.values()
		elif item is Array:
			children = item
		for child: Variant in children:
			collect_dependencies(child)

	func component(element: Model.Element) -> String:
		var signature: Library.Signature = library.components.get(element.type)
		var args := PackedStringArray()
		var keep := 0
		if signature != null:
			for key: String in signature.properties:
				var item: Variant = element.props.get(key)
				args.append(value(item))
				if item != null or key in signature.required:
					keep = args.size()
		return element.type + "(" + ", ".join(args.slice(0, keep)) + ")"

	func value(item: Variant) -> String:
		if item == null or Model.omitted(item):
			return "null"
		if item is Model.Element:
			var body := component(item)
			if not item.named or item.statement_id.is_empty():
				return body
			var base: String = item.statement_id
			var by_body: Dictionary = aliases.get(base, {})
			if by_body.has(body):
				return by_body[body]
			var name := base
			var suffix := 2
			while names.has(name):
				name = "%s_%d" % [base, suffix]
				suffix += 1
			names[name] = true
			statements[name] = body
			by_body[body] = name
			aliases[base] = by_body
			return name
		if item is Model.Binding:
			return item.name + " = " + value(item.transform) if item.transform != null else item.name
		if item is Model.Action:
			var actions := PackedStringArray()
			for step: Model.Step in item.steps:
				var params := PackedStringArray()
				for index: int in step.args.size():
					if step.name in ["Run", "Reset"] or (step.name == "Set" and index == 0):
						params.append(step.args[index])
					else:
						params.append(value(step.args[index]))
				actions.append("@" + step.name + "(" + ", ".join(params) + ")")
			return actions[0] if actions.size() == 1 else "Action([" + ", ".join(actions) + "])"
		if item is Model.Deferred:
			return expression(item.expression, item.locals)
		if item is Array:
			var parts := PackedStringArray()
			for child: Variant in item:
				parts.append(value(child))
			return "[" + ", ".join(parts) + "]"
		if item is Dictionary:
			var parts := PackedStringArray()
			for key: String in item:
				parts.append(key_text(key) + ": " + value(item[key]))
			return "{" + ", ".join(parts) + "}"
		if item is int or item is float:
			return Values.string(item) if is_finite(float(item)) else "null"
		return JSON.stringify(item)

	func key_text(key: String) -> String:
		return key if key_pattern.search(key) != null else JSON.stringify(key)

	func expression(ast: Dictionary, locals: Dictionary) -> String:
		match ast.kind:
			"literal": return value(ast.value)
			"ref": return value(locals[ast.name]) if locals.has(ast.name) else ast.name
			"assign": return "(" + ast.name + " = " + expression(ast.value, locals) + ")"
			"array", "call", "component":
				var args := PackedStringArray()
				var arguments: Array = ast.get("items", ast.get("args", []))
				if ast.kind == "component":
					var signature: Library.Signature = library.components[ast.name]
					for key: String in signature.properties:
						arguments.append(ast.props.get(key, {"kind": "literal", "value": null}))
				for index: int in arguments.size():
					var scope := locals
					if ast.kind == "call" and ast.function and ast.name == "Each" and index == 2 \
							and arguments[1].kind == "literal" and locals.has(arguments[1].value):
						scope = locals.duplicate()
						scope.erase(arguments[1].value)
					args.append(expression(arguments[index], scope))
				if ast.kind == "array":
					return "[" + ", ".join(args) + "]"
				return ("@" if ast.get("function", false) else "") + ast.name + "(" + ", ".join(args) + ")"
			"object":
				var props := PackedStringArray()
				for entry: Dictionary in ast.entries:
					props.append(key_text(entry.key) + ": " + expression(entry.value, locals))
				return "{" + ", ".join(props) + "}"
			"unary":
				return ast.operator + "(" + expression(ast.value, locals) + ")"
			"binary":
				return "(%s %s %s)" % [expression(ast.left, locals), ast.operator, expression(ast.right, locals)]
			"ternary":
				return "(%s ? %s : %s)" % [expression(ast.test, locals), expression(ast.yes, locals),
					expression(ast.no, locals)]
			"member":
				return "(" + expression(ast.value, locals) + ")." + key_text(ast.key.value)
			"index":
				return "(" + expression(ast.value, locals) + ")[" + expression(ast.key, locals) + "]"
		return "null"


static func serialize(root: Model.Element, library: Library, state: Dictionary = {}) -> String:
	var writer := Writer.new(library)
	var lines := PackedStringArray()
	if root != null:
		writer.collect_dependencies(root)
		lines.append("root = " + writer.component(root))
		for name: String in writer.statements:
			lines.append(name + " = " + writer.statements[name])
		for source: String in writer.dependencies.values():
			lines.append(source)
	for name: String in state:
		if name.begins_with("$"):
			lines.append(name + " = " + writer.value(state[name]))
	return "\n".join(lines)
