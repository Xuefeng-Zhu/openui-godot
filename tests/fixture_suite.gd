extends RefCounted

const Schema = preload("../addons/openui/lang/openui_schema.gd")
const FIXTURES := "res://tests/fixtures/1.0"


static func cases(filename: String) -> PackedStringArray:
	var found := PackedStringArray()
	for area in DirAccess.get_directories_at(FIXTURES):
		var folder := FIXTURES.path_join(area)
		for name in DirAccess.get_directories_at(folder):
			if FileAccess.file_exists(folder.path_join(name).path_join(filename)):
				found.append(area.path_join(name))
	found.sort()
	return found


static func read(case_id: String, filename: String) -> String:
	return FileAccess.get_file_as_string(FIXTURES.path_join(case_id).path_join(filename))


static func json(case_id: String, filename: String) -> Variant:
	return JSON.parse_string(read(case_id, filename))


static func functions() -> Dictionary:
	return {"Upper": func(args: Dictionary) -> String: return str(args.get("text", "")).to_upper()}


static func subset(expected: Dictionary, actual: Dictionary) -> bool:
	for key: String in expected:
		if not Schema.json_equal(expected[key], actual.get(key)):
			return false
	return true


static func compare(expected: Variant, actual: Variant, label: String, failures: Array[String]) -> void:
	if not Schema.json_equal(expected, actual):
		failures.append("%s expected %s, got %s" % [label, JSON.stringify(expected), JSON.stringify(actual)])


static func report(suite: String, passed: int, total: int, expected_total: int) -> int:
	print("%s: %d/%d passed" % [suite, passed, total])
	if total != expected_total:
		printerr("Expected %d cases, discovered %d" % [expected_total, total])
	return int(passed != total or total != expected_total)
