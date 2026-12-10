extends RefCounted
## Signal Ridge's native inventory count display.

const Context = preload("../../addons/openui/render/openui_component_context.gd")

const PROPS := {
	"type": "object",
	"description": "Show a named Signal Ridge inventory count from relay_inventory.",
	"properties": {
		"item": {"type": "string"},
		"quantity": {"type": "integer", "minimum": 0},
	},
	"required": ["item", "quantity"],
}


class Slot extends PanelContainer:
	var _label := Label.new()

	func _init() -> void:
		theme_type_variation = &"OpenUIInfo"
		_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		add_child(_label)

	func update_openui_props(props: Dictionary, _context: Context) -> void:
		_label.text = "%s  ·  %d" % [props.item, props.quantity]


static func build(props: Dictionary) -> Control:
	var slot := Slot.new()
	slot.update_openui_props(props, null)
	return slot
