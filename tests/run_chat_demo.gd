extends SceneTree
## Replays the chat demo and uses its actual Button and LineEdit signals.

const Chat = preload("../examples/chat/chat.tscn")
const ChatScript = preload("../examples/chat/chat.gd")
const View = preload("../addons/openui/render/openui_view.gd")
const Table = preload("../addons/openui/render/openui_table.gd")

var _chat: ChatScript
var _passed := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_chat = Chat.instantiate()
	root.add_child(_chat)
	await _complete_replay()

	var inventory: View = _chat._views[0]
	var table := inventory.control_for("supplies") as Table
	var slot := inventory.control_for("reservedKits")
	_check(slot is PanelContainer and slot.get_child(0).text == "Kits reserved  ·  0",
		"replay mounts the registered InventorySlot")
	_check(_ready_view(inventory) and table.cell_body(0).get_child(0).text == "Field kit" and table.cell_body(1).get_child(0).text == "6",
		"inventory Query rendered current game state")

	(inventory.control_for("reserve") as Button).pressed.emit()
	await inventory.runtime.wait_idle()
	_check(table.cell_body(1).get_child(0).text == "5" and _chat._kit_count.text == "5"
		and _chat._reserve_count.text == "1" and inventory.runtime.frame.errors.is_empty(),
		"Mutation changed Godot state and refreshed the inventory Query")
	_check(inventory.control_for("reservedKits").get_child(0).text == "Kits reserved  ·  1",
		"custom component updates when the Query changes its props")

	var lookup_calls: Array[Dictionary] = []
	inventory.tools.register("relay_inventory", func(args: Dictionary) -> Dictionary:
		lookup_calls.append(args)
		return _chat._data._inventory(args))
	var filter := inventory.control_for("filterNote") as LineEdit
	filter.text = "Mast supplies"
	filter.text_changed.emit(filter.text)
	var title := inventory.control_for("heading")
	var prior_frame := inventory.runtime.frame
	var prior_render := inventory._frame_number
	var summarize := inventory.control_for("summarize") as Button
	summarize.pressed.emit()
	_chat._tick()
	_check(_chat._active == inventory and _chat._views.size() == 1 and inventory.runtime.frame == prior_frame
		and inventory._frame_number == prior_render and inventory.control_for("heading") == title,
		"patch deltas leave the original inventory mounted")
	_chat._stop.pressed.emit()
	_check(inventory.runtime.frame == prior_frame and _chat._retry_button.visible,
		"stopping an edit discards the buffered patch")
	_chat._retry_button.pressed.emit()
	await _complete_replay()
	_check(_ready_view(inventory) and inventory._frame_number == prior_render + 1
		and inventory.runtime.frame.statements.heading.source.contains("Inventory summary"),
		"edit retry changes the panel in one render on the same view")
	_check(inventory.control_for("filterNote") == filter and filter.text == "Mast supplies"
		and inventory.control_for("supplies") == table and table.cell_body(1).get_child(0).text == "5"
		and lookup_calls.is_empty(), "edit retains user input and unchanged query data without refetch")
	var before_noop := inventory.runtime.frame
	var source_before_noop := before_noop.source
	var renders_before_noop := inventory._frame_number
	var edit_started := inventory.begin_edit()
	inventory.push("# Leave the inventory unchanged\n")
	var after_noop := inventory.end()
	_check(edit_started and after_noop == before_noop and after_noop.source == source_before_noop
		and inventory._frame_number == renders_before_noop and inventory.control_for("heading") == title
		and inventory.control_for("supplies") == table and lookup_calls.is_empty(),
		"comment-only edit keeps exact source, Controls and query call count")

	(inventory.control_for("briefing") as Button).pressed.emit()
	await _complete_replay()
	var briefing: View = _chat._views[1]
	_check(_ready_view(briefing) and briefing.control_for("report") != null,
		"ToAssistant button appended a generated mission form")

	var submit := briefing.control_for("submitNote") as Button
	submit.pressed.emit()
	var field_errors := briefing.runtime.field_errors("field_note")
	_check(field_errors.has("note") and _chat._views.size() == 2, "validation blocks empty form submission")

	var input := briefing.control_for("noteInput") as LineEdit
	input.text = "Ice across the north antenna"
	input.text_changed.emit(input.text)
	submit.pressed.emit()
	await _complete_replay()
	var notes: View = _chat._views[2]
	var notes_table := notes.control_for("notesTable") as Table
	_check(_ready_view(notes) and _chat._notes_count.text == "1"
		and notes_table.cell_body(1).get_child(0).text == input.text,
		"ToAssistant form values reached the host and rendered in a fresh Query")

	(notes.control_for("briefing") as Button).pressed.emit()
	await _complete_replay()
	_check(_chat._views.size() == 4 and _ready_view(_chat._views[3]),
		"Follow-up appended another native answer")

	var bar := _chat._scroll.get_v_scroll_bar()
	await process_frame
	await process_frame
	_check(bar.max_value > bar.page and is_equal_approx(bar.value + bar.page, bar.max_value),
		"Transcript follows the latest answer")
	bar.value = 0
	_chat._add_user_message("Additional transcript content")
	await process_frame
	await process_frame
	_check(bar.value == 0, "Transcript growth preserves an earlier scroll position")
	bar.value = bar.max_value
	_chat._add_user_message("Resume following")
	await process_frame
	await process_frame
	_check(is_equal_approx(bar.value + bar.page, bar.max_value),
		"Transcript resumes following when the reader returns to the bottom")

	_chat._shortcut_inventory.pressed.emit()
	var partial := _chat._active
	partial.animate = false
	partial.push('root = TextContent("Partial inventory")')
	_chat._stop.pressed.emit()
	_check(_chat._active == null and _chat._retry_button.visible and _chat._timer.is_stopped()
		and partial.control_for("root") is RichTextLabel and not partial.runtime.frame.final,
		"Stop preserves partial stream content and makes Retry available")
	_chat._retry_button.pressed.emit()
	_check(_chat._active == partial and not _chat._retry_button.visible and _chat._views.size() == 5,
		"Retry reuses the existing answer")
	await _complete_replay()
	_check(_ready_view(partial) and partial.control_for("supplies") is Table
		and not _chat._retry_button.visible, "Retry completes the original request")

	print("OpenUI offline chat demo: %d/19 passed" % _passed)
	quit(0 if _passed == 19 else 1)


func _complete_replay() -> void:
	_chat._timer.stop()
	while _chat._active != null:
		_chat._tick()
	var last: View = _chat._views.back()
	await last.runtime.wait_idle()


func _ready_view(view: View) -> bool:
	return view.runtime.frame.final and view.runtime.frame.root != null and view.runtime.frame.errors.is_empty()


func _check(condition: bool, label: String) -> void:
	if condition:
		_passed += 1
	else:
		push_error("Failed: " + label)
