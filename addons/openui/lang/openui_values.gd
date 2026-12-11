class_name OpenUIValues
extends RefCounted
## JavaScript-style scalar conversions, operators, and built-in functions.

const Model = preload("openui_model.gd")
const METADATA := ["__openui_loading", "__openui_refetching", "__openui_errors"]
const UNICODE_REPLACEMENT := 0xfffd
const NUMBER_PATTERN := "[+-]?(?:Infinity|(?:[0-9]+(?:\\.[0-9]*)?|\\.[0-9]+)(?:[eE][+-]?[0-9]+)?)"
const SPACE := "\t\n\v\f\r \u00a0\u1680\u2000\u2001\u2002\u2003\u2004\u2005\u2006\u2007\u2008\u2009\u200a\u2028\u2029\u202f\u205f\u3000\ufeff"
# Godot does not expose the platform's Unicode collator. These primary weights
# cover common Latin letters, with accent and case used as subsequent weights.
const ACCENTS := {
	"à": "a1", "á": "a2", "â": "a3", "ã": "a4", "ä": "a5", "å": "a6",
	"ç": "c1", "è": "e1", "é": "e2", "ê": "e3", "ë": "e5",
	"ì": "i1", "í": "i2", "î": "i3", "ï": "i5", "ñ": "n4",
	"ò": "o1", "ó": "o2", "ô": "o3", "õ": "o4", "ö": "o5", "ø": "o6",
	"ù": "u1", "ú": "u2", "û": "u3", "ü": "u5", "ý": "y2", "ÿ": "y5",
}
static var _number_pattern := RegEx.create_from_string("^" + NUMBER_PATTERN + "$")
static var _float_pattern := RegEx.create_from_string("^" + NUMBER_PATTERN)
static var _integer_key := RegEx.create_from_string("^(?:0|[1-9][0-9]*)$")


static func parse_number(text: String) -> float:
	text = text.lstrip(SPACE).rstrip(SPACE)
	if text.is_empty():
		return 0.0
	if _number_pattern.search(text) != null:
		return _decimal(text)
	if text.length() > 2 and text[0] == "0":
		var base: int = {"x": 16, "b": 2, "o": 8}.get(text[1].to_lower(), 0)
		if base != 0:
			var digits := "0123456789abcdef".left(base)
			var result := 0.0
			for character: String in text.substr(2).to_lower():
				var digit := digits.find(character)
				if digit < 0:
					return NAN
				result = result * base + digit
			return result
	return NAN


static func parse_float(text: String) -> float:
	var prefix := _float_pattern.search(text.lstrip(SPACE))
	return _decimal(prefix.get_string()) if prefix != null else NAN


static func _decimal(text: String) -> float:
	if text.ends_with("Infinity"):
		return -INF if text.begins_with("-") else INF
	return text.to_float()


static func number(value: Variant) -> float:
	var numeric := 0.0
	if value is float or value is int or value is bool:
		numeric = float(value)
	elif value is String:
		numeric = parse_number(value)
	return 0.0 if is_nan(numeric) else numeric


static func null_if_omitted(value: Variant) -> Variant:
	return null if Model.omitted(value) else value


static func truthy(value: Variant) -> bool:
	if value == null or Model.omitted(value):
		return false
	if value is String:
		return not value.is_empty()
	if value is bool:
		return value
	if value is int or value is float:
		return value != 0 and not is_nan(float(value))
	return true


static func string(value: Variant) -> String:
	if value == null or Model.omitted(value):
		return ""
	if value is String:
		return value
	if value is bool:
		return "true" if value else "false"
	if value is float or value is int:
		return _number_text(float(value))
	if value is Array:
		var elements := PackedStringArray()
		for item: Variant in value:
			elements.append(string(item))
		return ",".join(elements)
	return "[object Object]"


static func _number_text(value: float) -> String:
	if value == 0:
		return "0"
	if is_nan(value):
		return "NaN"
	if is_inf(value):
		return "Infinity" if value > 0 else "-Infinity"
	var magnitude := absf(value)
	var sign_text := "-" if value < 0 else ""
	# A round-trip check avoids extending short decimals with binary rounding noise.
	var exponent := floori(log(magnitude) / log(10.0))
	var scale := pow(10.0, clampi(exponent, -308, 308))
	var coefficient := magnitude / scale
	exponent = clampi(exponent, -308, 308)
	while coefficient < 1.0:
		coefficient *= 10.0
		exponent -= 1
	while coefficient >= 10.0:
		coefficient /= 10.0
		exponent += 1
	var digits := ""
	for places: int in 17:
		digits = String.num(coefficient, places)
		var candidate := ("%se%d" % [digits, exponent]).to_float()
		if candidate == magnitude:
			break
	var parts := digits.split(".")
	var position := parts[0].length() + exponent
	digits = "".join(parts).rstrip("0")
	if magnitude >= 1e-6 and magnitude < 1e21:
		if position <= 0:
			return sign_text + "0." + "0".repeat(-position) + digits
		if position >= digits.length():
			return sign_text + digits + "0".repeat(position - digits.length())
		return sign_text + digits.insert(position, ".")
	var tail := digits.substr(1)
	var normalized := digits[0] + ("." + tail if not tail.is_empty() else "")
	var power := position - 1
	return "%s%se%s%d" % [sign_text, normalized, "+" if power >= 0 else "", power]


static func equal(left: Variant, right: Variant) -> bool:
	left = null_if_omitted(left)
	right = null_if_omitted(right)
	if left == null or right == null:
		return left == null and right == null
	var left_numeric := left is int or left is float
	var right_numeric := right is int or right is float
	if left_numeric and right_numeric:
		return float(left) == float(right)
	if typeof(left) == typeof(right):
		if left is Array or left is Dictionary or left is Object:
			return is_same(left, right)
		return left == right
	if left is bool:
		return equal(int(left), right)
	if right is bool:
		return equal(left, int(right))
	if left_numeric and right is String:
		return float(left) == parse_number(right)
	if right_numeric and left is String:
		return parse_number(left) == float(right)
	if (left is Array or left is Dictionary or left is Object) and (right is String or right_numeric):
		return equal(string(left), right)
	if (right is Array or right is Dictionary or right is Object) and (left is String or left_numeric):
		return equal(left, string(right))
	return false


static func binary(operator: String, left: Variant, right: Variant) -> Variant:
	if operator == "+" and (left is String or right is String):
		return string(left) + string(right)
	if operator == "==" or operator == "!=":
		return equal(left, right) == (operator == "==")
	var a := number(left)
	var b := number(right)
	match operator:
		"+": return a + b
		"-": return a - b
		"*": return a * b
		"/": return a / b if b != 0.0 else 0.0
		"%": return fmod(a, b) if b != 0.0 else 0.0
		">": return a > b
		"<": return a < b
		">=": return a >= b
		"<=": return a <= b
	return null


static func _property(value: Variant, key: String) -> Variant:
	if key in METADATA:
		return null
	if value is Dictionary:
		return value.get(key)
	if value is String:
		return _string_property(value, key)
	if value is Array:
		var length: int = value.size()
		if key == "length":
			return length
		if key.length() <= str(length).length() and _integer_key.search(key) != null:
			var index := key.to_int()
			return value[index] if index < length else null
	return null


static func _string_property(value: String, key: String) -> Variant:
	var units := value.to_utf16_buffer()
	var length := units.size() >> 1
	if key == "length":
		return length
	if key.length() > str(length).length() or _integer_key.search(key) == null:
		return null
	var index := key.to_int()
	if index >= length:
		return null
	var unit := units.decode_u16(index * 2)
	# An indexed astral character produces a single UTF-16 surrogate. Godot's
	# String only represents Unicode scalars, so expose U+FFFD for that unit.
	return String.chr(UNICODE_REPLACEMENT if unit >= 0xd800 and unit <= 0xdfff else unit)


static func access(value: Variant, key: Variant, member: bool = false) -> Variant:
	if key == null or Model.omitted(key):
		return null
	if value is Array:
		if member and key != "length":
			var items: Array = []
			for item: Variant in value:
				items.append(_property(item, string(key)))
			return items
		if not member and (not (key is int or key is float) or not is_finite(float(key))
				or floorf(float(key)) != float(key)):
			return null
	return _property(value, string(key))


static func _field(value: Variant, path: String) -> Variant:
	if path.is_empty():
		return value
	for key: String in path.split("."):
		value = _property(value, key)
	return value


static func builtin(name: String, args: Array) -> Variant:
	var first: Variant = args[0] if not args.is_empty() else null
	var second: Variant = args[1] if args.size() > 1 else null
	var option: Variant = args[2] if args.size() > 2 else null
	var items: Array = first if first is Array else []
	match name:
		"Count": return items.size()
		"First": return items.front() if not items.is_empty() else null
		"Last": return items.back() if not items.is_empty() else null
		"Sum", "Avg", "Min", "Max": return _aggregate(name, items)
		"Filter":
			return _filter(items, string(second), "==" if option == null else string(option),
				args[3] if args.size() > 3 else null)
		"Sort":
			return _sorted(items, string(second), option == "desc") if first is Array else first
	return _math_map(name, first, number(second))


static func _aggregate(name: String, items: Array) -> float:
	if items.is_empty():
		return 0.0
	var total := 0.0
	var smallest := INF
	var largest := -INF
	for item: Variant in items:
		var value := number(item)
		total += value
		smallest = minf(smallest, value)
		largest = maxf(largest, value)
	match name:
		"Avg": return total / items.size()
		"Min": return smallest
		"Max": return largest
	return total


static func _filter(items: Array, field: String, operator: String, target: Variant) -> Array:
	var result: Array = []
	for item: Variant in items:
		var value: Variant = _field(item, field)
		if operator == "contains":
			if string(target) in string(value):
				result.append(item)
		elif binary(operator, value, target) == true and operator in ["==", "!=", ">", "<", ">=", "<="]:
			result.append(item)
	return result


static func _sorted(items: Array, field: String, descending: bool) -> Array:
	var decorated: Array[Dictionary] = []
	for index: int in items.size():
		var key: Variant = _field(items[index], field)
		var numeric := NAN
		if key is int or key is float or (key is String and not key.is_empty()):
			numeric = number(key) if not key is String else parse_number(key)
		decorated.append({"index": index, "numeric": numeric, "text": _collation_key(string(key))})
	decorated.sort_custom(func(left: Dictionary, right: Dictionary) -> bool:
		var order: int
		if not is_nan(left.numeric) and not is_nan(right.numeric):
			order = int(left.numeric > right.numeric) - int(left.numeric < right.numeric)
		else:
			order = left.text.casecmp_to(right.text)
		return left.index < right.index if order == 0 else ((order > 0) if descending else (order < 0)))
	var result: Array = []
	for item: Dictionary in decorated:
		result.append(items[item.index])
	return result


static func _collation_key(text: String) -> String:
	var primary := PackedStringArray()
	var accents := PackedStringArray()
	var casing := PackedStringArray()
	for character: String in text:
		var lower := character.to_lower()
		var weight: String = ACCENTS.get(lower, lower + "0")
		primary.append(weight.left(-1))
		accents.append(weight.right(1))
		casing.append("0" if lower == character else "1")
	return "".join(primary) + "\u0001" + "".join(accents) + "\u0001" + "".join(casing)


static func _math_map(name: String, value: Variant, decimals: float) -> Variant:
	if value is Array:
		var result: Array = []
		for item: Variant in value:
			result.append(_math_map(name, item, decimals))
		return result
	var numeric := number(value)
	match name:
		"Abs": return absf(numeric)
		"Floor": return floorf(numeric)
		"Ceil": return ceilf(numeric)
		"Round":
			var factor := pow(10.0, decimals)
			var scaled := numeric * factor
			if factor == 0.0 or not is_finite(scaled):
				return scaled
			var lower := floorf(scaled)
			return (lower + float(scaled - lower >= 0.5)) / factor
	return null
