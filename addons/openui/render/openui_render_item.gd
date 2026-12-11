extends RefCounted
## One retained component, with a stable outer node and replaceable native content.

const Model = preload("../lang/openui_model.gd")
const Palette = preload("../theme/openui_theme.gd")
const ComponentContext = preload("openui_component_context.gd")

const Shimmer = preload("openui_skeleton.gdshader")

class Shell extends VBoxContainer:
	var reveal_target: Control
	var reveal_offset := 0.0:
		set(value):
			if is_instance_valid(reveal_target):
				reveal_target.position.y += value - reveal_offset
			reveal_offset = value

	func _ready() -> void:
		sort_children.connect(_apply_reveal_offset)

	func _apply_reveal_offset() -> void:
		if is_instance_valid(reveal_target):
			reveal_target.position.y += reveal_offset


var shell := Shell.new()
var placeholder := Panel.new()
var _reveal: Tween
var control: Control
var body: Control
var extra: Dictionary = {}
var element: Model.Element
var field: Model.Field
var context: ComponentContext
var scope := ""
var seen := 0
var draw_index := 0
## Number of consecutive entries in draw order, including this item, eligible for reuse.
var reusable_span := 0
var submitter_key := ""


func _init(id: String) -> void:
	shell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	shell.set_meta("openui_statement", id)
	placeholder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shell.add_child(placeholder)


func update_placeholder(animate: bool, palette: Theme) -> void:
	var style_source := palette if palette.has_stylebox("panel", "OpenUISkeleton") else Palette.DARK
	var style := style_source.get_stylebox("panel", "OpenUISkeleton")
	placeholder.custom_minimum_size.y = Palette.metric(placeholder, "min_height", "OpenUISkeleton")
	if placeholder.get_theme_stylebox("panel") != style:
		placeholder.add_theme_stylebox_override("panel", style)
	if animate:
		if placeholder.material == null:
			var shimmer := ShaderMaterial.new()
			shimmer.shader = Shimmer
			placeholder.material = shimmer
		placeholder.material.set_shader_parameter("shimmer_tint", Palette.color(placeholder, "shimmer", "OpenUISkeleton"))
	else:
		placeholder.material = null


func reveal() -> void:
	if not control.is_inside_tree():
		return
	shell.reveal_target = control
	shell.reveal_offset = 7.0
	control.modulate.a = 0.0
	_reveal = shell.create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_reveal.tween_property(control, "modulate:a", 1.0, 0.18)
	_reveal.tween_property(shell, "reveal_offset", 0.0, 0.18)
	_reveal.chain().tween_callback(shell.set.bind("reveal_target", null))


func mount(native: Control, child_container: Control = null) -> void:
	control = native
	body = child_container
	native.size_flags_vertical |= Control.SIZE_EXPAND
	shell.add_child(native)


func clear() -> void:
	if _reveal != null:
		_reveal.kill()
		_reveal = null
	shell.reveal_offset = 0.0
	shell.reveal_target = null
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
	context = null
	extra.clear()
