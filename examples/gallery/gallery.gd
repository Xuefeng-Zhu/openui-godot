extends Control
## Streams a local observatory dashboard and displays the resulting host event.

const View = preload("../../addons/openui/render/openui_view.gd")
const Palette = preload("../../addons/openui/theme/openui_theme.gd")
const RESPONSE := "res://examples/gallery/gallery_response.oui"
const CHUNK_SIZE := 38

@onready var _view: View = %OpenUIView
@onready var _clock: Timer = %StreamTimer
@onready var _status: Label = %Status
@onready var _background: ColorRect = %Background
@onready var _replay: Button = %Replay
@onready var _theme_toggle: Button = %ThemeToggle
@onready var _scroll: ScrollContainer = %Dashboard

var _source := ""
var _offset := 0


func _ready() -> void:
	_source = FileAccess.get_file_as_string(RESPONSE)
	_view.action.connect(_on_action)
	_clock.timeout.connect(_push_chunk)
	var chat: Button = %Chat
	chat.pressed.connect(func() -> void: get_tree().change_scene_to_file("res://examples/chat/chat.tscn"))
	_replay.pressed.connect(_start)
	_theme_toggle.pressed.connect(_toggle)
	_update_theme("--light-theme" in OS.get_cmdline_user_args())
	_start()


func _start() -> void:
	_view.reset()
	_scroll.scroll_vertical = 0
	_offset = 0
	_status.text = "Receiving dashboard…"
	_clock.start()
	_push_chunk()


func _push_chunk() -> void:
	_view.push(_source.substr(_offset, CHUNK_SIZE))
	_offset += CHUNK_SIZE
	if _offset >= _source.length():
		_clock.stop()
		_view.end()
		_status.text = "Dashboard ready"


func _toggle() -> void:
	_update_theme(not _view.light_theme)


func _update_theme(light: bool) -> void:
	theme = Palette.create(light)
	_background.color = Palette.background(light)
	_view.light_theme = light
	_theme_toggle.text = "Dark theme" if light else "Light theme"


func _on_action(event: Dictionary) -> void:
	if event.type == "continue_conversation":
		_status.text = str(event.humanFriendlyMessage)
