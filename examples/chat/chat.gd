extends Control
## Renders each chat answer as a native OpenUIView over shared Godot game data.

const Client = preload("../../addons/openui/llm/openui_client.gd")
const Prompt = preload("../../addons/openui/llm/openui_prompt.gd")
const View = preload("../../addons/openui/render/openui_view.gd")
const Palette = preload("../../addons/openui/theme/openui_theme.gd")
const RelayData = preload("relay_data.gd")
const REPLAYS := "res://examples/chat/replays.json"
const FIRST_REQUEST := "Show the relay inventory"
const BRIEFING_REQUEST := "Open the mission briefing"
const NOTES_REQUEST := "Review field notes"
@export var start_with_replay := true
@export_range(1, 16) var replay_chunks_per_tick := 4

@onready var _client: Client = %Client
@onready var _timer: Timer = %ReplayTimer
@onready var _background: ColorRect = %Background
@onready var _theme_button: Button = %ThemeToggle
@onready var _status: Label = %Status
@onready var _kit_count: Label = %KitCount
@onready var _reserve_count: Label = %ReserveCount
@onready var _notes_count: Label = %NotesCount
@onready var _scroll: ScrollContainer = %TranscriptScroll
@onready var _transcript: VBoxContainer = %Transcript
@onready var _composer: LineEdit = %Composer
@onready var _send: Button = %Send
@onready var _stop: Button = %Stop
@onready var _shortcut_inventory: Button = %ShowInventory
@onready var _shortcut_briefing: Button = %ShowBriefing
@onready var _shortcut_notes: Button = %ShowNotes

var _data := RelayData.new()
var _messages: Array[Dictionary] = []
var _views: Array[View] = []
var _active: View
var _diagnostics: Array[Dictionary] = []
var _replays: Dictionary = {}
var _chunks := PackedStringArray()
var _offset := 0
var _live := false
var _light := false
var _following := true
var _scroll_pending := false


func _ready() -> void:
	var flags := OS.get_cmdline_user_args()
	_client.configure_from_environment()
	_live = "--live" in flags and not _client.model.strip_edges().is_empty()
	_set_theme("--light-theme" in flags)
	if not _live:
		var recordings: Variant = JSON.parse_string(FileAccess.get_file_as_string(REPLAYS))
		if recordings is Dictionary:
			_replays = recordings
	_data.changed.connect(_update_counts)
	_update_counts()

	_theme_button.pressed.connect(func() -> void: _set_theme(not _light))
	var gallery: Button = %Gallery
	gallery.pressed.connect(func() -> void: get_tree().change_scene_to_file("res://examples/gallery/gallery.tscn"))
	_shortcut_inventory.pressed.connect(_ask.bind(FIRST_REQUEST))
	_shortcut_briefing.pressed.connect(_ask.bind(BRIEFING_REQUEST))
	_shortcut_notes.pressed.connect(_ask.bind(NOTES_REQUEST))
	_composer.text_changed.connect(_update_send)
	_composer.text_submitted.connect(_submit)
	_send.pressed.connect(func() -> void: _submit(_composer.text))
	_stop.pressed.connect(_cancel)
	_timer.timeout.connect(_tick)
	_client.completed.connect(_finish)
	_client.failed.connect(func(message: String, _code: int) -> void: _fail(message))
	_client.cancelled.connect(_stopped)
	var scrollbar := _scroll.get_v_scroll_bar()
	scrollbar.gui_input.connect(_scroll_input)
	scrollbar.changed.connect(_schedule_scroll)
	scrollbar.value_changed.connect(_on_scroll_value_changed)
	_scroll.gui_input.connect(_scroll_input)

	if _live:
		var system := Prompt.generate(null, {
			"tools": _data.tools.descriptions(),
			"additionalRules": [
				"The host is the Signal Ridge relay outpost. Use relay_inventory for supply counts.",
				"Use reserve_field_kit for the Reserve kit action and refresh the inventory Query afterward.",
				"Use relay_notes to read field notes. To collect a new field note, create a Form named field_note with one Input named note and an @ToAssistant submit button.",
			],
		})
		_messages.append({"role": "system", "content": system})
	_status.text = _mode_label()
	_update_send(_composer.text)
	if not _live and start_with_replay:
		var initial := BRIEFING_REQUEST if "--show-briefing" in flags else FIRST_REQUEST
		_ask(initial)


func _set_theme(light: bool) -> void:
	_light = light
	theme = Palette.create(light)
	var colors: Dictionary = Palette.LIGHT if light else Palette.DARK
	var bold := theme.get_font("bold_font", "RichTextLabel")
	theme.set_type_variation("ChatTitle", "Label")
	theme.set_font("font", "ChatTitle", bold)
	theme.set_type_variation("ChatMuted", "Label")
	theme.set_color("font_color", "ChatMuted", Color(colors.muted))
	theme.set_type_variation("ChatAccent", "Label")
	theme.set_color("font_color", "ChatAccent", Color(colors.accent))
	theme.set_font("font", "ChatAccent", bold)
	_background.color = Palette.background(light)
	_theme_button.text = "Dark theme" if light else "Light theme"
	for response: View in _views:
		response.light_theme = light


func _update_counts() -> void:
	_kit_count.text = str(_data.available_kits())
	_reserve_count.text = str(_data.reserved)
	_notes_count.text = str(_data.notes.size())


func _submit(text: String) -> void:
	var message := text.strip_edges()
	if message.is_empty() or _active != null:
		return
	_composer.clear()
	_ask(message)


func _ask(message: String, event: Dictionary = {}) -> void:
	if _active != null or message.strip_edges().is_empty():
		return
	_following = true
	_add_user_message(message)
	_active = _add_answer()
	_status.text = "Streaming response…"
	_update_send(_composer.text)
	_schedule_scroll()
	if _live:
		var content := _message_for_model(message, event)
		_messages.append({"role": "user", "content": content})
		var code := _client.start(_messages, _active, {"max_tokens": 850})
		if code != OK:
			_fail("Could not start the request (%s)." % error_string(code))
	else:
		var replay := _select_replay(message, event)
		_chunks = PackedStringArray(_replays.get(replay, []))
		_offset = 0
		if _chunks.is_empty():
			_fail("This replay could not be loaded.")
			return
		_timer.start()


func _add_user_message(message: String) -> void:
	var bubble := PanelContainer.new()
	bubble.theme_type_variation = &"OpenUIInfo"
	bubble.size_flags_horizontal = Control.SIZE_SHRINK_END
	var label := Label.new()
	label.text = message
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size.x = clampf(label.get_theme_default_font().get_string_size(message).x, 95, 460)
	bubble.add_child(label)
	_transcript.add_child(bubble)


func _add_answer() -> View:
	var caption := Label.new()
	caption.text = "Field assistant"
	caption.theme_type_variation = &"ChatAccent"
	caption.add_theme_font_size_override("font_size", 14)
	_transcript.add_child(caption)
	var response := View.new()
	response.light_theme = _light
	response.tools = _data.tools
	response.load_remote_images = _live
	response.action.connect(_on_view_action)
	response.minimum_size_changed.connect(_schedule_scroll)
	_transcript.add_child(response)
	_views.append(response)
	return response


func _on_view_action(event: Dictionary) -> void:
	if _active != null or event.type != "continue_conversation":
		return
	if event.get("formName") == "field_note":
		var values: Dictionary = event.formState.get("field_note", {})
		var note: Dictionary = values.get("note", {})
		_data.record_note(str(note.get("value", "")))
	_ask(str(event.humanFriendlyMessage), event)


func _message_for_model(message: String, event: Dictionary) -> String:
	var content := message
	if not event.is_empty():
		var context := ["User clicked: " + message, event.get("formState", {})]
		var params: Dictionary = event.get("params", {})
		if params.has("context"):
			context.append(params.context)
		content += "\ncontext and form values = " + JSON.stringify(context)
	if not _diagnostics.is_empty():
		content += "\nPrevious OpenUI diagnostics = " + JSON.stringify(_diagnostics)
	return content


func _select_replay(message: String, event: Dictionary) -> String:
	if event.get("formName") == "field_note":
		return "notes"
	var params: Dictionary = event.get("params", {})
	var context: Variant = params.get("context")
	if context is Dictionary and context.get("route") == "briefing":
		return "briefing"
	var text := message.to_lower()
	if "notes" in text or "reports" in text:
		return "notes"
	if "brief" in text or "quest" in text or "mission" in text:
		return "briefing"
	return "inventory"


func _tick() -> void:
	for _index: int in replay_chunks_per_tick:
		if _offset >= _chunks.size():
			_timer.stop()
			_active.end()
			_finish("".join(_chunks))
			return
		_active.push(_chunks[_offset])
		_offset += 1


func _finish(text: String) -> void:
	_diagnostics = _active.runtime.frame.errors
	if _live:
		_messages.append({"role": "assistant", "content": text})
	var status := _mode_label()
	if _active.runtime.frame.root == null:
		_show_error("The response did not contain a rendered UI.")
		status = "Response incomplete"
	elif not _diagnostics.is_empty():
		status = "%d OpenUI diagnostics" % _diagnostics.size()
	_set_idle(status)


func _fail(message: String) -> void:
	_show_error(message)
	_set_idle("Request failed")


func _show_error(message: String) -> void:
	var label := Label.new()
	label.text = message
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.theme_type_variation = &"ChatMuted"
	_transcript.add_child(label)


func _cancel() -> void:
	if _live:
		_client.cancel()
	else:
		_timer.stop()
		_stopped()


func _stopped() -> void:
	_set_idle("Stream stopped")


func _set_idle(status: String) -> void:
	_active = null
	_status.text = status
	_update_send(_composer.text)
	_schedule_scroll()


func _update_send(text: String) -> void:
	var busy := _active != null
	_composer.editable = not busy
	_send.disabled = busy or text.strip_edges().is_empty()
	_stop.visible = busy
	for button: Button in [_shortcut_inventory, _shortcut_briefing, _shortcut_notes]:
		button.disabled = busy


func _mode_label() -> String:
	return "Live model" if _live else "Offline replay"


func _scroll_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if not event.pressed:
			return
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_following = false
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN or event.button_index == MOUSE_BUTTON_LEFT:
			_resume_at_end.call_deferred()


func _resume_at_end() -> void:
	var bar := _scroll.get_v_scroll_bar()
	_following = bar.value + bar.page >= bar.max_value - 8.0


func _on_scroll_value_changed(_value: float) -> void:
	if not _following:
		_resume_at_end()


func _schedule_scroll() -> void:
	if _scroll_pending or not _following:
		return
	_scroll_pending = true
	_scroll_to_end.call_deferred()


func _scroll_to_end() -> void:
	_scroll_pending = false
	if _following:
		_scroll.set_deferred("scroll_vertical", int(_scroll.get_v_scroll_bar().max_value))
