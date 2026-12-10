extends SceneTree
## Exercises native widgets through their Controls and the shared runtime.

const Suite = preload("fixture_suite.gd")
const View = preload("../addons/openui/render/openui_view.gd")

const MODAL_SOURCE := """
root = Stack([launch, dialog])
$shown = false
launch = Button("Open", @Set($shown, true))
dialog = Modal("Field notes", $shown, [form], "sm")
form = Form("notes", Buttons([]), [FormControl("Note", field)])
field = Input("note")
"""


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var modal := await _check_modal()
	quit(Suite.report("OpenUI native modal", modal, 8, 8))


func _mount() -> View:
	var view := View.new()
	view.load_remote_images = false
	root.add_child(view)
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return view


func _check_modal() -> int:
	var passed := 0
	var view := _mount()
	view.set_response(MODAL_SOURCE)
	var modal := view.control_for("dialog")
	var launch := view.control_for("launch") as Button
	var field := view.control_for("field") as LineEdit
	passed += _expect(not modal.backdrop.visible and not field.is_visible_in_tree(), "bound false keeps modal hidden")
	launch.grab_focus()
	launch.pressed.emit()
	await process_frame
	await process_frame
	passed += _expect(modal.backdrop.visible and root.gui_get_focus_owner() == modal.close_button
		and modal.backdrop.size.is_equal_approx(root.get_visible_rect().size)
		and Rect2(Vector2.ZERO, modal.backdrop.size).get_center().distance_to(modal.panel.get_rect().get_center()) < 2,
		"open action shows full viewport backdrop and centers the panel")
	_key(KEY_TAB)
	passed += _expect(root.gui_get_focus_owner() == field, "Tab focuses the dialog field")
	_key(KEY_TAB)
	await process_frame
	passed += _expect(root.gui_get_focus_owner() == modal.close_button, "Tab wraps within the overlay")
	_key(KEY_ESCAPE)
	passed += _expect(not modal.backdrop.visible and view.runtime.read(view.runtime.frame.root.props.children[1].props.open) == false
		and root.gui_get_focus_owner() == launch, "Escape writes the binding and restores focus")
	launch.pressed.emit()
	modal.close_button.pressed.emit()
	var closed_by_button: bool = not modal.backdrop.visible
	launch.pressed.emit()
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	modal.backdrop.gui_input.emit(click)
	passed += _expect(closed_by_button and not modal.backdrop.visible, "close button and backdrop dismiss reopened modal")
	view.set_response('root = Modal("Default", null, [TextContent("Hidden")])')
	passed += _expect(not view.control_for("root").backdrop.visible, "omitted open value defaults to closed")
	view.set_response('root = Modal("Open", true, [TextContent("Visible")])')
	view.control_for("root").close_button.pressed.emit()
	view.runtime.set_state("unrelated", true)
	var stayed_closed: bool = not view.control_for("root").backdrop.visible
	view.set_response('root = Modal("Fresh response", true, [TextContent("Visible")])')
	passed += _expect(stayed_closed and view.control_for("root").backdrop.visible, "literal dismissal lasts until a fresh response")
	view.free()
	return passed


func _key(code: int) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	root.push_input(event)


func _expect(condition: bool, description: String) -> int:
	if not condition:
		printerr("FAIL ", description)
	return int(condition)
