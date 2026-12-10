extends RefCounted
## Session-local game state behind the generated inventory, reservations, and notes.

const Provider = preload("../../addons/openui/lang/openui_tool_provider.gd")
const ITEM_SCHEMA := {"type": "object", "properties": {
	"name": {"type": "string"}, "available": {"type": "integer"}, "purpose": {"type": "string"},
}}
const INVENTORY_SCHEMA := {"type": "object", "properties": {
	"items": {"type": "array", "items": ITEM_SCHEMA}, "reserved": {"type": "integer"},
}}

signal changed

var tools := Provider.new()
var reserved := 0
var notes: Array[String] = []
var _items: Array[Dictionary] = [
	{"name": "Field kit", "available": 6, "purpose": "Relay repair"},
	{"name": "Flux cell", "available": 12, "purpose": "Backup power"},
	{"name": "Signal flare", "available": 4, "purpose": "Trail marking"},
]


func _init() -> void:
	tools.register("relay_inventory", _inventory, {
		"description": "Read the current relay supplies and the number of reserved field kits.",
		"annotations": {"readOnlyHint": true},
		"outputSchema": INVENTORY_SCHEMA,
	})
	tools.register("reserve_field_kit", _reserve, {
		"description": "Reserve one field kit for the player. Invoke only from a button action.",
		"outputSchema": {"type": "object", "properties": {"reserved": {"type": "integer"}}},
	})
	tools.register("relay_notes", _list_notes, {
		"description": "Read notes recorded by the player. Response holds parallel arrays of report IDs and note text.",
		"annotations": {"readOnlyHint": true},
		"outputSchema": {"type": "object", "properties": {
			"ids": {"type": "array", "items": {"type": "string"}},
			"notes": {"type": "array", "items": {"type": "string"}},
		}},
	})


func available_kits() -> int:
	return _items[0].available


func record_note(text: String) -> void:
	var clean := text.strip_edges()
	if clean.is_empty():
		return
	notes.append(clean.left(160))
	changed.emit()


func _inventory(_args: Dictionary) -> Dictionary:
	return {"items": _items.duplicate(true), "reserved": reserved}


func _reserve(_args: Dictionary) -> Variant:
	if available_kits() == 0:
		return Provider.failure("The outpost is out of field kits.")
	_items[0].available -= 1
	reserved += 1
	changed.emit()
	return {"reserved": reserved}


func _list_notes(_args: Dictionary) -> Dictionary:
	var labels: Array[String] = []
	for index: int in notes.size():
		labels.append("Report %02d" % (index + 1))
	return {"ids": labels, "notes": notes.duplicate()}
