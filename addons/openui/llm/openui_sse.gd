extends RefCounted
## Buffers bytes to preserve UTF-8 characters split across HTTP chunks.

var _line := PackedByteArray()
var _data := PackedStringArray()
var _previous_cr := false
var _first_line := true


func push(bytes: PackedByteArray) -> PackedStringArray:
	var events := PackedStringArray()
	var start := 0
	for index: int in bytes.size():
		var byte := bytes[index]
		if byte == 13 or (byte == 10 and not _previous_cr):
			_line.append_array(bytes.slice(start, index))
			_collect_line(events)
		if byte == 10 or byte == 13:
			start = index + 1
		_previous_cr = byte == 13
	_line.append_array(bytes.slice(start))
	return events


func _collect_line(events: PackedStringArray) -> void:
	var line := _line.get_string_from_utf8()
	_line.clear()
	if _first_line:
		line = line.trim_prefix("\uFEFF")
		_first_line = false
	if line.is_empty():
		if not _data.is_empty():
			events.append("\n".join(_data))
			_data.clear()
	elif line == "data" or line.begins_with("data:"):
		_data.append(line.substr(5).trim_prefix(" "))
