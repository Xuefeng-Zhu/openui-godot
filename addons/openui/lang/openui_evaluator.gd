class_name OpenUIEvaluator
extends RefCounted
## Evaluates a compiled program using a state and tool-result snapshot.

const Library = preload("openui_library_spec.gd")
const Diagnostic = preload("openui_error.gd")
const Model = preload("openui_model.gd")
const Schema = preload("openui_schema.gd")
const Values = preload("openui_values.gd")
const Dependencies = preload("openui_dependencies.gd")
const MAX_DEPTH := 128

var errors: Array[Dictionary] = []
var _library: Library
var _statements: Dictionary
var _state: Dictionary
var _functions: Dictionary
var _tool_data: Dictionary
var _final: bool
var _defaults_only: bool
var _show_pending: bool
var _used_steps := 0
var _limit_reported := false
var _stream_index: Dependencies.StreamIndex
var _used_elements := {}
var _depth_peak := 0
var _tool_reads := 0


func _init(library: Library, statements: Dictionary, state: Dictionary,
		functions: Dictionary = {}, tool_data: Dictionary = {}, final: bool = true,
		defaults_only: bool = false, show_pending: bool = false,
		stream_index: Dependencies.StreamIndex = null) -> void:
	_library = library
	_statements = statements
	_state = state
	_functions = functions
	_tool_data = tool_data
	_final = final
	_defaults_only = defaults_only
	_show_pending = show_pending and not final
	_stream_index = stream_index if functions.is_empty() else null


func statement(statement_id: String) -> Variant:
	return _reference(statement_id, _context(statement_id), 0)


func expression(ast: Dictionary, statement_id: String) -> Variant:
	return _value(ast, _context(statement_id), 0)


func deferred(value: Model.Deferred) -> Variant:
	var ctx := _context(value.statement_id)
	ctx.locals = value.locals
	return Values.null_if_omitted(_value(value.expression, ctx, 0))


static func _context(statement_id: String) -> Dictionary:
	return {"id": statement_id, "locals": {}, "active": {}, "component": "", "path": ""}


func _report(ctx: Dictionary, message: String) -> void:
	if _final and not _defaults_only:
		errors.append(Diagnostic.make("runtime", "runtime-error", message, ctx.id, ctx.component, ctx.path))


func _reference(name: String, ctx: Dictionary, depth: int) -> Variant:
	if ctx.locals.has(name):
		return ctx.locals[name]
	if name.begins_with("$"):
		return _state.get(name)
	if not _statements.has(name) and ctx.get("pending_slot", false):
		return Model.Element.new("", {}, name, true)
	if ctx.active.has(name) or not _statements.has(name):
		return Model.OMIT
	var target: Dictionary = _statements[name]
	if _stream_index != null and target.kind == "value" and _stream_index.can_cache(name):
		return _stream_reference(name, target, ctx, depth)
	return _evaluate_reference(name, target, ctx, depth)


func _stream_reference(name: String, target: Dictionary, ctx: Dictionary, depth: int) -> Variant:
	var entries: Dictionary = _stream_index.values.get(name, {})
	var pending: bool = ctx.get("pending_slot", false)
	var cached: Dictionary = entries.get(pending, {})
	if not cached.is_empty() and depth + cached.height < MAX_DEPTH and _used_steps + cached.steps <= 100000:
		_used_steps += cached.steps
		_depth_peak = maxi(_depth_peak, depth + cached.height)
		if cached.value is Model.Element:
			# Component props are opaque to expressions. Reuse their evaluation,
			# and share the cached instance across frames, at most once per evaluation.
			var element: Model.Element = cached.value
			var id := element.get_instance_id()
			if not _used_elements.has(id):
				_used_elements[id] = true
				return element
			var instance := Model.Element.new(element.type, element.props, element.statement_id, element.named)
			instance.pending = element.pending
			return instance
		return cached.value
	var steps := _used_steps
	var previous_peak := _depth_peak
	var reads := _tool_reads
	_depth_peak = depth
	var result: Variant = _evaluate_reference(name, target, ctx, depth)
	# Arrays and objects may expose nested identities through indexing or loop
	# locals. Evaluate them again to preserve sharing within each evaluation.
	var cacheable := not (result is Array or result is Dictionary or (result is Object and not result is Model.Element))
	if cacheable and not _limit_reported and reads == _tool_reads:
		entries[pending] = {"value": result, "steps": _used_steps - steps, "height": _depth_peak - depth}
		_stream_index.values[name] = entries
		if result is Model.Element:
			_used_elements[result.get_instance_id()] = true
	_depth_peak = maxi(_depth_peak, previous_peak)
	return result


func _evaluate_reference(name: String, target: Dictionary, ctx: Dictionary, depth: int) -> Variant:
	var local := ctx.duplicate()
	local.id = name
	if not ctx.locals.is_empty():
		local.locals = {}
	ctx.active[name] = true
	var result: Variant
	match target.kind:
		"query":
			_tool_reads += 1
			if _defaults_only:
				result = null
			elif _tool_data.has(name):
				result = _tool_data[name]
			else:
				var args: Array = target.expression.args
				result = _value(args[2], local, depth + 1) if args.size() > 2 else null
		"mutation":
			_tool_reads += 1
			result = null if _defaults_only else _tool_data.get(name, {"status": "idle", "data": null, "error": null})
		_:
			result = _value(target.expression, local, depth + 1)
	ctx.active.erase(name)
	return result


func _value(ast: Dictionary, ctx: Dictionary, depth: int) -> Variant:
	_used_steps += 1
	if _stream_index != null:
		_depth_peak = maxi(_depth_peak, depth)
	if depth >= MAX_DEPTH or _used_steps > 100000:
		if not _limit_reported:
			_limit_reported = true
			_report(ctx, "Expression exceeds the evaluation limit")
		return Model.OMIT
	var next := depth + 1
	if ctx.get("pending_slot", false) and ast.kind not in ["array", "ref", "ternary"]:
		ctx = _data_context(ctx)
	match ast.kind:
		"literal":
			return ast.value
		"ref":
			return _reference(ast.name, ctx, depth)
		"array":
			var items: Array = []
			for index: int in ast.items.size():
				var value: Variant = _value(ast.items[index], _at(ctx, index), next)
				if not Model.omitted(value):
					items.append(value)
			return items
		"object":
			var values := {}
			for entry: Dictionary in ast.entries:
				values[entry.key] = Values.null_if_omitted(_value(entry.value, _at(ctx, entry.key), next))
			return values
		"member", "index":
			return Values.access(_value(ast.value, ctx, next), _value(ast.key, ctx, next), ast.kind == "member")
		"ternary":
			var branch: Dictionary = ast.yes if Values.truthy(_value(ast.test, _data_context(ctx), next)) else ast.no
			return Values.null_if_omitted(_value(branch, ctx, next))
		"unary":
			var value: Variant = _value(ast.value, ctx, next)
			return not Values.truthy(value) if ast.operator == "!" else -Values.number(value)
		"binary":
			var left: Variant = _value(ast.left, ctx, next)
			match ast.operator:
				"&&": return _value(ast.right, ctx, next) if Values.truthy(left) else left
				"||": return left if Values.truthy(left) else _value(ast.right, ctx, next)
			return Values.binary(ast.operator, left, _value(ast.right, ctx, next))
		"assign":
			return _value(ast.value, ctx, next)
		"component":
			return _component(ast, ctx, next)
		"call":
			return _call(ast, ctx, next)
	return Model.OMIT


func _at(ctx: Dictionary, key: Variant) -> Dictionary:
	var child := ctx.duplicate()
	child.path = Diagnostic.path_at(ctx.path, key)
	return child


func _component(ast: Dictionary, ctx: Dictionary, depth: int) -> Variant:
	var signature: Library.Signature = _library.components[ast.name]
	var local := ctx.duplicate()
	local.component = ast.name
	local.path = ""
	var props := {}
	var pending := false
	for key: String in signature.properties:
		var rule: Dictionary = signature.properties[key]
		var source: Dictionary = ast.props.get(key, {})
		var child := _at(local, key)
		child.pending_slot = _show_pending and (_component_slot(rule)
			or (ast.name == "Stack" and key == "children" and rule.get("items") == {}))
		if signature.bindable.has(key) and not source.is_empty():
			if source.kind == "partial-state":
				props[key] = Model.Binding.new(source.name, true)
				continue
			if (source.kind == "ref" and source.name.begins_with("$")) or source.kind == "assign":
				var binding := Model.Binding.new(source.name)
				if source.kind == "assign":
					binding.transform = Model.Deferred.new(source.value, ctx.locals, ctx.id, _statements)
				props[key] = binding
				continue
		var value: Variant = _value(source, child, depth) if not source.is_empty() else Model.OMIT
		var checked := _parameter(value, rule, child, true)
		if Model.omitted(checked.value):
			pending = pending or (_show_pending and key in signature.required)
			if key in signature.required and (_final or checked.bad):
				if not checked.bad and not source.is_empty():
					_report(child, "Required prop %s evaluated to null" % key)
				return Model.OMIT
		else:
			props[key] = checked.value
	var element := Model.Element.new(ast.name, props, ast.id, ast.named)
	element.pending = pending
	return element


static func _data_context(ctx: Dictionary) -> Dictionary:
	if not ctx.get("pending_slot", false):
		return ctx
	var data := ctx.duplicate()
	data.erase("pending_slot")
	return data


func _component_slot(rule: Dictionary) -> bool:
	if _library.slot(rule) == "component":
		return true
	for option: Dictionary in Library.alternatives(rule):
		if _component_slot(option):
			return true
	var items: Variant = rule.get("items")
	return items is Dictionary and _component_slot(items)


func _parameter(value: Variant, rule: Dictionary, ctx: Dictionary, keep_null: bool = false) -> Dictionary:
	var checked := _check(Model.OMIT if value == null else value, rule, ctx, keep_null)
	if Model.omitted(checked.value) and rule.has("default"):
		checked.value = rule["default"]
	return checked


func _check(value: Variant, rule: Dictionary, ctx: Dictionary, keep_null: bool, depth: int = 0) -> Dictionary:
	if Model.omitted(value) or (keep_null and value == null):
		return {"value": value, "bad": false}
	rule = _library.data_schema(rule)
	if depth < MAX_DEPTH and value is Array and rule.get("items") is Dictionary 			and Library.alternatives(rule).is_empty() and _library.slot(rule).is_empty():
		var items: Array = []
		var bad := false
		for index: int in value.size():
			var checked := _check(value[index], rule["items"], _at(ctx, index), keep_null, depth + 1)
			bad = bad or checked.bad
			if not Model.omitted(checked.value):
				items.append(checked.value)
		var container := rule.duplicate()
		container.erase("items")
		if Schema.matches(items, container, _library, _final):
			return {"value": items, "bad": bad}
	elif Schema.matches(value, rule, _library, _final):
		return {"value": value, "bad": false}
	_report(ctx, "Value does not match its declared schema")
	return {"value": Model.OMIT, "bad": true}


func _call(ast: Dictionary, ctx: Dictionary, depth: int) -> Variant:
	var name: String = ast.name
	var args: Array = ast.args
	if name == "Each":
		return _each(args, ctx, depth)
	if name in Library.BUILTINS:
		var inputs: Array = []
		for argument: Dictionary in args:
			inputs.append(Values.null_if_omitted(_value(argument, ctx, depth)))
		return Values.builtin(name, inputs)
	if _defaults_only:
		return null
	if name == "Action":
		var values: Variant = _value(args[0], ctx, depth) if not args.is_empty() else null
		var steps: Array = []
		if values is Array:
			for value: Variant in values:
				if value is Model.Action:
					steps.append_array(value.steps)
		return Model.Action.new(steps)
	if name in Library.ACTIONS:
		return _action(name, args, ctx, depth)
	var is_action := _library.actions.has(name)
	var signature: Library.Signature = _library.actions.get(name) if is_action else _library.functions.get(name)
	if signature == null:
		return null
	var params := {}
	var positional: Array = []
	var index := 0
	var function_context := ctx.duplicate()
	function_context.component = name
	for key: String in signature.properties:
		var value: Variant = _value(args[index], _at(function_context, key), depth)
		var checked := _parameter(value, signature.properties[key], _at(function_context, key))
		if (checked.bad and (is_action or not _final)) or (Model.omitted(checked.value) and key in signature.required):
			return Model.Action.new([]) if is_action else null
		if not Model.omitted(checked.value):
			params[key] = checked.value
		positional.append(Values.null_if_omitted(checked.value))
		index += 1
	if is_action:
		return Model.Action.new([Model.Step.new(name, positional, params)])
	var implementation: Callable = _functions.get(name, Callable())
	if not implementation.is_valid():
		_report(function_context, "No implementation registered for @%s" % name)
		return null
	var result: Variant = implementation.call(params)
	if result is Model.FunctionFailure:
		_report(function_context, result.message)
		return null
	if not signature.returns.is_empty() and not Schema.matches(result, signature.returns, _library, _final):
		_report(function_context, "@%s returned a value outside its declared schema" % name)
		return null
	return result


func _each(args: Array, ctx: Dictionary, depth: int) -> Array:
	if args.size() < 3:
		return []
	var items: Variant = _value(args[0], ctx, depth)
	var variable: Variant = _value(args[1], ctx, depth)
	if not items is Array or not variable is String:
		return []
	var results: Array = []
	var local := ctx.duplicate()
	for item: Variant in items:
		var scope: Dictionary = ctx.locals.duplicate()
		scope[variable] = item
		local.locals = scope
		var value: Variant = _value(args[2], local, depth)
		if not Model.omitted(value):
			results.append(value)
	return results


func _action(name: String, args: Array, ctx: Dictionary, depth: int) -> Variant:
	if args.is_empty():
		return null
	var values: Array = []
	if name in ["Set", "Reset", "Run"]:
		var targets: Array = args if name == "Reset" else [args[0]]
		for target: Dictionary in targets:
			if target.kind != "ref" or (name != "Run" and not target.name.begins_with("$")):
				return null
			values.append(target.name)
		if name == "Run":
			var target: Dictionary = _statements.get(values[0], {})
			if target.get("kind") not in ["query", "mutation"]:
				return null
		elif name == "Set":
			if args.size() < 2:
				return null
			values.append(Model.Deferred.new(args[1], ctx.locals, ctx.id, _statements))
	else:
		values.append(Values.string(_value(args[0], ctx, depth)))
		if name == "ToAssistant" and args.size() > 1:
			var context: Variant = Values.null_if_omitted(_value(args[1], ctx, depth))
			if context != null:
				values.append(context)
	return Model.Action.new([Model.Step.new(name, values)])
