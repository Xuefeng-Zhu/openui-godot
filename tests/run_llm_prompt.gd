extends SceneTree
## Compares UTF-8 bytes with the pinned lang-core generator's local prompts.

const Prompt = preload("../addons/openui/llm/openui_prompt.gd")
const Provider = preload("../addons/openui/lang/openui_tool_provider.gd")
const Library = preload("../addons/openui/lang/openui_library_spec.gd")
const FIXTURES := "res://tests/fixtures/prompts/"
var _passed := 0


func _initialize() -> void:
	var cases: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(FIXTURES + "options.json"))
	for fixture: String in cases:
		var library: Library = Library.load_file()
		if fixture == "tools":
			_check(library.register_component("InventorySlot", {
				"type": "object",
				"description": "An inventory card.\nCan open a link or continue the conversation.",
				"properties": {
					"item": {"type": "string"},
					"children": {"type": "array", "items": {"$ref": "#/$defs/TextContent"}},
					"share": {"anyOf": [{"$ref": "#/$defs/OpenUrl"}, {"$ref": "#/$defs/ToAssistant"}]},
				},
				"required": ["item"],
			}, func(_props: Dictionary) -> Control: return Label.new()) == OK, "register inventory card")
		var prompt := Prompt.generate(library, cases[fixture])
		var expected := FileAccess.get_file_as_bytes(FIXTURES + fixture + ".txt")
		_check_bytes(prompt, expected, fixture)
	var provider := Provider.new()
	provider.register("reserve_item", func(_args: Dictionary) -> bool: return true)
	provider.register("list_inventory", func(_args: Dictionary) -> Array: return [])
	provider.unregister("list_inventory")
	_check(provider.descriptions() == ["reserve_item"], "tool advertisement follows registration")

	print("OpenUI system prompt: %d/6 passed" % _passed)
	quit(0 if _passed == 6 else 1)


func _check_bytes(prompt: String, expected: PackedByteArray, label: String) -> void:
	var actual := prompt.to_utf8_buffer()
	if actual == expected and not expected.is_empty():
		_passed += 1
		return
	var index := 0
	while index < mini(actual.size(), expected.size()) and actual[index] == expected[index]:
		index += 1
	push_error("%s prompt differs at byte %d. Expected %s, received %s" % [
		label, index, expected.slice(index, index + 120).get_string_from_utf8(),
		actual.slice(index, index + 120).get_string_from_utf8(),
	])


func _check(condition: bool, label: String) -> void:
	if condition:
		_passed += 1
	else:
		push_error("Failed: " + label)
