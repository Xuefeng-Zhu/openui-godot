extends SceneTree

const Suite = preload("fixture_suite.gd")
const Dependencies = preload("../addons/openui/lang/openui_dependencies.gd")
const Library = preload("../addons/openui/lang/openui_library_spec.gd")
const Model = preload("../addons/openui/lang/openui_model.gd")
const Parser = preload("../addons/openui/lang/openui_parser.gd")
const Runtime = preload("../addons/openui/lang/openui_runtime.gd")
const Serializer = preload("../addons/openui/lang/openui_serializer.gd")
const Source = preload("../addons/openui/lang/openui_source.gd")
const Tools = preload("../addons/openui/lang/openui_tool_provider.gd")

class BatchSource extends Source:
	func prepare_append(source: String, _chunk: String, final: bool) -> String:
		return prepare(source, final)

class UncachedParser extends Parser:
	func _build(raw: Dictionary, source: String, has_text: bool, incomplete: bool, final: bool,
			provisional: String, syntax_errors: Array[Dictionary], _cache: Dictionary,
			_index: Dependencies.StreamIndex = null) -> Model.Result:
		return super._build(raw, source, has_text, incomplete, final, provisional, syntax_errors, {})

	func evaluate(program: Model.Result, state: Dictionary, tool_data: Dictionary = {},
			tool_errors: Array[Dictionary] = []) -> Model.Result:
		_stream_program = null
		return super.evaluate(program, state, tool_data, tool_errors)

signal release_query
signal release_mutation

var _library: Library
var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_library = Library.load_file(Suite.FIXTURES.path_join("library.json"))
	var tests := [
		_partial_string, _partial_call, _forward_reference, _pending_duplicate, _split_boundaries,
		_persistent_defaults, _default_library, _tool_dependencies, _stale_query, _query_cycle,
		_mutation_in_flight, _action_capture, _form_validation, _error_signals, _nesting_limit,
		_retain_tools_in_edit, _runtime_evaluates_once, _numeric_keys, _split_marker_and_literal,
		_each_scope, _missing_operand, _patch_empty_program, _builtin_field_paths, _unicode_strings,
		_sort_collation, _incremental_source, _stream_dependencies, _stream_equality,
		_opaque_components, _serialize_deferred_dependencies, _refresh_order, _computed_values,
	]
	var passed := 0
	for test: Callable in tests:
		_failures.clear()
		await test.call()
		if _failures.is_empty():
			passed += 1
		else:
			printerr("FAIL %s\n  %s" % [test.get_method(), "\n  ".join(_failures)])
	quit(Suite.report("OpenUI language tests", passed, tests.size(), 32))


func _expect(actual: Variant, expected: Variant, label: String) -> void:
	Suite.compare(expected, actual, label, _failures)


func _opaque_components() -> void:
	var result := Parser.new().parse('item = TextContent("One")\n'
		+ 'root = TextContent("[" + item.typeName + "/" + [item, null].typeName + "/" + item["typeName"] + "]")')
	_expect(result.root.props.text, "[/,/]", "component member, pluck and index access return null")


func _serialize_deferred_dependencies() -> void:
	var parser := Parser.new()
	var source := 'root = Button("inc", @Set($count, $count + step))\nstep = 3\n$count = 0'
	var original := parser.parse(source)
	var serialized := Serializer.serialize(original.root, parser.library, original.state)
	_expect("step = 3" in serialized, true, "serializer keeps the referenced value statement")
	var restored := Runtime.new()
	restored.load_source(serialized)
	await restored.dispatch(restored.frame.root.props.action)
	_expect(restored.snapshot_state().values.get("$count"), 3.0, "first click uses the restored dependency")
	await restored.dispatch(restored.frame.root.props.action)
	_expect(restored.snapshot_state().values.get("$count"), 6.0, "Set still reads the current state at click time")
	original = parser.parse('root = Button("inc", @Set($count, $count + step))\n'
		+ 'step = scale * 3\nscale = 2\n$count = 0')
	serialized = Serializer.serialize(original.root, parser.library, original.state)
	_expect("step = scale * 3" in serialized and "scale = 2" in serialized, true,
		"serializer keeps transitive value statements")
	restored = Runtime.new()
	restored.load_source(serialized)
	await restored.dispatch(restored.frame.root.props.action)
	_expect(restored.snapshot_state().values.get("$count"), 6.0, "transitive dependencies survive reparse")
	restored.stop()

	source = 'root = Stack(@Each([1,2], "x", Button("choose", @Set($out, @Each([x,8,9], "x", x)))))'
	original = parser.parse(source)
	for program: String in [source, Serializer.serialize(original.root, parser.library, original.state)]:
		restored = Runtime.new(parser.library)
		restored.load_source(program)
		for index: int in 2:
			var button: Model.Element = restored.frame.root.props.children[index]
			await restored.dispatch(button.props.action)
			_expect(restored.snapshot_state().values.get("$out"), [index + 1, 8, 9],
				"Each collection sees the outer variable and template sees the inner variable")
		restored.stop()


func _stream_equality() -> void:
	var cases := {
		'a = [1]\nroot = TextContent("result " + (a == a))': "result false",
		'a = {x: 1}\nroot = TextContent("result " + (a == a))': "result false",
		'a = TextContent("one")\nroot = TextContent("result " + (a == a))': "result false",
		'a = TextContent("one")\nb = a\nroot = TextContent("result " + (b == a))': "result false",
		'a = [1]\nroot = (a == a) ? TextContent("same") : TextContent("distinct")': "distinct",
		'a = {x: 1}\nroot = TextContent("" + @Each([[a, a]], "p", p[0] == p[1])[0])': "false",
		'a = @Each([[1]], "x", [x, x])\nroot = TextContent("" + @Each(a, "p", p[0] == p[1])[0])': "true",
		'a = [[1]]\nroot = TextContent("" + @Each(a, "x", x == x)[0])': "true",
		'$items = [1]\nroot = TextContent("" + ($items == $items))': "true",
	}
	for source: String in cases:
		var parser := Parser.new()
		var batch := parser.parse(source)
		var expected: String = cases[source]
		_expect(batch.root.props.text, expected, "batch: " + source)
		for character: String in source:
			parser.push(character, false)
		var frame := parser.push("")
		_expect(frame.root.props.text, expected, "cached stream: " + source)
		_expect(parser.push("").root.props.text, expected, "warm cache: " + source)
		_expect(UncachedParser.new().push(source).root.props.text, expected, "uncached stream: " + source)
		_expect(parser.end().root.props.text, expected, "final stream: " + source)


func _builtin_field_paths() -> void:
	var parser := Parser.new(_library)
	var result := parser.parse('items = [{a:[{b:"z"}]}, {a:[{b:"v"}]}]\n'
		+ 'root = Text("" + @Count(@Filter(items, "a.b", "==", "v")) + "/"'
		+ ' + @Count(@Filter(items, "a.0.b", "==", "v")) + "/"'
		+ ' + @First(@Sort(items, "a.0.b")).a[0].b + "/"'
		+ ' + @First(@Sort(items, "a.b")).a[0].b + "/" + items[1].a.b[0])')
	_expect(result.summary().root.props.text, "0/1/v/z/v",
		"Filter and Sort traverse ordinary properties while expressions pluck array columns")


func _unicode_strings() -> void:
	var parser := Parser.new(_library)
	# JavaScript gives the two surrogate units separate indices. Godot exposes
	# each isolated unit and escaped NUL as U+FFFD at the String boundary.
	var source := 'emoji = "😀é"\nescaped = "\\ud83d\\ude00\\u00e9"\nnul = "A\\u0000B"\n'
	source += 'root = Text("" + emoji.length + "/" + emoji[0] + emoji[1] + emoji[2]'
	source += ' + "/" + emoji[3] + "/" + (emoji == escaped) + "/" + nul + "/" + nul.length)'
	var batch := parser.parse(source)
	_expect(batch.root.props.text, "3/��é//true/A�B/3", "UTF-16 indices and escaped NUL fallback")
	_expect(batch.errors, [], "escaped Unicode remains valid language input")
	for character: String in source:
		parser.push(character)
	_expect(parser.end().summary(), batch.summary(), "Unicode escapes survive split chunks")


func _sort_collation() -> void:
	var parser := Parser.new(_library)
	# Reference order from Intl.Collator("en-US"), with canonical equivalents stable.
	var result := parser.parse('labels = ["z", "ß", "s", "ss", "Æ", "ae", "Č", "C", "ø", "o"]\n'
		+ 'names = [{label:"e\\u0301", id:"first"}, {label:"é", id:"second"}]\n'
		+ 'root = Text("" + @Sort(labels, "") + "/" + @Sort(names, "label").id'
		+ ' + "/" + @Sort(names, "label", "desc").id)')
	_expect(result.root.props.text, "ae,Æ,C,Č,o,ø,s,ss,ß,z/first,second/first,second",
		"en-US Latin order includes expansions and stable equivalent keys")
	result = parser.parse('root = Text("" + @Sort(["β","Α","α","Β"], ""))')
	_expect(result.root.props.text, "α,Α,β,Β", "Greek letters sort by letter before case")


func _incremental_source() -> void:
	var body := '  # introduction\r\nroot = Stack([item]) // comment\nitem = Text("# // \\"quoted\\" arr]]")'
	var samples := [body, '```openui-lang\r\n' + body + '\n```\nDone.',
		'Intro\nroot = Text("Outside")\n```openui-lang\n' + body + '\n```',
		']]>openui:content?library=default\n```\n' + body + '\n```\n]]>openui:end',
		body + '\n]]>openui:context\n{}\n]]>openui:end\n]]>openui:content\nroot = Text("New")',
		'root = Text("keep ]]>openui:content?x\\ncontinued")\n//tail',
		'root = Text("first")\r\n\r\n ? Text("second") : Text("third")']
	for sample: String in samples:
		for step: int in [1, 7, 29]:
			var parser := Parser.new(_library)
			var reference := Parser.new(_library)
			reference._source = BatchSource.new()
			for offset: int in range(0, sample.length(), step):
				var chunk := sample.substr(offset, step)
				var expected := reference.push(chunk)
				var actual := parser.push(chunk)
				var label := "source parity at chunk %d (size %d)" % [offset, step]
				_expect(actual.summary(), expected.summary(), label)
				_expect(actual.statements, expected.statements, label + " statements")
			_expect(parser.end().summary(), reference.end().summary(), "source parity on end")


func _stream_dependencies() -> void:
	var parser := Parser.new(_library)
	var reference := UncachedParser.new(_library)
	var names := PackedStringArray()
	var chunks := PackedStringArray()
	for index: int in 160:
		names.append("label%d" % index)
		chunks.append('label%d = Text("Label %d")\n' % [index, index])
	chunks = PackedStringArray(["root = Stack([%s, alias, Text($draft)])\n" % ", ".join(names)]) + chunks
	chunks.append_array(["alias = label1\n", 'label1 = Text("Redefined")\n', '$draft = "saved"\n',
		'fetch = Query("load", input, [])\n', 'input = {name: $draft}\n', 'input = other\n',
		'other = {name: $other}\n', 'label2 = alias\n', 'alias = label2\n'])
	var first_label: Model.Element
	for index: int in chunks.size():
		var actual := parser.push(chunks[index])
		var expected := reference.push(chunks[index])
		var label := "dependency parity at chunk %d" % index
		_expect(actual.summary(), expected.summary(), label)
		_expect(actual.query_state_reads, expected.query_state_reads, label + " query state reads")
		if index == 1:
			first_label = actual.root.props.children[0]
		elif index > 1:
			_expect(is_same(actual.root.props.children[0], first_label), true, label + " unchanged label reused")
	_expect(parser.end().summary(), reference.end().summary(), "final tree, diagnostics and state match")


func _patch_empty_program() -> void:
	var parser := Parser.new(_library)
	var initial := "root = Text(orphan)\nroot = Text($draft)\n$draft = null\norphan = 7"
	var patch := "```openui-lang\n" + initial + "\n```"
	for base: String in ["", "# No existing statements"]:
		_expect(parser.merge(base, patch), "root = Text($draft)", "first patch deduplicates, deletes and prunes")
	var runtime := Runtime.new(_library)
	var frame := runtime.apply_patch(patch)
	_expect(frame.source, "root = Text($draft)", "first runtime edit stores the merged source")
	_expect(frame.orphans, [], "first runtime edit removes unreachable values")


func _retain_tools_in_edit() -> void:
	var parser := Parser.new(_library)
	var source := """root = Stack([oldPanel, title, action])
oldPanel = Text(oldQuery.data)
oldQuery = Query("old", oldArgs)
oldArgs = {}
$unusedTool = Mutation("unused", {})
title = Text(keptQuery.data)
keptQuery = Query("read", input.data)
input = Query("input", {})
action = Button("Run", @Run(keptMutation))
keptMutation = Mutation("save", args)
args = {value: "yes"}
$draft = "saved"
"""
	var edited := parser.parse(parser.merge(source, "root = Stack([title, action])"))
	_expect(edited.statements.keys(), ["root", "oldQuery", "oldArgs", "$unusedTool", "title",
		"keptQuery", "input", "action", "keptMutation", "args", "$draft"],
		"edit retains independent tools, their inputs, and state")
	var removed := parser.parse(parser.merge(edited.source, "oldQuery = null"))
	_expect(removed.statements.has("oldArgs"), false, "deleting the query releases its arguments")
	var branch := 'root = false ? Text("yes") :\n  true ? Text("no") : Text("other")'
	var merged := parser.merge('root = Text("before")', branch)
	_expect(parser.parse(merged).root.props.text, "no", "nested multiline conditional survives a patch")
	parser.push(branch.get_slice(":", 0) + ":")
	parser.push(branch.substr(branch.find(":") + 1))
	_expect(parser.end().root.props.text, "no", "conditional split at the false branch")
	var no_root := parser.parse(parser.merge(source, "root = null"))
	_expect(no_root.statements.size(), 11, "merge skips pruning without an explicit root")
	for patch: String in ["# Keep the current program\n// No edits", "No changes were needed."]:
		_expect(parser.merge(source, patch), source, "statement-free patch preserves exact source")
	var runtime := Runtime.new(_library)
	var before := runtime.load_source(source)
	_expect(is_same(runtime.apply_patch("// No edits"), before), true, "statement-free patch retains runtime frame")


func _numeric_keys() -> void:
	var parser := Parser.new(_library)
	var result := parser.parse('obj = {1.0: "one", 1e2: "hundred", "1.0": "quoted"}\n'
		+ 'root = Text(obj["1"] + "/" + obj.1.0 + "/" + obj["100"] + "/" + obj.1e2 + "/" + obj["1.0"])')
	_expect(result.summary().root, {"type": "Text", "props": {"text": "one/one/hundred/hundred/quoted"}},
		"numeric object keys and member tokens use the canonical number string")
	_expect(result.errors, [], "canonical and quoted keys coexist")


func _split_marker_and_literal() -> void:
	var parser := Parser.new(_library)
	for quote: String in ['"', "'"]:
		parser.begin_response()
		parser.push("root = Text(" + quote)
		var literal := ""
		for character: String in "arr]]":
			literal += character
			_expect(parser.push(character).summary().root.props.text, literal, "literal characters render as they arrive")
		parser.push(quote + ")\n")
		for character: String in "]]>openui:content?library=test\r":
			_expect(parser.push(character).summary().root.props.text, literal, "partial marker keeps the previous root")
		_expect(parser.push("\n").root, null, "completed marker starts a new response")
		parser.push('root = Text("new")')
		_expect(parser.end().summary().root.props.text, "new", "replacement content renders")


func _runtime_evaluates_once() -> void:
	var calls: Array[String] = []
	var runtime := Runtime.new(_library, null, {"Upper": func(args: Dictionary) -> String:
		calls.append(args.text)
		return str(args.text).to_upper()})
	var first := runtime.push('root = Text(@Upper("first"))')
	_expect(first.root.props.text, "FIRST", "runtime evaluates streamed props")
	_expect(calls, ["first"], "runtime evaluates a streamed function once")
	var final := runtime.end()
	_expect(final.root.props.text, "FIRST", "runtime evaluates final props")
	_expect(calls, ["first", "first"], "runtime finalization evaluates once")


func _partial_string() -> void:
	var parser := Parser.new(_library)
	var partial := parser.push('root = Text("hello\\')
	_expect(partial.incomplete, true, "mid-escape metadata")
	_expect(partial.root.props.text, "hello\\", "implicitly closed string")
	var completed := parser.push('nworld")')
	_expect(completed.incomplete, false, "closed string and call")
	_expect(completed.root.props.text, "hello\nworld", "completed escape")
	_expect(parser.end().summary(), parser.parse('root = Text("hello\\nworld")').summary(),
		"batch equivalence")


func _partial_call() -> void:
	var parser := Parser.new(_library)
	var partial := parser.push('root = Stack([Text("ready")')
	_expect(partial.incomplete, true, "open brackets")
	_expect(partial.root.props.children.size(), 1, "closed child in a pending array")
	var later := parser.push(', Text("next")])')
	_expect(later.incomplete, false, "closed brackets")
	_expect(later.root.props.children[1].props.text, "next", "second child")
	parser.end()
	_expect(parser.push('root = Text("another response")').root.props.text, "another response",
		"push after end")


func _missing_operand() -> void:
	var parser := Parser.new(_library)
	var partial := parser.push('root = Text("Total: " + ')
	_expect(partial.summary().root.props.text, "Total: ", "pending right operand evaluates as null")
	_expect(partial.errors.map(func(error: Dictionary) -> String: return error.code),
		["missing-operand"], "pending expression reports a recovery warning")
	var resumed := parser.push('"42")')
	_expect(resumed.summary().root.props.text, "Total: 42", "a later chunk supplies the operand")
	_expect(resumed.errors, [], "reparsing the tail clears the warning")
	var source := 'first = Text("Total: " + )\nroot = Stack([first, Text("next")])'
	var batch := parser.parse(source)
	var children: Array = batch.summary().root.props.children
	_expect(children.map(func(child: Dictionary) -> String: return child.props.text),
		["Total: ", "next"], "a recovered statement and its sibling both render")
	_expect(batch.errors.size(), 1, "final recovery keeps one warning")
	_expect(batch.errors[0].statementId, "first", "warning identifies the recovered statement")
	_expect(batch.errors[0].severity, "warning", "recovery warning severity")
	parser.begin_response()
	for character: String in source:
		parser.push(character)
	_expect(parser.end().summary(), batch.summary(), "recovery diagnostics match across chunk partitions")


func _forward_reference() -> void:
	var parser := Parser.new(_library)
	var first := parser.push('root = Stack([title, null])\n')
	_expect(first.unresolved, ["title"], "pending reference")
	_expect(first.root.props.children, [null], "only explicit null is retained")
	var second := parser.push('title = Text("Here")\n')
	_expect(second.unresolved, [], "resolved reference")
	_expect(second.root.props.children[0].statement_id, "title", "stable component id")
	_expect(second.root.props.children[0].props.text, "Here", "rendered reference")
	var third := parser.push('footer = Text("unused")')
	_expect(is_same(second.statements.root, third.statements.root), true,
		"completed statement reused without recompilation")


func _pending_duplicate() -> void:
	var parser := Parser.new(_library)
	var live := parser.push('root = Stack([title])\ntitle = Text("first")\ntitle = Text("last')
	_expect(live.root.props.children[0].props.text, "first", "completed definition wins while pending")
	_expect(parser.end().root.props.children[0].props.text, "last", "the final definition wins")


func _split_boundaries() -> void:
	var source := 'root = true\r\n  // comment\r\n  ? Text(data.label)\r\n  : {label: "else"}\r\ndata = {label: "yes"}'
	var expected := Parser.new(_library).parse(source)
	_expect(expected.root.props.text, "yes", "object branch ends before following statement")
	for position: int in range(source.length() + 1):
		var parser := Parser.new(_library)
		parser.push(source.left(position))
		parser.push(source.substr(position))
		var result := parser.end()
		_expect(result.summary(), expected.summary(), "stream split at %d" % position)
		_expect(result.statements, expected.statements, "statements at split %d" % position)


func _persistent_defaults() -> void:
	var runtime := Runtime.new(_library)
	runtime.push('root = Text($text)\n$text = "first')
	_expect(runtime.frame.state.get("$text"), "first", "provisional state default")
	runtime.push(' part"\n')
	_expect(runtime.frame.state.get("$text"), "first part", "continued default")
	runtime.push('$text = "last"')
	_expect(runtime.end().state.get("$text"), "last", "final redefinition sets untouched state")
	runtime.set_state("$text", "typed")
	runtime.apply_patch('$text = null\nroot = Text($text)')
	_expect(runtime.frame.root.props.text, "typed", "deleting a default preserves user state")
	runtime.stop()


func _default_library() -> void:
	var parser := Parser.new()
	_expect(parser.library.load_error, "", "default library loads")
	_expect(parser.library.components.size(), 84, "bundled component count")
	var result := parser.parse('root = Card([TextContent("Hello")])')
	_expect(result.summary().root, {"type": "Card", "props": {"children": [
		{"type": "TextContent", "props": {"text": "Hello"}},
	]}}, "default component signatures")


func _tool_dependencies() -> void:
	var calls: Array = []
	var tools := Tools.new({
		"List": func(args: Dictionary) -> Variant:
			calls.append(["List", args])
			return [args.term],
		"Detail": func(args: Dictionary) -> Variant:
			calls.append(["Detail", args])
			return args.id,
	})
	var runtime := Runtime.new(_library, tools)
	runtime.push('$term = "A"\nroot = Text(detail)\nfilters = {term: $term}\n'
		+ 'detail = Query("Detail", {id: @First(items)}, "waiting")\nitems = Query("List", filters, [])')
	_expect(runtime.frame.root.props.text, "waiting", "query default while streaming")
	_expect(calls, [], "queries wait while streaming")
	runtime.end()
	_expect(runtime.frame.root.props.text, "A", "dependent query after its predecessor")
	runtime.set_state("$term", "B")
	_expect(runtime.frame.root.props.text, "B", "dependent query invalidated through an alias")
	_expect(calls, [["List", {"term": "A"}], ["Detail", {"id": "A"}],
		["List", {"term": "B"}], ["Detail", {"id": "B"}]], "query order and arguments")
	runtime.stop()


func _refresh_order() -> void:
	var source := 'a = Query("source", {term:$term}, {key:""})'
	var detail := 'b = Query("detail", {key:a.key, term:$term}, {msg:"..."})'
	for statements: Array in [[source, detail], [detail, source]]:
		var calls: Array = []
		var tools := Tools.new()
		tools.register("source", func(args: Dictionary) -> Dictionary:
			if args.term == "second":
				await release_query
			return {"key": args.term.to_upper()})
		tools.register("detail", func(args: Dictionary) -> Dictionary:
			var message: String = args.key + ":" + args.term
			calls.append(message)
			return {"msg": message})
		var runtime := Runtime.new(_library, tools)
		runtime.load_source('$term = "first"\nroot = Text(b.msg)\n' + "\n".join(statements))
		runtime.start()
		runtime.set_state("$term", "second")
		_expect(runtime.frame.root.props.text, "FIRST:first", "retain the last consistent detail")
		release_query.emit()
		await process_frame
		_expect(calls, ["FIRST:first", "SECOND:second"], "one detail per source revision")
		_expect(runtime.frame.root.props.text, "SECOND:second", "resolved detail")
		runtime.stop()


func _computed_values() -> void:
	var parser := Parser.new()
	for pair: Array in [["missing", "0"], ["null", "1"], ["false ? 1 : missing", "1"]]:
		var frame := parser.parse('root = TextContent("" + @Count([' + pair[0] + ']))')
		_expect(frame.root.props.text, pair[1], pair[0])
	var input := parser.parse('root = Input("q", null, null, null, $q = prefix + $value)\nprefix = "pre-"')
	var restored := Runtime.new()
	restored.load_source(Serializer.serialize(input.root, parser.library))
	var field := Model.Field.new("q", "input", restored.frame.root.props.value)
	restored.write_field(field, "Ada")
	_expect(restored.frame.state.get("$q"), "pre-Ada", "serialized assignment keeps its dependency")
	_expect(restored.frame.state.has("$value"), false, "edit value is local")
	var fraction := parser.parse('root = TextContent("" + (1 / 7))')
	_expect(fraction.root.props.text, "0.14285714285714285", "round the original fraction")
	var filtered := parser.parse('root = TextContent("" + @Count(@Filter([1,2], "", "+", 1)))')
	_expect(filtered.root.props.text, "0", "unsupported filter operator")
	var malformed := parser.parse('root = Stack([bad, TextContent("OK")])\nbad = TextContent(+)')
	_expect(malformed.root.props.children.size(), 1, "malformed sibling omitted")
	_expect(malformed.errors.any(func(error: Dictionary) -> bool:
		return error.code == "parse-exception" and error.get("statementId") == "bad"), true,
		"malformed statement identified")


func _stale_query() -> void:
	var tools := Tools.new()
	tools.register("Search", func(args: Dictionary) -> Variant:
		if args.term == "old":
			await release_query
		return args.term)
	var runtime := Runtime.new(_library, tools)
	runtime.load_source('$term = "old"\nroot = Text(result)\nresult = Query("Search", {term: $term}, "initial")')
	runtime.start()
	_expect(runtime.query_status("result").get("__openui_loading"), true, "query loading")
	runtime.set_state("$term", "new")
	_expect(runtime.frame.root.props.text, "new", "new request can finish first")
	release_query.emit()
	await process_frame
	_expect(runtime.frame.root.props.text, "new", "stale completion ignored")
	runtime.stop()


func _query_cycle() -> void:
	var calls: Array = []
	var runtime := Runtime.new(_library, Tools.new({"Search": func(args: Dictionary) -> Array:
		calls.append(args)
		return []}))
	runtime.load_source('root = Text(a)\na = Query("Search", {x: b}, "default")\n'
		+ 'b = Query("Search", {x: a}, [])\nc = Query("Search", {x: b}, [])')
	runtime.start()
	_expect(runtime.frame.root.props.text, "default", "cycle retains default")
	_expect(runtime.frame.errors.map(func(error: Dictionary) -> String: return error.code),
		["query-cycle"], "one diagnostic for the cycle")
	_expect(calls, [], "cycle and its dependents wait")
	runtime.stop()


func _mutation_in_flight() -> void:
	var calls: Array = []
	var events: Array = []
	var tools := Tools.new()
	tools.register("Save", func(args: Dictionary) -> Variant:
		calls.append(args)
		await release_mutation
		return Tools.failure("Offline"))
	var runtime := Runtime.new(_library, tools)
	runtime.action_emitted.connect(func(event: Dictionary) -> void: events.append(event))
	runtime.load_source('root = Stack([Button("Save", go), Text(task.status)])\n'
		+ 'go = Action([@Run(task), @ToAssistant("Saved")])\ntask = Mutation("Save", {})')
	runtime.start()
	var action: Model.Action = runtime.frame.root.props.children[0].props.action
	_dispatch_without_wait(runtime, action)
	_expect(runtime.frame.root.props.children[1].props.text, "loading", "mutation loading result")
	_expect(await runtime.dispatch(action), false, "duplicate mutation rejected")
	release_mutation.emit()
	await runtime.wait_idle()
	_expect(runtime.frame.root.props.children[1].props.text, "error", "mutation error result")
	_expect(runtime.frame.errors[0].code, "tool-error", "mutation diagnostic")
	_expect(calls.size(), 1, "host invoked once")
	_expect(events, [], "failed mutation stops action plan")
	runtime.stop()


func _dispatch_without_wait(runtime: Runtime, action: Model.Action) -> void:
	await runtime.dispatch(action)


func _each_scope() -> void:
	var parser := Parser.new(_library)
	var result := parser.parse('root = Text(@Each(["local"], "t", helper)[0])\nhelper = t\nt = "global"')
	_expect(result.summary().root, {"type": "Text", "props": {"text": "global"}},
		"a named helper resolves references in its declaration scope")
	_expect(result.errors, [], "shadowed global reference resolves without errors")


func _action_capture() -> void:
	var runtime := Runtime.new(_library)
	runtime.load_source('$prefix = "a"\nitem = "global"\nhelper = item\nroot = Stack(@Each(["x", "y"], "item", '
		+ 'Button(item, @Set($picked, $prefix + item + helper))))')
	runtime.set_state("$prefix", "b")
	await runtime.dispatch(runtime.frame.root.props.children[1].props.action)
	_expect(runtime.frame.state.get("$picked"), "byglobal",
		"dispatch uses captured loop value, live state and declaration-scoped helper")


func _form_validation() -> void:
	var runtime := Runtime.new(_library)
	var events: Array = []
	runtime.action_emitted.connect(func(event: Dictionary) -> void: events.append(event))
	runtime.load_source('root = Button("Save", @ToAssistant("Saved"))')
	var field := Model.Field.new("email", "input", "", {"required": true, "email": true})
	var action: Variant = runtime.frame.root.props.action
	_expect(await runtime.dispatch(action, "settings", [field]), false, "invalid form blocks action")
	_expect(runtime.field_errors("settings").has("email"), true, "field message retained")
	runtime.write_field(field, "a@b.co", "settings")
	_expect(await runtime.dispatch(action, "settings", [field]), true, "valid form submits")
	_expect(events.size(), 1, "one host event")


func _error_signals() -> void:
	var runtime := Runtime.new(_library)
	var changes: Array = []
	runtime.errors_changed.connect(func(errors: Array) -> void: changes.append(errors))
	runtime.load_source('root = $show ? Stack([]) : null')
	_expect(runtime.frame.errors[0].source, "runtime", "computed root error")
	runtime.set_state("$show", false)
	_expect(changes.size(), 1, "unchanged errors suppressed")
	runtime.set_state("$show", true)
	_expect(changes.back(), [], "root recovery emits empty errors")
	runtime.report_render_error("Draw failed")
	_expect(changes.back()[0].code, "render-error", "renderer failure reaches host")
	runtime.push('root = Stack([])')
	_expect(changes.back(), [], "new stream clears errors")
	runtime.end()
	_expect(changes.size(), 4, "no duplicate empty errors")
	runtime.report_render_error("Draw failed")
	runtime.begin_response()
	_expect(changes.back(), [], "explicit response start clears errors before the first chunk")
	runtime.push("root = Stack([])")
	runtime.end()
	_expect(changes.size(), 6, "first chunk does not repeat recovery")


func _nesting_limit() -> void:
	var parser := Parser.new(_library)
	var parsed := parser.parse("root = " + "(".repeat(120) + "Text(\"yes\")" + ")".repeat(120))
	_expect(parsed.errors[0].code, "parse-exception", "nesting limit reports structured error")
	_expect(parsed.root, null, "over-nested root is omitted")
	var oversized := 'unrelated = ' + "(".repeat(100) + '"ignored"' + ")".repeat(100)
	var source := oversized + '\nroot = Text("still here")'
	var batch := parser.parse(source)
	_expect(batch.summary().root, {"type": "Text", "props": {"text": "still here"}},
		"over-nested statement preserves unrelated root")
	_expect(batch.errors.size(), 1, "one nesting diagnostic")
	_expect(batch.errors[0].statementId, "unrelated", "diagnostic identifies the dropped statement")
	parser.push(oversized + "\n")
	parser.push('root = Text("still here")')
	_expect(parser.end().summary(), batch.summary(), "streaming keeps the same root and nesting diagnostic")
