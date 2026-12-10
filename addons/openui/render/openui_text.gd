extends RefCounted
## Presents rich text and prose, including links routed through OpenUI actions.

const Item = preload("openui_render_item.gd")
const Model = preload("../lang/openui_model.gd")
const Markdown = preload("openui_markdown.gd")
const Values = preload("../lang/openui_values.gd")

const TYPES := ["Text", "BoldText", "TextContent", "MarkDownRenderer", "CodeBlock", "Label",
	"CardHeader", "InlineHeader", "StepsItem", "Tag", "Icon", "IconText", "Metric",
	"MetricIndicatorInline", "MetricIndicatorWithStrikethrough", "Callout", "TextCallout"]
const GLYPHS := {"circle-check": "✓", "check": "✓", "check-circle": "✓", "arrow-up": "↑",
	"arrow-down": "↓", "star": "★", "heart": "♥", "info": "ⓘ", "plus": "+", "minus": "−",
	"circle-alert": "!", "triangle-alert": "!", "x": "×", "trending-up": "↗",
	"trending-down": "↘", "external-link": "↗", "search": "⌕", "settings": "⚙"}


static func create(item: Item, open_link: Callable) -> void:
	var rich := label()
	rich.meta_clicked.connect(open_link)
	if item.element.type in ["Callout", "TextCallout", "Tag", "CodeBlock", "MarkDownRenderer"]:
		var panel := PanelContainer.new()
		panel.add_child(rich)
		item.extra.rich = rich
		item.mount(panel)
	else:
		item.extra.rich = rich
		item.mount(rich)


static func label() -> RichTextLabel:
	var rich := RichTextLabel.new()
	rich.bbcode_enabled = true
	rich.fit_content = true
	rich.scroll_active = false
	rich.selection_enabled = true
	rich.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rich.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return rich


static func update(item: Item) -> void:
	var props := item.element.props
	var kind := item.element.type
	var text := Markdown.escape(Values.string(props.get("text", props.get("value"))))
	var sub := Markdown.escape(Values.string(props.get("subtext")))
	var rich: RichTextLabel = item.extra.rich
	if item.control is PanelContainer:
		item.control.theme_type_variation = &"OpenUIClear" if props.get("variant") == "clear" else &"OpenUIInset"
	match kind:
		"TextContent":
			text = Markdown.convert(str(props.get("text", "")))
			var font := str(props.get("size", "default"))
			if font.contains("heavy"):
				text = "[b]%s[/b]" % text
			if font.begins_with("large"):
				text = "[font_size=23]%s[/font_size]" % text
			elif font.begins_with("small"):
				text = "[font_size=14]%s[/font_size]" % text
		"MarkDownRenderer":
			text = Markdown.convert(str(props.get("textMarkdown", "")))
			item.control.theme_type_variation = {"card": &"PanelContainer", "sunk": &"OpenUIInset"}.get(props.get("variant", "clear"), &"OpenUIClear")
		"CodeBlock":
			text = "[font_size=13]%s[/font_size]\n[code]%s[/code]" % [
				Markdown.escape(str(props.get("language", ""))), Markdown.escape(str(props.get("codeString", "")))]
		"Text", "BoldText":
			if kind == "BoldText" or props.get("variant") == "heading":
				text = "[b]%s[/b]" % text
			var font_size: int = {"xs": 13, "sm": 14, "md": 16, "lg": 20, "heading": 23}.get(props.get("size", props.get("variant", "")), 16)
			text = "[font_size=%d]%s[/font_size]" % [font_size, text]
			if not sub.is_empty():
				text += "\n[font_size=13]%s[/font_size]" % sub
		"CardHeader", "InlineHeader", "StepsItem", "IconText", "Callout", "TextCallout":
			var title := Values.string(props.get("title", props.get("heading")))
			var detail := Values.string(props.get("subtitle", props.get("description", props.get("details"))))
			if kind == "IconText":
				title = glyph(props.get("icon")) + "  " + title
			var size := 22 if kind in ["CardHeader", "InlineHeader"] else 17
			text = "[font_size=%d][b]%s[/b][/font_size]" % [size, Markdown.escape(title)] if not title.is_empty() else ""
			if not detail.is_empty():
				text += ("\n" if not text.is_empty() else "") + Markdown.convert(detail)
			if kind in ["Callout", "TextCallout"]:
				item.control.theme_type_variation = {
					"success": &"OpenUISuccess", "warning": &"OpenUIWarning",
					"error": &"OpenUIError", "danger": &"OpenUIError", "info": &"OpenUIInfo",
				}.get(props.get("variant", "neutral"), &"OpenUIInset")
		"Metric", "MetricIndicatorInline", "MetricIndicatorWithStrikethrough":
			var value := Markdown.escape(Values.string(props.get("value")))
			var trend: Dictionary = props.get("trend", {})
			var prior := Markdown.escape(Values.string(props.get("previousValue")))
			text = "[font_size=28][b]%s[/b][/font_size]" % value
			if not prior.is_empty():
				text += "  [s]%s[/s]" % prior
			if not trend.is_empty():
				var up: bool = trend.get("direction") == "up"
				var color := &"positive" if up else &"negative"
				var ink := rich.get_theme_color(color, "OpenUIText") if rich.has_theme_color(color, "OpenUIText") else Color("#5e91ff")
				text += "  [color=#%s]%s %s%%[/color]" % [ink.to_html(false), "↑" if up else "↓", Values.string(trend.get("value"))]
			var caption := Markdown.escape(Values.string(props.get("label", props.get("subtext"))))
			if not caption.is_empty():
				text = "[font_size=14]%s[/font_size]\n%s" % [caption, text]
		"Icon":
			text = Markdown.escape(glyph(item.element))
			rich.tooltip_text = str(props.get("name", ""))
		"Tag":
			if props.has("icon"):
				text = Markdown.escape(glyph(props.icon)) + "  " + text
			item.control.theme_type_variation = {
				"green": &"OpenUISuccess", "red": &"OpenUIError", "success": &"OpenUISuccess",
				"warning": &"OpenUIWarning", "danger": &"OpenUIError", "info": &"OpenUIInfo",
			}.get(props.get("variant", props.get("color", "")), &"OpenUIInset")
	if rich.text != text:
		rich.text = text


static func glyph(icon: Variant) -> String:
	var name: String = icon.props.get("name", "") if icon is Model.Element else Values.string(icon)
	return GLYPHS.get(name, "◇")
