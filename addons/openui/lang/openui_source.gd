class_name OpenUISource
extends RefCounted
## Selects the OpenUI program from a stored message or a Markdown response.

const MARKER_PREFIX := "]]>openui:"

var _header := RegEx.create_from_string("^\\s*\\$?[A-Za-z_][A-Za-z0-9_]*\\s*=(?!=)")
var _marker := RegEx.create_from_string(
	"(?m)(?:^\\]\\]>openui:[a-z]+|\\]\\]>openui:content)(?:\\?[^\\r\\n]*)?(?=\\r?$)"
	+ "|^\\]\\]>openui:scripts [^\\r\\n]*(?=\\r?$)")
var _tag := RegEx.create_from_string("^[A-Za-z0-9_+-]+(?=[ \\t\\r\\n]|$)")
var _stream_header := RegEx.create_from_string(
	"^(?:\\]\\]>openui:content(?:\\?[^\\r\\n]*)?\\r?\\n)?(?:[ \\t]*```(?:openui-lang)?[ \\t]*\\r?\\n)?")

var stream_append_only := false
var _stream_prepared := ""
var _stream_overlap := ""
var _stream_quote := ""
var _stream_escape := false
var _stream_comment := false
var _stream_slash := false
var _stream_legacy := false
var _stream_opening := false


func begin_stream() -> void:
	_stream_prepared = ""
	_stream_overlap = ""
	_stream_quote = ""
	_stream_escape = false
	_stream_comment = false
	_stream_slash = false
	_stream_legacy = false
	_stream_opening = false
	stream_append_only = false


## Incrementally normalizes plain source and the usual leading fence/content
## header. A later fence or marker may reinterpret earlier lines, so use the
## full message rules for those responses.
func prepare_append(source: String, chunk: String, final: bool) -> String:
	stream_append_only = false
	if _stream_legacy:
		return prepare(source, final)
	var probe := _stream_overlap + chunk
	var special := "```" in probe or "]]>" in probe
	_stream_overlap = probe.right(2)
	if _stream_opening or special:
		var header_end := _stream_header.search(source).get_end()
		var body := source.substr(header_end)
		if header_end > 0 and not "```" in body and not "]]>" in body:
			begin_stream()
			_stream_overlap = body.right(2)
			_append_stream_body(body)
		elif not final and not "\n" in body:
			_stream_opening = true
			return prepare(source, final)
		else:
			_stream_legacy = true
			return prepare(source, final)
	else:
		stream_append_only = true
		_append_stream_body(chunk)
	if not final and source.ends_with("]") and _pending_marker_start(source) >= 0:
		stream_append_only = false
		return prepare(source, false)
	return _stream_prepared


func _append_stream_body(chunk: String) -> void:
	var parts := PackedStringArray()
	var start := 0
	for index: int in chunk.length():
		var character := chunk[index]
		if _stream_comment:
			if character == "\n":
				_stream_comment = false
				start = index
			continue
		if not _stream_quote.is_empty():
			if _stream_escape:
				_stream_escape = false
			elif character == "\\":
				_stream_escape = true
			elif character == _stream_quote:
				_stream_quote = ""
		elif _stream_slash and character == "/":
			if index == 0:
				_stream_prepared = _stream_prepared.left(-1)
			else:
				parts.append(chunk.substr(start, index - 1 - start))
			_stream_slash = false
			_stream_comment = true
		elif character == "#":
			parts.append(chunk.substr(start, index - start))
			_stream_slash = false
			_stream_comment = true
		else:
			_stream_slash = character == "/"
			if character == '"' or character == "'":
				_stream_quote = character
	if not _stream_comment:
		parts.append(chunk.substr(start))
	var addition := "".join(parts)
	_stream_prepared += addition.strip_edges(true, false) if _stream_prepared.is_empty() else addition


func prepare(source: String, final: bool = true) -> String:
	var content := message_content(source, final)
	# Plain Lang can go straight to the incremental syntax scanner. Comments
	# still need stripping, but only fences need the line-by-line selection.
	if "```" not in content:
		return _strip_comments(content).strip_edges(true, false)
	var blocks: Array[String] = []
	var outside := PackedStringArray()
	var block := PackedStringArray()
	var in_block := false
	var skip := false
	var quote := ""
	var lines := content.split("\n")
	for index: int in lines.size():
		var line := lines[index] + ("\n" if index < lines.size() - 1 else "")
		var trimmed := line.lstrip(" \t")
		if quote.is_empty() and trimmed.begins_with("```") and trimmed.find("```", 3) < 0:
			in_block = not in_block
			if not in_block:
				if not skip:
					blocks.append("".join(block))
				block.clear()
				continue
			var rest := trimmed.substr(3).lstrip(" \t")
			var tag_match := _tag.search(rest)
			skip = tag_match != null and tag_match.get_string() == "openui-js"
			if tag_match != null and _header.search(rest) == null:
				rest = rest.substr(tag_match.get_end()).lstrip(" \t")
			if not skip:
				if not rest.strip_edges().is_empty():
					block.append(rest)
				quote = _fence_quote(rest, "", true)
		elif not in_block:
			outside.append(line)
			quote = _fence_quote(line, quote, _header.search(line) != null)
		elif not skip:
			block.append(line)
			quote = _fence_quote(line, quote, true)
	if in_block and not skip:
		blocks.append("".join(block))
	var raw := "".join(outside)
	var fenced := "\n".join(blocks)
	for contents: String in blocks:
		for line: String in contents.split("\n"):
			var trimmed := line.strip_edges()
			if trimmed.is_empty() or trimmed.begins_with("#") or trimmed.begins_with("//"):
				continue
			if _header.search(line) != null:
				return _strip_comments(fenced).strip_edges(true, false)
			break
	for line: String in outside:
		if _header.search(line) != null:
			return _strip_comments(raw).strip_edges(true, false)
	return _strip_comments(fenced if not fenced.is_empty() else raw).strip_edges(true, false)


## Returns the last program section without storage markers or context.
func message_content(source: String, final: bool = true) -> String:
	var quoted_marker := -1
	if not final and not source.ends_with("\n") and (source.ends_with("]") or "]]>" in source):
		var marker_start := _pending_marker_start(source)
		if marker_start >= 0:
			if _inside_string(source.left(marker_start)):
				quoted_marker = marker_start
			else:
				source = source.left(marker_start)
	if "]]>" not in source:
		return source
	var parts := PackedStringArray()
	var cursor := 0
	var include := true
	for marker: RegExMatch in _marker.search_all(source):
		if marker.get_start() == quoted_marker:
			break
		if include:
			parts.append(source.substr(cursor, marker.get_start() - cursor).trim_suffix("\n").trim_suffix("\r"))
		var kind := marker.get_string().substr(MARKER_PREFIX.length()).get_slice("?", 0).get_slice(" ", 0)
		if kind == "content":
			parts.clear()
			include = true
		elif kind != "end":
			include = false
		cursor = marker.get_end()
		if source.substr(cursor, 2) == "\r\n":
			cursor += 2
		elif source.substr(cursor, 1) == "\n":
			cursor += 1
	if include and cursor < source.length():
		parts.append(source.substr(cursor))
	return "\n".join(parts)


func _pending_marker_start(source: String) -> int:
	var line_start := source.rfind("\n") + 1
	var line := source.substr(line_start)
	if not line.is_empty() and (MARKER_PREFIX.begins_with(line) or line.begins_with(MARKER_PREFIX)):
		return line_start
	var marker_start := source.rfind("]]")
	if marker_start >= line_start:
		var ending := source.substr(marker_start)
		if "]]>openui:content".begins_with(ending) or ending.begins_with("]]>openui:content?"):
			return marker_start
	return -1


func _inside_string(prefix: String) -> bool:
	if "]]>" in prefix:
		var markers := _marker.search_all(prefix)
		if not markers.is_empty():
			prefix = prefix.substr(markers.back().get_end())
	var quote := ""
	var in_program := false
	for line: String in prefix.split("\n"):
		in_program = in_program or _header.search(line) != null
		quote = _line_quote(line, quote, in_program)
	return not quote.is_empty()


## Reads the winning content section, its attributes, following context and end flag.
## Plain Lang and Markdown responses have empty attributes and no end marker.
func parse_message(source: String) -> Dictionary:
	var message := {"content": message_content(source), "context": null, "attributes": {}, "end": false}
	if "]]>" not in source:
		return message
	var context_start := -1
	for marker: RegExMatch in _marker.search_all(source):
		var header := marker.get_string().substr(MARKER_PREFIX.length())
		var kind := header.get_slice("?", 0).get_slice(" ", 0)
		if context_start >= 0:
			message.context = _decode_context(source.substr(context_start, marker.get_start() - context_start)
				.trim_suffix("\n").trim_suffix("\r"))
			context_start = -1
		match kind:
			"content":
				var query := header.find("?")
				message.attributes = _read_attributes(header.substr(query + 1)) if query >= 0 else {}
				message.context = null
				message.end = false
			"context":
				context_start = marker.get_end()
				if source.substr(context_start, 2) == "\r\n":
					context_start += 2
				elif source.substr(context_start, 1) == "\n":
					context_start += 1
			"end":
				message.end = true
	if context_start >= 0:
		message.context = _decode_context(source.substr(context_start))
	return message


## Writes the stored-message protocol. Attribute values are URL form encoded.
static func build_message(content: String, context: Variant = null, attributes: Dictionary = {},
		complete: bool = false) -> String:
	var query := PackedStringArray()
	for key: String in attributes:
		query.append(_encode_attribute(key) + "=" + _encode_attribute(str(attributes[key])))
	var result := MARKER_PREFIX + "content"
	if not query.is_empty():
		result += "?" + "&".join(query)
	result += "\n" + content
	if context != null:
		result += "\n" + MARKER_PREFIX + "context\n"
		result += context if context is String else JSON.stringify(context, "", false, true)
	if complete:
		result += "\n" + MARKER_PREFIX + "end"
	return result


static func _read_attributes(query: String) -> Dictionary:
	var attributes := {}
	for pair: String in query.split("&", false):
		var equal := pair.find("=")
		var name := (pair if equal < 0 else pair.left(equal)).replace("+", "%20").uri_decode()
		if not name.is_empty():
			attributes[name] = "" if equal < 0 else pair.substr(equal + 1).replace("+", "%20").uri_decode()
	return attributes


static func _encode_attribute(value: String) -> String:
	return value.uri_encode().replace("%20", "+").replace("~", "%7E").replace("%2A", "*")


static func _decode_context(body: String) -> Variant:
	var json := JSON.new()
	return json.data if json.parse(body) == OK else body


func _fence_quote(line: String, quote: String, allow: bool) -> String:
	var ending := _line_quote(line, quote, allow)
	return ending if ending == '"' else ""


func _line_quote(line: String, quote: String, allow: bool) -> String:
	if quote.is_empty() and not allow:
		return ""
	var index := 0
	while index < line.length():
		var character := line[index]
		if not quote.is_empty():
			if character == "\\":
				index += 2
				continue
			if character == quote:
				quote = ""
		elif character == '"' or character == "'":
			quote = character
		elif character == "#" or (character == "/" and line.substr(index, 2) == "//"):
			break
		index += 1
	return quote


func _strip_comments(source: String) -> String:
	if "#" not in source and "//" not in source:
		return source
	var parts := PackedStringArray()
	var quote := ""
	var start := 0
	var index := 0
	while index < source.length():
		var character := source[index]
		if not quote.is_empty():
			if character == "\\":
				index += 2
				continue
			if character == quote:
				quote = ""
		elif character == '"' or character == "'":
			quote = character
		elif character == "#" or (character == "/" and source.substr(index, 2) == "//"):
			parts.append(source.substr(start, index - start))
			index = source.find("\n", index)
			if index < 0:
				return "".join(parts)
			start = index
		index += 1
	parts.append(source.substr(start))
	return "".join(parts)
