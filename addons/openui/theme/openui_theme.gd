class_name OpenUITheme
extends RefCounted
## Builds matching light and dark themes for OpenUIView and its host.

const DARK := {
	"page": "#111723", "card": "#1b2434", "inset": "#151e2d", "border": "#35445e",
	"ink": "#edf2fc", "muted": "#aab8d0", "accent": "#a5baff", "primary": "#3159bf",
	"hover": "#263750", "pressed": "#1d2c43", "danger": "#ff9dad", "success": "#62d9b0",
	"warning": "#ffcd88", "danger_bg": "#3d2633", "success_bg": "#183a35",
	"warning_bg": "#392e25", "info_bg": "#213658",
}
const LIGHT := {
	"page": "#edf1f8", "card": "#ffffff", "inset": "#f2f5fa", "border": "#c6d1e3",
	"ink": "#172640", "muted": "#526681", "accent": "#294fad", "primary": "#3159bf",
	"hover": "#e6edfa", "pressed": "#dbe6f8", "danger": "#a52d4e", "success": "#106a50",
	"warning": "#8a4b18", "danger_bg": "#fcedf0", "success_bg": "#e0f3ee",
	"warning_bg": "#fdf1dd", "info_bg": "#e7edfc",
}
const DARK_SERIES := ["#8aa9ff", "#56d9ae", "#fbb970", "#c5a7fc", "#f38ca7", "#85c6e7"]
const LIGHT_SERIES := ["#3159bf", "#117758", "#aa5114", "#7046b2", "#ad3e67", "#2e769b"]


## The page color matches the palette used by create().
static func background(light: bool = false) -> Color:
	return Color(LIGHT.page if light else DARK.page)


static func create(light: bool = false) -> Theme:
	var palette := LIGHT if light else DARK
	var result := Theme.new()
	result.default_font_size = 16
	var ink := Color(palette.ink)
	var muted := Color(palette.muted)
	var accent := Color(palette.accent)
	var border := Color(palette.border)
	var card := Color(palette.card)
	var inset := Color(palette.inset)
	var hover := Color(palette.hover)
	var pressed := Color(palette.pressed)
	var primary := Color(palette.primary)

	for kind: StringName in [&"VBoxContainer", &"HBoxContainer"]:
		result.set_constant("separation", kind, 12)
	for kind: StringName in [&"GridContainer", &"HFlowContainer", &"VFlowContainer"]:
		result.set_constant("h_separation", kind, 10)
		result.set_constant("v_separation", kind, 10)
	result.set_color("font_color", "Label", ink)
	result.set_color("default_color", "RichTextLabel", ink)
	result.set_color("font_selected_color", "RichTextLabel", ink)
	result.set_color("selection_color", "RichTextLabel", pressed)
	result.set_constant("line_separation", "RichTextLabel", 4)
	var base_font := ThemeDB.fallback_font
	var bold := FontVariation.new()
	bold.base_font = base_font
	bold.variation_embolden = 0.65
	var italic := FontVariation.new()
	italic.base_font = base_font
	italic.variation_transform = Transform2D(Vector2(1, 0), Vector2(-0.18, 1), Vector2.ZERO)
	var mono := SystemFont.new()
	mono.font_names = PackedStringArray(["DejaVu Sans Mono", "Consolas", "Menlo", "monospace"])
	result.set_font("bold_font", "RichTextLabel", bold)
	result.set_font("italics_font", "RichTextLabel", italic)
	result.set_font("mono_font", "RichTextLabel", mono)

	result.set_stylebox("panel", "PanelContainer", _box(card, border, 15, 17, 14))
	_panel(result, &"OpenUIClear", Color.TRANSPARENT, Color.TRANSPARENT, 0, 0)
	result.set_type_variation("OpenUICalendarGrid", "GridContainer")
	result.set_constant("h_separation", "OpenUICalendarGrid", 3)
	result.set_constant("v_separation", "OpenUICalendarGrid", 3)
	result.set_type_variation("OpenUITableGrid", "GridContainer")
	result.set_constant("h_separation", "OpenUITableGrid", 1)
	result.set_constant("v_separation", "OpenUITableGrid", 1)
	result.set_type_variation("OpenUITableHeader", "PanelContainer")
	result.set_stylebox("panel", "OpenUITableHeader", _box(hover, border, 4, 8, 5))
	result.set_type_variation("OpenUITableCell", "PanelContainer")
	result.set_stylebox("panel", "OpenUITableCell", _box(inset, Color.TRANSPARENT, 3, 8, 5))
	result.set_stylebox("panel", "OpenUISkeleton", _box(hover, Color.TRANSPARENT, 7, 0, 0))
	_panel(result, &"OpenUIInset", inset, border, 12, 12)
	_panel(result, &"OpenUIInfo", Color(palette.info_bg), accent, 12, 12)
	_panel(result, &"OpenUISuccess", Color(palette.success_bg), Color(palette.success), 12, 12)
	_panel(result, &"OpenUIWarning", Color(palette.warning_bg), Color(palette.warning), 12, 12)
	_panel(result, &"OpenUIError", Color(palette.danger_bg), Color(palette.danger), 12, 12)

	result.set_type_variation("OpenUIPrimary", "Button")
	for kind: StringName in [&"Button", &"OptionButton", &"OpenUIPrimary"]:
		var filled := kind == &"OpenUIPrimary"
		var button_ink := Color("#ffffff") if filled else ink
		result.set_stylebox("normal", kind, _box(primary if filled else card, primary if filled else border, 9, 13, 8))
		result.set_stylebox("hover", kind, _box(primary.lightened(0.10) if filled else hover, accent, 9, 13, 8))
		result.set_stylebox("pressed", kind, _box(primary.darkened(0.12) if filled else pressed, accent, 9, 13, 8))
		result.set_stylebox("disabled", kind, _box(inset, border, 9, 13, 8))
		result.set_stylebox("focus", kind, _box(Color.TRANSPARENT, accent, 9, 13, 8, 2))
		for state: StringName in [&"font_color", &"font_hover_color", &"font_pressed_color", &"font_focus_color"]:
			result.set_color(state, kind, button_ink)
		result.set_color("font_disabled_color", kind, muted)
	for kind: StringName in [&"LineEdit", &"TextEdit"]:
		result.set_stylebox("normal", kind, _box(inset, border, 9, 11, 8))
		result.set_stylebox("focus", kind, _box(Color.TRANSPARENT, accent, 9, 11, 8, 2))
		result.set_color("font_color", kind, ink)
		result.set_color("font_placeholder_color", kind, muted)
		result.set_color("caret_color", kind, ink)
		result.set_color("selection_color", kind, primary)
		result.set_color("font_selected_color", kind, Color.WHITE)

	result.set_stylebox("panel", "PopupMenu", _box(card, border, 10, 7, 6))
	result.set_stylebox("hover", "PopupMenu", _box(hover, Color.TRANSPARENT, 6, 6, 5))
	result.set_color("font_color", "PopupMenu", ink)
	result.set_stylebox("panel", "TabContainer", _box(card, border, 12, 12, 12))
	result.set_stylebox("tab_selected", "TabContainer", _box(pressed, accent, 8, 11, 7))
	result.set_stylebox("tab_unselected", "TabContainer", _box(inset, border, 8, 11, 7))
	result.set_color("font_selected_color", "TabContainer", ink)
	result.set_color("font_unselected_color", "TabContainer", muted)
	result.set_stylebox("panel", "Tree", _box(inset, border, 9, 8, 6))
	for state: StringName in [&"title_button_normal", &"title_button_hover", &"title_button_pressed"]:
		result.set_stylebox(state, "Tree", _box(hover, Color.TRANSPARENT, 5, 8, 5))
	result.set_stylebox("selected", "Tree", _box(pressed, Color.TRANSPARENT, 5, 8, 5))
	result.set_stylebox("selected_focus", "Tree", _box(pressed, accent, 5, 8, 5))
	result.set_color("font_color", "Tree", ink)
	result.set_color("title_button_color", "Tree", ink)
	result.set_color("guide_color", "Tree", border)
	result.set_constant("h_separation", "Tree", 0)
	result.set_constant("inner_item_margin_left", "Tree", 8)
	result.set_constant("inner_item_margin_right", "Tree", 8)
	result.set_constant("v_separation", "Tree", 2)
	result.set_stylebox("separator", "HSeparator", _box(border, Color.TRANSPARENT, 0, 0, 0.5))
	result.set_stylebox("background", "ProgressBar", _box(inset, border, 9, 4, 4))
	result.set_stylebox("fill", "ProgressBar", _box(accent, Color.TRANSPARENT, 9, 4, 4))
	result.set_stylebox("slider", "HSlider", _box(inset, border, 6, 0, 4))
	result.set_stylebox("grabber_area", "HSlider", _box(accent, Color.TRANSPARENT, 6, 0, 4))
	result.set_color("positive", "OpenUIText", Color(palette.success))
	result.set_color("negative", "OpenUIText", Color(palette.danger))
	result.set_color("muted", "OpenUIText", muted)
	var series := LIGHT_SERIES if light else DARK_SERIES
	for index: int in series.size():
		result.set_color(StringName("series_%d" % index), "OpenUIChart", Color(series[index]))
	return result


static func _panel(result: Theme, kind: StringName, fill: Color, border: Color, corners: int, padding: int) -> void:
	result.set_type_variation(kind, "PanelContainer")
	result.set_stylebox("panel", kind, _box(fill, border, corners, padding, padding))


static func _box(fill: Color, border: Color, corners: int, horizontal: float, vertical: float,
		line_width: int = 1) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(line_width if border.a > 0 else 0)
	style.set_corner_radius_all(corners)
	style.content_margin_left = horizontal
	style.content_margin_right = horizontal
	style.content_margin_top = vertical
	style.content_margin_bottom = vertical
	return style
