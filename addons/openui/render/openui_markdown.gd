extends RefCounted
## Converts a small Markdown subset to escaped RichTextLabel BBCode.

const Palette = preload("../theme/openui_theme.gd")

static var _inline_pattern := RegEx.create_from_string(
	"(`[^`]+`)|\\[([^\\]\\n]+)\\]\\(([^\\s()]+)\\)|(\\*\\*|__)(.+?)\\4|(\\*|_)(.+?)\\6")
static var _list_pattern := RegEx.create_from_string("^\\s*(?:([-*+])|([0-9]+)[.)])\\s+(.+)$")


static func convert(markdown: String, rich: RichTextLabel) -> String:
	var output := PackedStringArray()
	var code := false
	for line: String in markdown.replace("\r\n", "\n").split("\n"):
		if line.strip_edges().begins_with("```"):
			output.append("[/code]" if code else "[code]")
			code = not code
		elif code:
			output.append(escape(line))
		elif line.begins_with("#") and line.get_slice(" ", 0).strip_edges(true, false).replace("#", "").is_empty() and " " in line:
			var level := line.find(" ")
			var font := Palette.font_size(rich, "markdown_h%d" % mini(level, 4), "OpenUIText")
			output.append("[font_size=%d][b]%s[/b][/font_size]" % [font, _inline(line.substr(level + 1))])
		else:
			var item := _list_pattern.search(line)
			if item != null:
				var marker := item.get_string(2)
				output.append("  %s  %s" % ["•" if marker.is_empty() else marker + ".", _inline(item.get_string(3))])
			else:
				output.append(_inline(line))
	if code:
		output.append("[/code]")
	return "\n".join(output)


static func escape(text: String) -> String:
	# Split first so the escape sequences themselves are left intact.
	var escaped := PackedStringArray()
	for part: String in text.split("["):
		escaped.append(part.replace("]", "[rb]"))
	return "[lb]".join(escaped)


static func _inline(text: String, depth: int = 0) -> String:
	if depth >= 8:
		return escape(text)
	var output := ""
	var offset := 0
	for token: RegExMatch in _inline_pattern.search_all(text):
		output += escape(text.substr(offset, token.get_start() - offset))
		offset = token.get_end()
		if not token.get_string(1).is_empty():
			var code := token.get_string(1)
			output += "[code]%s[/code]" % escape(code.substr(1, code.length() - 2))
		elif not token.get_string(2).is_empty():
			var url := token.get_string(3)
			var label := _inline(token.get_string(2), depth + 1)
			output += "[url=%s]%s[/url]" % [url, label] if safe_link(url) else label
		elif not token.get_string(4).is_empty():
			output += "[b]%s[/b]" % _inline(token.get_string(5), depth + 1)
		else:
			output += "[i]%s[/i]" % _inline(token.get_string(7), depth + 1)
	return output + escape(text.substr(offset))


static func safe_link(url: String) -> bool:
	return not ("[" in url or "]" in url or url.contains(String.chr(34)) or "'" in url) \
		and (url.begins_with("https://") or url.begins_with("http://") or url.begins_with("mailto:"))
