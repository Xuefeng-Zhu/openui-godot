extends Control
## Reserves no inline space and presents its children on a viewport overlay.

signal dismissed

const STACK_META := &"_openui_modals"
const Palette = preload("../theme/openui_theme.gd")

var body := VBoxContainer.new()
var backdrop := ColorRect.new()
var panel := PanelContainer.new()
var close_button := Button.new()
var _title := Label.new()
var _layer := CanvasLayer.new()
var _scroll := ScrollContainer.new()
var _return_focus: Control
var _open := false
var _preferred_width := 0


func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_layer)
	_layer.add_child(backdrop)
	backdrop.hide()
	backdrop.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	backdrop.gui_input.connect(_backdrop_input)
	var center := CenterContainer.new()
	center.mouse_filter = MOUSE_FILTER_IGNORE
	backdrop.add_child(center)
	center.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	center.add_child(panel)
	var column := VBoxContainer.new()
	panel.add_child(column)
	var header := HBoxContainer.new()
	column.add_child(header)
	_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_title.size_flags_horizontal = SIZE_EXPAND_FILL
	header.add_child(_title)
	close_button.text = "Close"
	close_button.pressed.connect(dismissed.emit)
	header.add_child(close_button)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	column.add_child(_scroll)
	body.size_flags_horizontal = SIZE_EXPAND_FILL
	_scroll.add_child(body)
	body.minimum_size_changed.connect(_fit)
	backdrop.resized.connect(_fit)
	visibility_changed.connect(_sync_visibility)

func _enter_tree() -> void:
	get_viewport().gui_focus_changed.connect(_guard_focus)


func _ready() -> void:
	_fit()
	_sync_visibility()


func configure(title: String, width: String, open: bool) -> void:
	backdrop.color = Palette.color(backdrop, "backdrop", "OpenUIModal")
	_title.text = title
	_preferred_width = Palette.metric(backdrop, "width_" + (width if width in ["sm", "md", "lg"] else "md"), "OpenUIModal")
	_fit()
	set_open(open)


func set_open(open: bool) -> void:
	_open = open
	_sync_visibility()


func _fit() -> void:
	if not is_inside_tree():
		return
	var viewport_size := get_viewport_rect().size
	panel.custom_minimum_size.x = minf(_preferred_width, viewport_size.x * 0.92)
	_scroll.custom_minimum_size.y = minf(body.get_combined_minimum_size().y, viewport_size.y * 0.72)


func _sync_visibility() -> void:
	var show_overlay := _open and is_visible_in_tree()
	if show_overlay == backdrop.visible:
		return
	if not show_overlay:
		_hide_overlay()
		return
	var stack := _stack()
	_return_focus = get_viewport().gui_get_focus_owner()
	_layer.layer = 100 if stack.is_empty() else stack.back()._layer.layer + 1
	stack.append(self)
	get_viewport().set_meta(STACK_META, stack)
	backdrop.show()
	close_button.grab_focus()


func _exit_tree() -> void:
	get_viewport().gui_focus_changed.disconnect(_guard_focus)
	if backdrop.visible:
		_hide_overlay()


func _hide_overlay() -> void:
	var stack := _stack()
	var was_top := _is_top()
	# A covered dialog can disappear while another dialog owns focus.
	var index := stack.find(self)
	if index >= 0 and index + 1 < stack.size():
		var next: Control = stack[index + 1]
		if is_instance_valid(next._return_focus) and panel.is_ancestor_of(next._return_focus):
			next._return_focus = _return_focus
	stack.erase(self)
	if stack.is_empty():
		get_viewport().remove_meta(STACK_META)
	backdrop.hide()
	if was_top and is_instance_valid(_return_focus) and _return_focus.is_visible_in_tree():
		_return_focus.grab_focus()
	_return_focus = null


func _stack() -> Array:
	return get_viewport().get_meta(STACK_META, [])


func _is_top() -> bool:
	var stack := _stack()
	return not stack.is_empty() and stack.back() == self


func _guard_focus(focused: Control) -> void:
	if _is_top() and not panel.is_ancestor_of(focused):
		_restore_focus.call_deferred()


func _restore_focus() -> void:
	if is_inside_tree() and _is_top():
		var focused := get_viewport().gui_get_focus_owner()
		if not is_instance_valid(focused) or not panel.is_ancestor_of(focused):
			close_button.grab_focus()


func _input(event: InputEvent) -> void:
	if not backdrop.visible or not _is_top() or not event.is_pressed():
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		dismissed.emit()
	elif event.is_action_pressed("ui_focus_next") or event.is_action_pressed("ui_focus_prev"):
		var controls: Array[Control] = []
		_collect_focus(panel, controls)
		var index := controls.find(get_viewport().gui_get_focus_owner())
		var step := -1 if event.is_action_pressed("ui_focus_prev") else 1
		controls[posmod(index + step, controls.size())].grab_focus()
		get_viewport().set_input_as_handled()


func _collect_focus(parent: Node, controls: Array[Control]) -> void:
	for child: Node in parent.get_children():
		if child is Control and child.is_visible_in_tree():
			if child.focus_mode == FOCUS_ALL and (not child is BaseButton or not child.disabled):
				controls.append(child)
			_collect_focus(child, controls)


func _backdrop_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		dismissed.emit()
