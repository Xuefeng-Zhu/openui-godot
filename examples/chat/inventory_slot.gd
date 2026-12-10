extends RefCounted
## Signal Ridge's native inventory count display.

const PROPS := {
	"type": "object",
	"description": "Show a named Signal Ridge inventory count from relay_inventory.",
	"properties": {
		"item": {"type": "string"},
		"quantity": {"type": "integer", "minimum": 0},
	},
	"required": ["item", "quantity"],
}


static func build(props: Dictionary) -> Control:
	var slot := PanelContainer.new()
	slot.theme_type_variation = &"OpenUIInfo"
	var label := Label.new()
	label.text = "%s  ·  %d" % [props.item, props.quantity]
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slot.add_child(label)
	return slot
