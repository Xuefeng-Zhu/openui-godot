class_name OpenUITools
extends RefCounted
## Schedules queries and mutations without blocking the render update.

const Model = preload("openui_model.gd")
const Provider = preload("openui_tool_provider.gd")
const State = preload("openui_state.gd")
const Diagnostic = preload("openui_error.gd")
const Schema = preload("openui_schema.gd")

signal changed

class Query:
	var expression: Dictionary
	var last_invocation: Dictionary = {}
	var has_data := false
	var data: Variant
	var revision := 0
	var ticket := 0
	var loading := false
	var forced := false
	var blocked := false
	var error: Dictionary = {}
	var timer: SceneTreeTimer
	var timeout_callback: Callable


class Mutation:
	var expression: Dictionary
	var status := "idle"
	var ticket := 0
	var data: Variant
	var error: Dictionary = {}


var _program: Model.Result
var _provider: Provider
var _evaluate: Callable
var _queries: Dictionary = {}
var _mutations: Dictionary = {}
var _enabled := false
var _polling_paused := false
var _pumping := false
var _requested := false
var _generation := 0


func _init(provider: Provider, evaluate_tool_arguments: Callable) -> void:
	_provider = provider
	_evaluate = evaluate_tool_arguments


func configure(program: Model.Result, fresh: bool = false) -> void:
	var queries := {}
	var mutations := {}
	for name: String in program.statements:
		var statement: Dictionary = program.statements[name]
		if statement.kind == "query":
			var query: Query = null if fresh else _queries.get(name)
			if query == null or query.expression != statement.expression:
				query = Query.new()
				query.expression = statement.expression
			queries[name] = query
		elif statement.kind == "mutation":
			var mutation: Mutation = null if fresh else _mutations.get(name)
			if mutation == null or mutation.expression != statement.expression:
				mutation = Mutation.new()
				mutation.expression = statement.expression
			mutations[name] = mutation
	_generation += 1
	for query: Query in _queries.values():
		_cancel_timer(query)
		if not program.final:
			_invalidate_fetch(query)
	_queries = queries
	_mutations = mutations
	_program = program


func start() -> void:
	_enabled = true
	refresh()


func stop() -> void:
	_enabled = false
	_requested = false
	_generation += 1
	for query: Query in _queries.values():
		_invalidate_fetch(query)
		query.forced = false
		_cancel_timer(query)
	for mutation: Mutation in _mutations.values():
		if mutation.status == "loading":
			mutation.ticket += 1
			mutation.status = "idle"
	changed.emit()


func refresh() -> void:
	if not _enabled or _program == null or not _program.final:
		return
	_requested = true
	if _pumping:
		return
	_pumping = true
	while _requested and _enabled and _program.final:
		_requested = false
		var generation := _generation
		for name: String in _program.query_order:
			if generation != _generation:
				break
			_refresh_one(name)
	_pumping = false


func _refresh_one(name: String) -> void:
	var query: Query = _queries[name]
	var invocation := _invocation(name, query)
	query.blocked = invocation.is_empty()
	if query.blocked:
		if query.loading:
			_invalidate_fetch(query)
			changed.emit()
		return
	var same_invocation := Schema.json_equal(query.last_invocation, invocation)
	if not same_invocation or (query.forced and not query.loading):
		query.forced = false
		_cancel_timer(query)
		_fetch(name, query, invocation)
	elif query.timer == null and not query.loading:
		_schedule(name, query, invocation.interval)


func _invocation(name: String, query: Query) -> Dictionary:
	if _program.cyclic_queries.has(name):
		return {}
	var revisions := {}
	for dependency: String in _program.query_dependencies.get(name, []):
		var predecessor: Query = _queries[dependency]
		if predecessor.blocked or not predecessor.has_data or predecessor.loading or not predecessor.error.is_empty():
			return {}
		revisions[dependency] = predecessor.revision
	var invocation: Dictionary = _evaluate.call(query.expression, name)
	if not invocation.is_empty():
		invocation.revisions = revisions
	return invocation


func _invalidate_fetch(query: Query) -> void:
	if query.loading:
		query.ticket += 1
		query.loading = false
		query.last_invocation = {}


func _fetch(name: String, query: Query, invocation: Dictionary) -> void:
	query.ticket += 1
	var ticket := query.ticket
	query.last_invocation = invocation
	query.loading = true
	query.error = {}
	changed.emit()
	if _queries.get(name) != query or query.ticket != ticket:
		return
	# A frame listener can change the program or arguments before the call starts.
	if _requested and not Schema.json_equal(_invocation(name, query), invocation):
		_invalidate_fetch(query)
		return
	var reply := await _provider.invoke(invocation.tool, invocation.args)
	if _queries.get(name) != query or query.ticket != ticket:
		return
	query.loading = false
	if reply.code.is_empty():
		if not query.has_data or not Schema.json_equal(query.data, reply.data):
			query.revision += 1
		query.has_data = true
		query.data = State.copy_value(reply.data)
	else:
		query.error = _tool_error("query", name, invocation.tool, reply)
	_schedule(name, query, invocation.interval)
	changed.emit()
	refresh()


func set_polling_paused(paused: bool) -> void:
	if _polling_paused == paused:
		return
	_polling_paused = paused
	if paused:
		for query: Query in _queries.values():
			_cancel_timer(query)
	else:
		refresh()


func _schedule(name: String, query: Query, seconds: float) -> void:
	if _polling_paused or not is_finite(seconds) or seconds <= 0.0 or not Engine.get_main_loop() is SceneTree:
		return
	var tree: SceneTree = Engine.get_main_loop()
	query.timer = tree.create_timer(seconds)
	query.timeout_callback = _on_timeout.bind(name, _generation, query.ticket)
	query.timer.timeout.connect(query.timeout_callback, CONNECT_ONE_SHOT)


func _cancel_timer(query: Query) -> void:
	if query.timer != null:
		if query.timer.timeout.is_connected(query.timeout_callback):
			query.timer.timeout.disconnect(query.timeout_callback)
		query.timer = null
		query.timeout_callback = Callable()


func _on_timeout(name: String, generation: int, ticket: int) -> void:
	if generation != _generation or not _queries.has(name):
		return
	var query: Query = _queries[name]
	if ticket == query.ticket:
		query.timer = null
		query.timeout_callback = Callable()
		query.forced = true
		refresh()


func run(name: String) -> bool:
	if not _enabled or _program == null or not _program.final:
		return false
	if _queries.has(name):
		_queries[name].forced = true
		refresh()
		return true
	var mutation: Mutation = _mutations.get(name)
	if mutation == null or mutation.status == "loading":
		return false
	var invocation: Dictionary = _evaluate.call(mutation.expression, name)
	if invocation.is_empty():
		return false
	mutation.ticket += 1
	var ticket := mutation.ticket
	mutation.status = "loading"
	mutation.error = {}
	mutation.data = null
	changed.emit()
	if _mutations.get(name) != mutation or mutation.ticket != ticket:
		return false
	var reply := await _provider.invoke(invocation.tool, invocation.args)
	if _mutations.get(name) != mutation or mutation.ticket != ticket:
		return false
	if reply.code.is_empty():
		mutation.status = "success"
		mutation.data = State.copy_value(reply.data)
	else:
		mutation.status = "error"
		mutation.error = _tool_error("mutation", name, invocation.tool, reply)
	changed.emit()
	refresh()
	return reply.code.is_empty()


func snapshot() -> Dictionary:
	var result := {}
	for name: String in _queries:
		var query: Query = _queries[name]
		if query.has_data:
			result[name] = State.copy_value(query.data)
	for name: String in _mutations:
		var mutation: Mutation = _mutations[name]
		result[name] = {"status": mutation.status, "data": State.copy_value(mutation.data),
			"error": mutation.error.get("message")}
	return result


func errors() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for record: Variant in _queries.values() + _mutations.values():
		if not record.error.is_empty():
			result.append(record.error)
	return result


func query_status(name: String) -> Dictionary:
	var query: Query = _queries.get(name)
	if query == null:
		return {}
	return {"__openui_loading": query.loading and not query.has_data,
		"__openui_refetching": query.loading and query.has_data,
		"__openui_errors": [query.error.duplicate()] if not query.error.is_empty() else []}


## Returns just the queries with loading or error feedback to display.
func active_query_statuses() -> Dictionary:
	var statuses := {}
	if _enabled and _program != null and _program.final:
		for name: String in _queries:
			var query: Query = _queries[name]
			if query.loading or not query.error.is_empty():
				statuses[name] = query_status(name)
	return statuses


## Schedules a fresh attempt without starting a second invocation while loading.
func retry_query(name: String) -> bool:
	if not _enabled or _program == null or not _program.final or _program.cyclic_queries.has(name):
		return false
	var query: Query = _queries.get(name)
	if query == null or query.loading:
		return false
	query.forced = true
	refresh()
	return true


func busy() -> bool:
	for query: Query in _queries.values():
		if query.loading:
			return true
	for mutation: Mutation in _mutations.values():
		if mutation.status == "loading":
			return true
	return false


func _tool_error(source: String, name: String, tool: String, reply: Provider.Reply) -> Dictionary:
	var error := Diagnostic.make(source, reply.code, reply.message, name, source.capitalize(), "", reply.hint)
	error.toolName = tool
	return error
