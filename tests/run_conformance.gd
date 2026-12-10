extends SceneTree

const Suite = preload("fixture_suite.gd")
const Library = preload("../addons/openui/lang/openui_library_spec.gd")
const Parser = preload("../addons/openui/lang/openui_parser.gd")
const Serializer = preload("../addons/openui/lang/openui_serializer.gd")
const Validation = preload("../addons/openui/lang/openui_validation.gd")

var library: Library


func _initialize() -> void:
	library = Library.load_file(Suite.FIXTURES.path_join("library.json"))
	var programs := Suite.cases("expected.json")
	var validations := Suite.cases("validation.json")
	var passed := 0
	for case_id: String in programs + validations:
		var failures: Array[String] = []
		if case_id in validations:
			var cases: Array = Suite.json(case_id, "validation.json")["cases"]
			for item: Dictionary in cases:
				Suite.compare(item["valid"], Validation.check(item["value"], item["rules"]).is_empty(),
					"validation for %s" % JSON.stringify(item["value"]), failures)
		else:
			_check_case(case_id, failures)
		if failures.is_empty():
			passed += 1
		else:
			printerr("FAIL %s\n  %s" % [case_id, "\n  ".join(failures)])
	var status := Suite.report("OpenUI 1.0 level 1", passed, programs.size() + validations.size(), 59)
	status |= _check_chunk_partitions()
	quit(status)


func _check_chunk_partitions() -> int:
	var sources := PackedStringArray([
		'root = Stack([title, body])\n// stream comment\ntitle = Text("Café # \\\"UI\\\"")\n'
			+ '$flag = true\nbody = $flag\n  ? Text("https://example.org")\n  : Text("other")\n# trailing',
		'root = Text("superseded")\n\n```openui-lang\nroot = Stack([title])\ntitle = Text("new")\n```\n',
		'root = Text("discarded")\n]]>openui:content?library=test\r\n'
			+ 'root = Stack([a])\r\na = Text("Old")\r\na = Text("New")\r\n'
			+ ']]>openui:context\n{"ignored":true}\n]]>openui:end',
		'root = Stack([header])\nheader = Text("ends mid-escape \\',
	])
	var passed := 0
	var random := RandomNumberGenerator.new()
	random.seed = 6
	var parser := Parser.new(library, Suite.functions())
	for source: String in sources:
		var batch := parser.parse(source)
		for partition: int in 6:
			parser.begin_response()
			var offset := 0
			while offset < source.length():
				var width := 1 if partition == 0 else random.randi_range(1, 23)
				parser.push(source.substr(offset, width))
				offset += width
			var streamed := parser.end()
			var failures: Array[String] = []
			Suite.compare(batch.statements, streamed.statements, "partitioned statements", failures)
			Suite.compare(batch.summary(), streamed.summary(), "partitioned result", failures)
			if failures.is_empty():
				passed += 1
			else:
				printerr("FAIL chunk partition %d for %s\n  %s" % [partition,
					source.get_slice("\n", 0), "\n  ".join(failures)])
	return Suite.report("OpenUI final chunk partition parity", passed, sources.size() * 6, 24)


func _check_case(case_id: String, failures: Array[String]) -> void:
	var expected: Dictionary = Suite.json(case_id, "expected.json")
	var parser := Parser.new(library, Suite.functions())
	var source := Suite.read(case_id, "input.oui") if FileAccess.file_exists(
		Suite.FIXTURES.path_join(case_id).path_join("input.oui")) else ""
	if FileAccess.file_exists(Suite.FIXTURES.path_join(case_id).path_join("chunks.json")):
		var chunks: Array = Suite.json(case_id, "chunks.json")
		for chunk: String in chunks:
			parser.push(chunk)
		var streamed := parser.end()
		_check_result(expected, streamed.summary(), failures)
		source = "".join(chunks)
		var batch := parser.parse(source)
		Suite.compare(batch.statements, streamed.statements, "streaming and batch statements", failures)
		Suite.compare(batch.summary(), streamed.summary(), "streaming and batch results", failures)
	if FileAccess.file_exists(Suite.FIXTURES.path_join(case_id).path_join("patch.oui")):
		source = parser.merge(source, Suite.read(case_id, "patch.oui"))
	var result := parser.parse(source)
	_check_result(expected, result.summary(), failures)
	if "-roundtrip-" in case_id:
		var serialized := Serializer.serialize(result.root, library, result.state)
		Suite.compare(expected.root, parser.parse(serialized).summary().root, "round-trip root", failures)


func _check_result(expected: Dictionary, actual: Dictionary, failures: Array[String]) -> void:
	for key: String in ["root", "incomplete", "state", "statements"]:
		if expected.has(key):
			Suite.compare(expected[key], actual[key], key, failures)
	for key: String in ["unresolved", "orphans"]:
		Suite.compare(_as_set(expected[key]), _as_set(actual[key]), key, failures)
	Suite.compare(expected.errors.size(), actual.errors.size(), "error count", failures)
	_match_errors(expected.errors, actual.errors, failures)
	_match_errors(expected.get("errorObjects", []), actual.errors, failures)


func _as_set(items: Array) -> Dictionary:
	var result := {}
	for item: String in items:
		result[item] = true
	return result


func _match_errors(expected: Array, actual: Array, failures: Array[String]) -> void:
	var claims := expected.duplicate()
	claims.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.size() > b.size())
	var remaining := actual.duplicate()
	for claim: Dictionary in claims:
		var index := -1
		for candidate: int in remaining.size():
			if Suite.subset(claim, remaining[candidate]):
				index = candidate
				break
		if index == -1:
			failures.append("Expected error %s in %s" % [JSON.stringify(claim), JSON.stringify(actual)])
		else:
			remaining.remove_at(index)
