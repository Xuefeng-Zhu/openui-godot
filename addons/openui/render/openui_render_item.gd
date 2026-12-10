extends RefCounted
## One retained component, with a stable outer node and replaceable native content.

const Model = preload("../lang/openui_model.gd")

var shell := VBoxContainer.new()
var placeholder := Label.new()
var control: Control
var body: Control
var extra: Dictionary = {}
var element: Model.Element
var field: Model.Field
var scope := ""
var seen := 0


func _init(id: String) -> void:
	shell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	shell.set_meta("openui_statement", id)
	placeholder.text = "..."
	placeholder.custom_minimum_size.y = 32
	placeholder.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	placeholder.add_theme_color_override("font_color", Color("#8995ab"))
	placeholder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shell.add_child(placeholder)


func mount(native: Control, child_container: Control = null) -> void:
	control = native
	body = child_container
	shell.add_child(native)


func clear() -> void:
	if is_instance_valid(control):
		shell.remove_child(control)
		control.queue_free()
	if extra.has("error"):
		var error: Label = extra.error
		shell.remove_child(error)
		error.queue_free()
	control = null
	body = null
	field = null
	extra.clear()
