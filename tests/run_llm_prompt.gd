extends SceneTree
## Checks prompt flags, component ordering and advertisements for registered tools.

const Prompt = preload("../addons/openui/llm/openui_prompt.gd")
const Provider = preload("../addons/openui/lang/openui_tool_provider.gd")
const Library = preload("../addons/openui/lang/openui_library_spec.gd")
var _passed := 0


func _initialize() -> void:
	var library: Library = Library.load_file()
	var plain := Prompt.generate(library)
	var missing := PackedStringArray()
	for component: Dictionary in library.document.components.values():
		if component.signature not in plain:
			missing.append(component.signature)
	_check(missing.is_empty() and "root = Stack(...)" in plain and plain.find("### Content") > plain.find("### Layout"),
		"all 84 component signatures and group order")
	_check(plain == Prompt.generate(library), "stable for the same inputs")
	_check("Query(" not in plain and "@Run(" not in plain and "@Set(" not in plain
		and "@ToAssistant(" in plain, "plain prompt gates tools and state actions")

	var provider := Provider.new()
	provider.register("list_inventory", func(_args: Dictionary) -> Array: return [], {
		"description": "Read the current inventory from Godot.",
		"inputSchema": {"type": "object", "properties": {"slots": {"type": "integer"}}},
		"outputSchema": {"type": "object", "properties": {"items": {"type": "array", "items": {"type": "string"}}}},
	})
	provider.register("reserve_item", func(_args: Dictionary) -> bool: return true)
	var tools := Prompt.generate(library, {"tools": provider.descriptions(), "examples": [],
		"additionalRules": ["Use short labels."], "inlineMode": true, "editMode": true})
	_check("list_inventory(slots?: number) → {items?: string[]}" in tools
		and "Read the current inventory from Godot." in tools and 'list_inventory: `{"items":[]}`' in tools
		and "- reserve_item" in tools, "tool names, schemas, descriptions, and output defaults")
	_check("@Each(" in tools and "@Run(" in tools and "@Reset(" in tools and "## Inline mode" in tools
		and "## Edit mode" in tools and "Use short labels." in tools and "## Examples" not in tools,
		"explicit flags and examples")
	provider.unregister("list_inventory")
	_check(provider.descriptions() == ["reserve_item"], "tool advertisement follows registration")

	print("OpenUI system prompt: %d/6 passed" % _passed)
	quit(0 if _passed == 6 else 1)


func _check(condition: bool, label: String) -> void:
	if condition:
		_passed += 1
	else:
		push_error("Failed: " + label)
