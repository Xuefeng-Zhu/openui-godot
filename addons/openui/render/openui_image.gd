extends TextureRect
## Loads a raster over HTTP(S) while keeping the image's layout space reserved.

const Palette = preload("../theme/openui_theme.gd")
const MAX_BYTES := 8 * 1024 * 1024
const MAX_PIXELS := 16 * 1024 * 1024

var _request: HTTPRequest
var _status := Label.new()
var _source := ""
var _alt := ""
var _enabled := true


func _init() -> void:
	expand_mode = EXPAND_IGNORE_SIZE
	stretch_mode = STRETCH_KEEP_ASPECT_CENTERED
	size_flags_horizontal = SIZE_EXPAND_FILL
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_status)
	_status.set_anchors_and_offsets_preset(PRESET_FULL_RECT)


func configure(source: String, alt: String, enabled: bool, dimensions := Vector2.ZERO) -> void:
	custom_minimum_size = dimensions if dimensions != Vector2.ZERO else Vector2(
		Palette.metric(self, "min_width", "OpenUIImage"), Palette.metric(self, "min_height", "OpenUIImage"))
	tooltip_text = alt
	if source == _source and alt == _alt and enabled == _enabled and not _status.text.is_empty():
		return
	if source == _source and enabled == _enabled and texture != null:
		_alt = alt
		return
	_source = source
	_alt = alt
	_enabled = enabled
	texture = null
	_status.show()
	_status.text = alt if not alt.is_empty() else "Image"
	if _request != null:
		_request.cancel_request()
	if enabled and is_inside_tree() and (source.begins_with("https://") or source.begins_with("http://")):
		if _request == null:
			_request = HTTPRequest.new()
			_request.body_size_limit = MAX_BYTES
			_request.timeout = 12.0
			_request.max_redirects = 3
			add_child(_request)
			_request.request_completed.connect(_loaded)
		_status.text = alt + " …" if not alt.is_empty() else "Loading image…"
		if _request.request(source) != OK:
			_failed()


func _loaded(result: int, status: int, _headers: PackedStringArray, bytes: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or status < 200 or status >= 300 or bytes.size() < 12:
		_failed()
		return
	var picture := Image.new()
	var error := ERR_FILE_UNRECOGNIZED
	if bytes[0] == 0x89 and bytes.slice(1, 4).get_string_from_ascii() == "PNG":
		error = picture.load_png_from_buffer(bytes)
	elif bytes[0] == 0xff and bytes[1] == 0xd8:
		error = picture.load_jpg_from_buffer(bytes)
	elif bytes.slice(8, 12).get_string_from_ascii() == "WEBP":
		error = picture.load_webp_from_buffer(bytes)
	if error != OK or picture.is_empty() or picture.get_width() * picture.get_height() > MAX_PIXELS:
		_failed()
		return
	texture = ImageTexture.create_from_image(picture)
	_status.hide()


func _failed() -> void:
	_status.text = _alt if not _alt.is_empty() else "Image unavailable"
