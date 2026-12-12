class_name OpenUICompiler
extends RefCounted
## Maps positional component arguments to props and recovers invalid literals.

const Library = preload("openui_library_spec.gd")
const Model = preload("openui_model.gd")
const Schema = preload("openui_schema.gd")
const Diagnostic = preload("openui_error.gd")
const DISCARD := {"kind": "discard"}
const NULL_EXPR := {"kind": "literal", "value": null}

var errors: Array[Dictionary] = []
var _library: Library
var _final: bool
var _allow_partial: bool
var _statement := ""
var _component_index := 0
var _silence := false


func _init(library: Library, final: bool, allow_partial: bool = false) -> void:
	_library = library
	_final = final
	_allow_partial = allow_partial and not final


func compile(statement: Dictionary, report: bool = true) -> Dictionary:
	_statement = statement.id
	_component_index = 0
	_silence = not report
	var result := statement.duplicate()
	if statement.kind in ["query", "mutation"]:
		var call: Dictionary = statement.expression.duplicate()
		call.args = _list(call.args, false)
		result.expression = call
	else:
		result.expression = _expression(statement.expression, false, true)
	return result


func _report(code: String, name: String, path: String = "", signature: Library.Signature = null) -> void:
	if _silence:
		return
	var hint: String
	if signature != null:
		hint = signature.hint(name)
	else:
		var choices: Array = _library.components.keys() if code == "unknown-component" else _library.unprefixed().keys()
		choices.sort()
		hint = "Available: " + ", ".join(choices)
	var message := code.replace("-", " ") + (" at " + path if not path.is_empty() else "")
	errors.append(Diagnostic.make("parser", code, message, _statement, name, path, hint))


func _expression(expression: Dictionary, position: bool = false, top: bool = false) -> Dictionary:
	match expression.kind:
		"call":
			return _call(expression, position, top)
		"array":
			return {"kind": "array", "items": _list(expression.items, true)}
		"object":
			var entries: Array[Dictionary] = []
			for entry: Dictionary in expression.entries:
				entries.append({"key": entry.key, "value": _expression(entry.value)})
			return {"kind": "object", "entries": entries}
		"assign", "unary", "binary", "ternary", "member", "index":
			var computed := expression.duplicate()
			for key: String in ["value", "left", "right", "test", "yes", "no", "key"]:
				if computed.has(key):
					computed[key] = _expression(computed[key])
			return computed
	return expression


func _list(items: Array, position: bool) -> Array[Dictionary]:
	var compiled: Array[Dictionary] = []
	for item: Dictionary in items:
		compiled.append(_expression(item, position))
	return compiled


func _call(call: Dictionary, position: bool, top: bool) -> Dictionary:
	var name: String = call.name
	if not call.function and name in ["Query", "Mutation"]:
		if position:
			_report("inline-reserved", name)
			return DISCARD
		return NULL_EXPR
	if call.function or name == "Action":
		var result := call.duplicate()
		if name in Library.BUILTINS or name in Library.ACTIONS or name == "Action":
			result.args = _list(call.args, false)
			return result
		var custom_action := _library.actions.has(name)
		var signature: Library.Signature = _library.actions.get(name) if custom_action else _library.functions.get(name)
		if signature == null:
			_report("unknown-function", name)
			return NULL_EXPR
		var previous_silence := _silence
		_silence = _silence or not _final
		var mapped := _parameters(call, signature, false, custom_action)
		_silence = previous_silence
		if mapped.failed:
			if custom_action:
				return {"kind": "call", "name": "Action", "args": [], "function": false}
			return NULL_EXPR
		var arguments: Array[Dictionary] = []
		for key: String in signature.properties:
			arguments.append(mapped.props.get(key, NULL_EXPR))
		result.args = arguments
		return result
	var component: Library.Signature = _library.components.get(name)
	if component == null:
		_report("unknown-component", name)
		return DISCARD
	var id := _statement
	if not top:
		id += ".%d" % _component_index
		_component_index += 1
	var mapped := _parameters(call, component, true)
	if mapped.failed:
		return DISCARD
	return {"kind": "component", "name": name, "props": mapped.props,
		"id": id, "named": top}


func _parameters(call: Dictionary, signature: Library.Signature, component: bool,
		custom_action: bool = false) -> Dictionary:
	var name: String = call.name
	var arguments: Array = call.args
	if arguments.size() > signature.properties.size():
		_report("excess-args", name, "", signature)
	var props := {}
	var failed := false
	var index := 0
	for key: String in signature.properties:
		var path := Diagnostic.path_at("", key)
		var rule: Dictionary = signature.properties[key]
		var required := key in signature.required
		var present := index < arguments.size()
		var argument: Dictionary = _expression(arguments[index], component) if present else NULL_EXPR
		index += 1
		if argument.kind == "literal" and argument.value == null:
			if required:
				_report("null-required" if present else "missing-required", name, path, signature)
				if not (_allow_partial and component and not present):
					failed = failed or not rule.has("default") or (custom_action and present)
			if rule.has("default"):
				props[key] = _default(rule["default"])
			continue
		var checked := _checked(argument, rule, name, path, signature)
		var candidate: Dictionary = checked.expression
		failed = failed or (custom_action and checked.bad)
		if candidate.kind == "discard":
			if rule.has("default"):
				candidate = _default(rule["default"])
			elif required and (checked.bad or _final):
				failed = true
		props[key] = candidate
	return {"props": props, "failed": failed}


func _checked(expression: Dictionary, rule: Dictionary, name: String, path: String,
		signature: Library.Signature, keep_null: bool = false) -> Dictionary:
	if expression.kind == "discard" or (keep_null and expression.kind == "literal" and expression.value == null):
		return {"expression": expression, "bad": false}
	rule = _library.data_schema(rule)
	var slot := _library.slot(rule)
	var matched := true
	match expression.kind:
		"literal":
			matched = Schema.matches(expression.value, rule, _library, _final)
		"component":
			matched = Schema.matches(Model.Element.new(expression.name, {}), rule, _library, _final)
		"call":
			if expression.name == "Action" or expression.name in Library.ACTIONS or _library.actions.has(expression.name):
				matched = Schema.matches(Model.Action.new([]), rule, _library, _final)
		"array", "object":
			if slot == "action":
				return {"expression": expression, "bad": false}
			var sample: Variant = [] if expression.kind == "array" else {}
			matched = slot.is_empty() and Schema.type_matches(sample, rule.get("type"))
			if matched and Library.alternatives(rule).is_empty():
				if expression.kind == "object":
					return _object(expression, rule, name, path, signature)
				if rule.get("items") is Dictionary:
					var items: Array[Dictionary] = []
					var bad := false
					for index: int in expression.items.size():
						var checked := _checked(expression.items[index], rule["items"], name,
							Diagnostic.path_at(path, index), signature, true)
						items.append(checked.expression)
						bad = bad or checked.bad
					return {"expression": {"kind": "array", "items": items}, "bad": bad}
	if not matched:
		_report("type-mismatch", name, path, signature)
		return {"expression": DISCARD, "bad": true}
	return {"expression": expression, "bad": false}


func _object(expression: Dictionary, rule: Dictionary, name: String, path: String,
		signature: Library.Signature) -> Dictionary:
	var properties: Dictionary = rule.get("properties", {})
	var required: Array = rule.get("required", [])
	var entries := {}
	for entry: Dictionary in expression.entries:
		entries[entry.key] = entry.value
	var recovered: Array[Dictionary] = []
	var bad := false
	for key: String in entries:
		var constraint: Variant = properties.get(key, rule.get("additionalProperties", {}))
		var item_path := Diagnostic.path_at(path, key)
		if constraint is bool and not constraint:
			_report("type-mismatch", name, item_path, signature)
			bad = true
			continue
		if not constraint is Dictionary:
			constraint = {}
		var checked := _checked(entries[key], constraint, name, item_path, signature)
		var candidate: Dictionary = checked.expression
		bad = bad or checked.bad
		if candidate.kind == "discard":
			if constraint.has("default"):
				candidate = _default(constraint["default"])
			elif key in required:
				return {"expression": DISCARD, "bad": true}
			else:
				continue
		recovered.append({"key": key, "value": candidate})
	for key: String in required:
		if entries.has(key):
			continue
		_report("missing-required", name, Diagnostic.path_at(path, key), signature)
		bad = true
		var constraint: Dictionary = properties.get(key, {})
		if not constraint.has("default"):
			return {"expression": DISCARD, "bad": true}
		recovered.append({"key": key, "value": _default(constraint["default"])})
	return {"expression": {"kind": "object", "entries": recovered}, "bad": bad}


func _default(value: Variant) -> Dictionary:
	return {"kind": "literal", "value": value}
