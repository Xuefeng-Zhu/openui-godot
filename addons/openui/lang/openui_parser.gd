class_name OpenUIParser
extends RefCounted
## Parses OpenUI Lang 1.0 in batches or incrementally with push() and end().

const Library = preload("openui_library_spec.gd")
const Source = preload("openui_source.gd")
const Syntax = preload("openui_syntax.gd")
const Dependencies = preload("openui_dependencies.gd")
const Compiler = preload("openui_compiler.gd")
const Diagnostic = preload("openui_error.gd")
const Evaluator = preload("openui_evaluator.gd")
const Model = preload("openui_model.gd")
const Values = preload("openui_values.gd")

var library: Library
var functions: Dictionary
## Opt in to visual placeholders in non-final component slots.
var show_pending := false:
	set(value):
		if show_pending != value:
			show_pending = value
			_compiled.clear()
			_stream_index = Dependencies.StreamIndex.new()
			_stream_program = null
var _source := Source.new()
var _syntax: Syntax
var _response := ""
var _prepared := ""
var _consumed := 0
var _completed: Dictionary = {}
var _compiled: Dictionary = {}
var _stream_index := Dependencies.StreamIndex.new()
var _stream_program: Model.Result
var _completed_errors: Array[Dictionary] = []
var _ended: Model.Result
var _evaluated_end: Model.Result


func _init(spec: Library = null, implementations: Dictionary = {}) -> void:
	library = spec if spec != null else Library.load_file()
	functions = implementations.duplicate()
	_syntax = Syntax.new(library.unprefixed())


## Accepts another chunk and returns a frame with state defaults and an evaluated root.
## Once end() is called, the next push() starts a new response.
## A runtime with its own state and tool data can request only the compiled program.
func push(chunk: String, evaluate_root: bool = true) -> Model.Result:
	if _ended != null:
		begin_response()
	_response += chunk
	var program := _advance(false, chunk)
	return evaluate(program, program.defaults) if evaluate_root else program


## Discards the previous response, including an interrupted stream.
func begin_response() -> void:
	_response = ""
	_prepared = ""
	_consumed = 0
	_source.begin_stream()
	_completed.clear()
	_compiled.clear()
	_stream_index = Dependencies.StreamIndex.new()
	_stream_program = null
	_completed_errors.clear()
	_ended = null
	_evaluated_end = null


## Finalizes the pending tail, including any implicitly closed redefinition.
func end(evaluate_root: bool = true) -> Model.Result:
	if _ended == null:
		_ended = _advance(true)
	if not evaluate_root:
		return _ended
	if _evaluated_end == null:
		_evaluated_end = evaluate(_ended, _ended.defaults)
	return _evaluated_end


## Parses independently of any stream currently open on this instance.
func parse(source: String, evaluate_root: bool = true) -> Model.Result:
	var prepared := _source.prepare(source)
	var scanned := _syntax.scan(prepared)
	var program := _build(_collect(scanned), source, not prepared.is_empty(),
		scanned.incomplete, true, "", scanned.completed_errors + scanned.tail_errors, {})
	return evaluate(program, program.defaults) if evaluate_root else program


## Merges a complete edit response and prunes unreachable values and tools.
func merge(current: String, patch: String) -> String:
	var scanned := _syntax.scan(_source.prepare(patch))
	var old := _collect(_syntax.scan(_source.prepare(current)))
	if old.is_empty():
		var initial := PackedStringArray()
		for statement: Dictionary in scanned.completed:
			initial.append(statement.source)
		if not scanned.tail.is_empty():
			initial.append(scanned.tail.source)
		return "\n".join(initial)
	var changed := _collect(scanned)
	if changed.is_empty():
		return current
	for name: String in changed:
		var ast: Dictionary = changed[name].expression
		if ast.kind == "literal" and ast.value == null:
			old.erase(name)
		else:
			old[name] = changed[name]
	var kept := old
	if old.has("root"):
		var refs := {}
		for name: String in old:
			refs[name] = Dependencies.references(old[name].expression)
		kept = Dependencies.reachable(old, "root", refs, true).reached
	var lines := PackedStringArray()
	for name: String in old:
		if kept.has(name):
			lines.append(old[name].source)
	return "\n".join(lines)


func _collect(scanned: Syntax.Scan) -> Dictionary:
	var statements := {}
	for item: Dictionary in scanned.completed:
		statements[item.id] = item
	if not scanned.tail.is_empty():
		statements[scanned.tail.id] = scanned.tail
	return statements


func _advance(final: bool, chunk: String = "") -> Model.Result:
	var prepared := _source.prepare_append(_response, chunk, final)
	var offset := _consumed
	var suffix := prepared.substr(offset)
	if (not _source.stream_append_only and not prepared.begins_with(_prepared.left(offset))) \
			or (offset > 0 and suffix.strip_edges().begins_with("?")):
		_completed.clear()
		_compiled.clear()
		_stream_index = Dependencies.StreamIndex.new()
		_completed_errors.clear()
		offset = 0
		suffix = prepared
	var scanned := _syntax.scan(suffix, "" if final else _response)
	_prepared = prepared
	_consumed = offset + scanned.consumed
	_completed_errors.append_array(scanned.completed_errors)
	for item: Dictionary in scanned.completed:
		_completed[item.id] = item
	var current := _completed.duplicate()
	var provisional := ""
	if not scanned.tail.is_empty():
		var id: String = scanned.tail.id
		if final or not scanned.incomplete or not current.has(id):
			current[id] = scanned.tail
			if not final:
				provisional = id
	var program := _build(current, _response, not prepared.is_empty(), scanned.incomplete,
		final, provisional, _completed_errors + scanned.tail_errors, {} if final else _compiled,
		null if final else _stream_index)
	_stream_program = null if final else program
	return program


func _build(raw: Dictionary, source: String, has_text: bool, incomplete: bool, final: bool,
		provisional: String, syntax_errors: Array[Dictionary], cache: Dictionary,
		index: Dependencies.StreamIndex = null) -> Model.Result:
	var program := Model.Result.new()
	program.final = final
	program.source = source
	program.incomplete = incomplete
	program.provisional = provisional
	program.parser_errors.append_array(syntax_errors)
	if raw.has("root"):
		program.entry = "root"
	elif not library.root.is_empty():
		for name: String in raw:
			var statement: Dictionary = raw[name]
			var expression: Dictionary = statement.expression
			if statement.kind == "value" and expression.kind == "call" 					and not expression.function and expression.name == library.root:
				program.entry = name
				break
	var refs := {} if index == null else index.refs
	var diagnostics := {}
	var state_names := {}
	var compiler: Compiler
	var changed: Array[String] = []
	if index != null:
		for name: String in cache.keys():
			if not raw.has(name):
				cache.erase(name)
				index.change(name, "", [])
				changed.append(name)
	for name: String in raw:
		var statement: Dictionary = raw[name]
		var item: Dictionary = cache.get(name, {})
		if not is_same(item.get("raw"), statement) and (item.is_empty() or item.raw.source != statement.source
				or item.raw.partial_state != statement.partial_state):
			if compiler == null:
				compiler = Compiler.new(library, final, show_pending)
			compiler.errors = []
			item = {"raw": statement, "compiled": compiler.compile(statement),
				"errors": compiler.errors, "references": Dependencies.references(statement.expression)}
			if index != null:
				cache[name] = item
				index.change(name, statement.kind, item.references)
				changed.append(name)
		if index == null:
			refs[name] = item.references
		diagnostics[name] = item.errors
		program.statements[name] = item.compiled
		if statement.kind == "state":
			state_names[name] = true
		for ref: String in item.references:
			if ref.begins_with("$"):
				state_names[ref] = true
	if index != null:
		index.invalidate(changed)
	var reach := Dependencies.reachable(raw, program.entry, refs) if index == null else index.reach(raw, program.entry)
	program.unresolved.assign(reach.unresolved.keys())
	for name: String in raw:
		if not program.entry.is_empty() and not reach.reached.has(name):
			program.orphans.append(name)
		if raw[name].kind == "query":
			var reads: Dictionary = {} if index == null else index.reads.get(name, {})
			if reads.is_empty():
				reads = Dependencies.query_reads(raw[name].expression, raw, refs)
				if index != null:
					index.reads[name] = reads
			program.query_dependencies[name] = reads.queries
			program.query_state_reads[name] = reads.state
	for cycle: Array in Dependencies.query_cycles(program.query_dependencies):
		for name: String in cycle:
			program.cyclic_queries[name] = true
		program.parser_errors.append(Diagnostic.make("parser", "query-cycle",
			"Queries depend on each other: %s" % ", ".join(cycle), cycle[0], "Query"))
	for name: String in raw:
		if not reach.reached.has(name):
			continue
		program.parser_errors.append_array(diagnostics[name])
	if final:
		if raw.is_empty() and not syntax_errors.is_empty():
			return program
		if raw.is_empty() and has_text:
			program.parser_errors.append(Diagnostic.make("parser", "parse-failed", "No statements in the response"))
		elif program.entry.is_empty():
			program.parser_errors.append(Diagnostic.make("parser", "no-root", "No entry statement"))
		elif program.entry == "root" and _static_non_component(program):
			program.parser_errors.append(Diagnostic.make("parser", "no-root",
				"Entry does not evaluate to a component", program.entry))
	var defaults := {}
	var evaluator := Evaluator.new(library, program.statements, defaults, {}, {}, final, true)
	for name: String in program.statements:
		var statement: Dictionary = program.statements[name]
		if statement.kind == "state":
			defaults[name] = Values.null_if_omitted(evaluator.expression(statement.expression, name))
	for name: String in state_names:
		if not defaults.has(name):
			defaults[name] = null
	program.defaults = defaults
	return program


func _static_non_component(program: Model.Result) -> bool:
	var name := program.entry
	var seen := {}
	while not seen.has(name) and program.statements.has(name):
		var item: Dictionary = program.statements[name]
		if item.kind != "value":
			return name == "root"
		var ast: Dictionary = item.expression
		if ast.kind != "ref":
			return ast.kind in ["literal", "array", "object"]
		seen[name] = true
		name = ast.name
		if name.begins_with("$"):
			return false
	return not seen.has(name)


## Reevaluates a parsed program without modifying the published program snapshot.
func evaluate(program: Model.Result, state: Dictionary, tool_data: Dictionary = {},
		tool_errors: Array[Dictionary] = []) -> Model.Result:
	var result := Model.Result.new()
	result.final = program.final
	result.entry = program.entry
	result.statements = program.statements
	result.source = program.source
	result.provisional = program.provisional
	result.incomplete = program.incomplete
	result.unresolved = program.unresolved
	result.orphans = program.orphans
	result.query_dependencies = program.query_dependencies
	result.query_state_reads = program.query_state_reads
	result.cyclic_queries = program.cyclic_queries
	result.defaults = program.defaults
	result.state = state.duplicate(true)
	result.parser_errors = program.parser_errors
	result.errors = program.parser_errors.duplicate()
	var evaluator := Evaluator.new(library, result.statements, result.state, functions,
		tool_data, result.final, false, show_pending, _stream_index if program == _stream_program else null)
	if not result.entry.is_empty():
		var candidate: Variant = evaluator.statement(result.entry)
		if candidate is Model.Element:
			result.root = candidate
			if result.final and result.entry != "root":
				result.errors.append(Diagnostic.make("parser", "no-root",
					"Using %s as the entry" % result.entry, "", "", "", "", "warning"))
		elif result.final and not result.parser_errors.any(func(error: Dictionary) -> bool:
			return error.code == "no-root" and error.get("severity") != "warning"):
			result.errors.append(Diagnostic.make("runtime", "no-root",
				"Entry does not evaluate to a component", result.entry))
	result.errors.append_array(evaluator.errors)
	result.errors.append_array(tool_errors)
	var spec := library
	var statements := result.statements
	var state_snapshot := result.state
	var implementations := functions
	var final := result.final
	result._resolve_deferred = func(value: Model.Deferred) -> Variant:
		var resolver := Evaluator.new(spec, statements, state_snapshot, implementations, tool_data, final)
		return resolver.deferred(value)
	return result
