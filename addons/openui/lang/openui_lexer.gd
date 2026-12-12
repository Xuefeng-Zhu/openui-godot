class_name OpenUILexer
extends RefCounted
## Tokenizes prepared source. Unknown characters are skipped.

const VALUE_TOKENS := ["name", "state", "partial-state", "literal", "number", "string", ")", "]"]
const PUNCTUATION := "=><+-*/%!?:.,()[]{}&|"
const DOUBLE_OPERATORS := ["==", "!=", ">=", "<=", "&&", "||"]
const ESCAPES := {"n": "\n", "t": "\t", "\\": "\\", "'": "'"}
const UNICODE_REPLACEMENT := 0xfffd
const JSON_ESCAPES := {"n": "\n", "t": "\t", "\\": "\\", '"': '"', "/": "/",
	"r": "\r", "b": "\b", "f": "\f"}

class Token:
	var kind: String
	var value: Variant
	var start: int
	var end: int

	func _init(token_kind: String, token_value: Variant, first: int, last: int) -> void:
		kind = token_kind
		value = token_value
		start = first
		end = last


class Scan:
	var tokens: Array[Token] = []
	var open_string := false


static func is_digit(code: int) -> bool:
	return code >= 48 and code <= 57


static func is_name_start(code: int) -> bool:
	return is_component_start(code) or (code >= 97 and code <= 122) or code == 95


static func is_component_start(code: int) -> bool:
	return code >= 65 and code <= 90


func scan(source: String, stream_source: String = "") -> Scan:
	var result := Scan.new()
	var index := 0
	var previous := ""
	while index < source.length():
		var start := index
		var character := source[index]
		var code := source.unicode_at(index)
		var next_code := source.unicode_at(index + 1) if index + 1 < source.length() else 0
		var kind := character
		var value: Variant = character
		index += 1
		if character == '"' or character == "'":
			var parsed := _string(source, start)
			index = parsed.end
			result.open_string = not parsed.closed
			kind = "string"
			value = parsed.value
		elif is_digit(code) or (character == "-" and is_digit(next_code) and previous not in VALUE_TOKENS):
			index = _number_end(source, start)
			var raw := source.substr(start, index - start)
			kind = "number"
			value = raw.to_float() if raw.is_valid_float() and raw[-1] not in "eE+-" else null
		elif is_name_start(code) or (character in "$@" and is_name_start(next_code)):
			while index < source.length():
				var next := source.unicode_at(index)
				if not is_name_start(next) and not is_digit(next):
					break
				index += 1
			value = source.substr(start, index - start)
			match character:
				"$":
					kind = "state"
					if index == source.length() and stream_source.ends_with(value):
						kind = "partial-state"
				"@":
					kind = "function"
					value = value.substr(1)
				_:
					kind = "name"
					if value in ["true", "false", "null"]:
						kind = "literal"
						value = {"true": true, "false": false, "null": null}[value]
		elif character == "$" and index == source.length() and stream_source.ends_with("$"):
			kind = "partial-state"
		elif character == "\n" or (character == "\r" and next_code == 10):
			kind = "\n"
			index = start + (2 if character == "\r" else 1)
		elif character in PUNCTUATION:
			var pair := source.substr(start, 2)
			if pair in DOUBLE_OPERATORS:
				index += 1
				kind = pair
			elif character in "&|":
				kind = character.repeat(2)
		else:
			continue
		result.tokens.append(Token.new(kind, value, start, index))
		previous = kind
	return result


func _number_end(source: String, start: int) -> int:
	var index := start + int(source[start] == "-")
	while index < source.length() and is_digit(source.unicode_at(index)):
		index += 1
	if index + 1 < source.length() and source[index] == "." and is_digit(source.unicode_at(index + 1)):
		index += 1
		while index < source.length() and is_digit(source.unicode_at(index)):
			index += 1
	if index < source.length() and source[index] in "eE":
		index += 1
		if index < source.length() and source[index] in "+-":
			index += 1
		while index < source.length() and is_digit(source.unicode_at(index)):
			index += 1
	return index


func _string(source: String, start: int) -> Dictionary:
	var quote := source[start]
	var escapes := JSON_ESCAPES if quote == '"' else ESCAPES
	var pieces := PackedStringArray()
	var index := start + 1
	var segment := index
	while index < source.length():
		var character := source[index]
		if character == quote:
			pieces.append(source.substr(segment, index - segment))
			return {"end": index + 1, "value": "".join(pieces), "closed": true}
		if character != "\\":
			index += 1
			continue
		pieces.append(source.substr(segment, index - segment))
		index += 1
		if index == source.length():
			pieces.append("\\")
			segment = index
			break
		character = source[index]
		index += 1
		if character == "u" and quote == '"':
			var code := _hex(source, index)
			if code >= 0:
				index += 4
				if code >= 0xd800 and code <= 0xdbff and source.substr(index, 2) == "\\u":
					var low := _hex(source, index + 2)
					if low >= 0xdc00 and low <= 0xdfff:
						code = 0x10000 + ((code - 0xd800) << 10) + low - 0xdc00
						index += 6
				# Godot String treats NUL as a terminator and rejects lone surrogates.
				if code == 0 or (code >= 0xd800 and code <= 0xdfff):
					code = UNICODE_REPLACEMENT
				pieces.append(String.chr(code))
			else:
				pieces.append(character)
		else:
			pieces.append(escapes.get(character, character))
		segment = index
	pieces.append(source.substr(segment))
	return {"end": index, "value": "".join(pieces), "closed": false}


func _hex(source: String, index: int) -> int:
	var raw := source.substr(index, 4)
	if raw.length() == 4 and raw.is_valid_hex_number(false) and raw[0] not in "+-":
		return raw.hex_to_int()
	return -1
