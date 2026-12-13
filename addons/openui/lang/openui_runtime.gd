class_name OpenUIRuntime
extends RefCounted
## Shared state, tool lifecycle, and actions for headless or Control-based rendering.

const Library = preload("openui_library_spec.gd")
const Model = preload("openui_model.gd")
const Parser = preload("openui_parser.gd")
const Evaluator = preload("openui_evaluator.gd")
const Values = preload("openui_values.gd")
const Schema = preload("openui_schema.gd")
const State = preload("openui_state.gd")
const Provider = preload("openui_tool_provider.gd")
const Tools = preload("openui_tools.gd")
const Diagnostic = preload("openui_error.gd")

signal frame_changed(result: Model.Result)
signal errors_changed(errors: Array[Dictionary])
signal action_emitted(event: Dictionary)
signal state_changed(snapshot: Dictionary)

var parser: Parser
var frame: Model.Result
var _program: Model.Result
var _state: State
var _tools: Tools
var _last_errors: Array[Dictionary] = []
var _action_errors: Array[Dictionary] = []
var _render_errors: Array[Dictionary] = []
var _generation := 0
var _waiting_plans := {}
var _streaming := false


func _init(library: Library = null, provider: Provider = null, functions: Dictionary = {},
		restored_state: Dictionary = {}, restored_forms: Dictionary = {}) -> void:
	parser = Parser.new(library, functions)
	_state = State.new(restored_state, restored_forms)
	_tools = Tools.new(provider if provider != null else Provider.new(), _tool_arguments)
	_tools.changed.connect(_render)


## Mounts a complete source. Call start() to enable tools for a newly mounted runtime.
func load_source(source: String) -> Model.Result:
	if _streaming:
		parser.begin_response()
		_streaming = false
	return load_program(parser.parse(source, false))


## Mounts a parser result, retaining state already entered by the host or user.
func load_program(program: Model.Result) -> Model.Result:
	return _mount(program, false)


func _mount(program: Model.Result, edit: bool) -> Model.Result:
	if not edit:
		_generation += 1
		_waiting_plans.clear()
	var fresh := not edit and (_program == null or _program.final)
	_program = program
	_action_errors = []
	_render_errors = []
	_state.apply(program)
	_tools.configure(program, fresh)
	if fresh and not program.final:
		_publish_errors([])
	_render()
	if edit:
		for token: RefCounted in _waiting_plans.keys():
			var waiting: Dictionary = _waiting_plans[token]
			if not _contains_plan(frame.root, waiting.plan, waiting.owner):
				_waiting_plans.erase(token)
	_tools.refresh()
	return frame


## Streams a model response through the parser and publishes each evaluated frame.
func push(chunk: String) -> Model.Result:
	_streaming = true
	return load_program(parser.push(chunk, false))


## Clears the previous response's parser and tools while retaining user state.
func begin_response() -> void:
	_program = null
	stop()
	_publish_errors([])
	parser.begin_response()


## Finishes the response and enables queries and mutations.
func end() -> Model.Result:
	if not _streaming and _program != null and _program.final:
		return frame
	_streaming = false
	load_program(parser.end(false))
	return start()


func apply_patch(patch: String) -> Model.Result:
	var source := _program.source if _program != null else ""
	var merged := parser.merge(source, patch)
	if frame != null and source == merged:
		return frame
	if _streaming:
		return load_source(merged)
	return _mount(parser.parse(merged, false), true)


func start() -> Model.Result:
	_tools.start()
	return frame


func stop() -> void:
	## Invalidates in-flight operations and stops query refresh timers.
	_generation += 1
	_waiting_plans.clear()
	_tools.stop()


func wait_idle() -> void:
	## Waits for current queries and mutations, excluding future refresh timers.
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null:
		while _tools.busy():
			await tree.process_frame


## Suspend automatic polling while a patch is buffered. Explicit actions remain available.
func set_polling_paused(paused: bool) -> void:
	_tools.set_polling_paused(paused)


func query_status(name: String) -> Dictionary:
	return _tools.query_status(name)


## Snapshot of the finalized response's loading, refreshing, or failed queries.
func active_query_statuses() -> Dictionary:
	return _tools.active_query_statuses()


## Requests another attempt for an idle query in the active response.
func retry_query(name: String) -> bool:
	return _tools.retry_query(name)


func set_state(name: String, value: Variant) -> Model.Result:
	_state.write(name, value)
	return _update()


func reset_state(names: Array) -> Model.Result:
	_state.reset(names)
	return _update()


func read(value: Variant) -> Variant:
	return _state.read(value)


func write_field(field: Model.Field, value: Variant, scope: String = "") -> Model.Result:
	if field.value is Model.Binding and field.value.transform != null:
		var transform: Model.Deferred = field.value.transform
		var locals := transform.locals.duplicate()
		locals["$value"] = value
		var evaluator := _evaluator()
		value = evaluator.deferred(Model.Deferred.new(transform.expression, locals, transform.statement_id))
		_action_errors = evaluator.errors
	_state.write_field(field, value, scope)
	return _update()


func read_field(field: Model.Field, scope: String = "") -> Variant:
	return _state.read_field(field, scope)


func field_errors(scope: String = "") -> Dictionary:
	return _state.field_errors.get(scope, {}).duplicate()


func form_values() -> Dictionary:
	return _state.stored_forms()


## Copies mutable variables and scoped field values for persistence.
func snapshot_state() -> Dictionary:
	return _state.snapshot()


## Replaces the user state, then resolves the current program and tool arguments.
func restore_state(snapshot: Dictionary) -> Model.Result:
	_state.restore(snapshot)
	if _program != null:
		_state.apply(_program)
	return _update()


## Executes one action plan with the triggering component's nearest form scope.
## Pass the rendered form controls to include current values and validate on submit.
func dispatch(action: Variant, scope: String = "", fields: Array = [], validate: bool = true,
		owner: String = "") -> bool:
	if _program == null or not _program.final or not (action is Model.Action or action is Dictionary):
		return false
	if validate and not fields.is_empty() and not _state.validate(fields, scope):
		_render()
		return false
	if not _action_errors.is_empty():
		_action_errors = []
		_render()
	if action is Dictionary:
		return _legacy_action(action, scope, fields)
	var generation := _generation
	for step: Model.Step in action.steps:
		if generation != _generation:
			return false
		var args := step.args
		match step.name:
			"Set":
				var evaluator := _evaluator()
				var value: Variant = evaluator.deferred(args[1]) if args[1] is Model.Deferred else args[1]
				_action_errors = evaluator.errors
				set_state(args[0], value)
			"Reset":
				reset_state(args)
			"Run":
				var token := RefCounted.new()
				_waiting_plans[token] = {"plan": action, "owner": owner}
				var succeeded := await _tools.run(args[0])
				if not _waiting_plans.erase(token) or not succeeded:
					return false
			"ToAssistant":
				var params := {"context": args[1]} if args.size() > 1 else {}
				_emit_action("continue_conversation", args[0], params, scope, fields)
			"OpenUrl":
				_emit_action("open_url", "", {"url": args[0]}, scope, fields)
			_:
				_emit_action(step.name, "", step.params, scope, fields)
	return generation == _generation


# Only inspect the rendered tree when an edit overlaps a tool call.
func _contains_plan(value: Variant, plan: Model.Action, owner: String) -> bool:
	if value is Model.Element:
		if owner.is_empty() or value.statement_id == owner:
			for prop: Variant in value.props.values():
				if prop is Model.Action and Schema.json_equal(prop, plan):
					return true
		value = value.props
	if value is Dictionary:
		value = value.values()
	if value is Array:
		for child: Variant in value:
			if _contains_plan(child, plan, owner):
				return true
	return false


## Renderer adapters can publish failures and clear them after the next good render.
func report_render_error(message: String = "", statement_id: String = "", component: String = "") -> void:
	var errors: Array[Dictionary] = []
	if not message.is_empty():
		errors.append(Diagnostic.make("runtime", Diagnostic.RENDER_ERROR, message, statement_id, component))
	report_render_errors(errors)


## Replaces the renderer diagnostics with those from one reconciliation.
func report_render_errors(errors: Array[Dictionary]) -> void:
	if errors == _render_errors:
		return
	_render_errors = errors.duplicate(true)
	if frame != null:
		_update_frame_errors()
		if frame.final:
			_publish_errors(frame.errors)


func _update() -> Model.Result:
	_render()
	_tools.refresh()
	return frame


func _evaluator() -> Evaluator:
	return Evaluator.new(parser.library, _program.statements, _state.values.duplicate(true),
		parser.functions, _tools.snapshot(), _program.final)


func _tool_arguments(call: Dictionary, statement_id: String) -> Dictionary:
	var evaluator := _evaluator()
	var args: Array = call.args
	var tool: Variant = evaluator.expression(args[0], statement_id) if not args.is_empty() else null
	var params: Variant = evaluator.expression(args[1], statement_id) if args.size() > 1 else null
	var interval := Values.number(evaluator.expression(args[3], statement_id)) if args.size() > 3 else 0.0
	var reads := {}
	for name: String in _program.query_state_reads.get(statement_id, []):
		reads[name] = State.copy_value(_state.values.get(name))
	return {"tool": Values.string(tool), "args": params if params is Dictionary else {},
		"interval": interval, "state": reads}


func _render() -> void:
	if _program == null:
		_publish_state()
		return
	var errors := _tools.errors()
	errors.append_array(_action_errors)
	var load_error := parser.library.load_error
	if not load_error.is_empty():
		errors.append(Diagnostic.make("runtime", "library-load-error", load_error))
	var updated := parser.evaluate(_program, _state.current_values(), _tools.snapshot(), errors)
	frame = updated
	frame.errors.append_array(_render_errors)
	frame_changed.emit(updated)
	if frame == updated and updated.final:
		_publish_errors(updated.errors)
	_publish_state()


func _publish_state() -> void:
	if _state.changed:
		_state.changed = false
		state_changed.emit(_state.snapshot())


func _update_frame_errors() -> void:
	var errors: Array[Dictionary] = []
	for error: Dictionary in frame.errors:
		if error.code != Diagnostic.RENDER_ERROR:
			errors.append(error)
	errors.append_array(_render_errors)
	frame.errors = errors


func _publish_errors(errors: Array[Dictionary]) -> void:
	if _last_errors != errors:
		_last_errors = errors.duplicate(true)
		errors_changed.emit(errors.duplicate(true))


func _legacy_action(action: Dictionary, scope: String, fields: Array) -> bool:
	var kind: Variant = action.get("type")
	if not kind is String:
		return false
	var raw_params: Variant = action.get("params")
	var params: Dictionary = raw_params.duplicate(true) if raw_params is Dictionary else {}
	if kind == "open_url" and action.has("url"):
		params.url = action.url
	if kind == "continue_conversation" and action.has("context"):
		params.context = action.context
	_emit_action(kind, Values.string(action.get("humanFriendlyMessage")), params, scope, fields)
	return true


func _emit_action(kind: String, message: String, params: Dictionary, scope: String, fields: Array) -> void:
	var event := {"type": kind, "humanFriendlyMessage": message, "params": params.duplicate(true),
		"formState": _state.form_state(scope, fields)}
	if not scope.is_empty():
		event.formName = scope
	action_emitted.emit(event)
