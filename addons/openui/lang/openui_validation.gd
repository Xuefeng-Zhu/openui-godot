class_name OpenUIValidation
extends RefCounted
## Validates an input's rules in declaration order. An empty result means success.

const Values = preload("openui_values.gd")
static var _email := RegEx.create_from_string("^[^\\s@]+@[^\\s@]+\\.[^\\s@]+\\z")
static var _url := RegEx.create_from_string(
	"^[A-Za-z][A-Za-z0-9+.-]*://(?:[^/\\s?#@]+@)?(?:\\[[0-9a-fA-F:.]+\\]|[^/\\s?#:@\\[\\]]+)(?::[0-9]+)?(?:[/?#]|$)")


static func check(value: Variant, rules: Dictionary = {}) -> String:
	var empty: bool = value == null or (value is String and value.is_empty()) 		or ((value is Array or value is Dictionary) and value.is_empty())
	for rule: String in rules:
		var parameter: Variant = rules[rule]
		if parameter == null or (parameter is bool and not parameter):
			continue
		if rule == "required" and empty:
			return "This field is required"
		if empty:
			continue
		match rule:
			"email":
				if not value is String or _email.search(value) == null:
					return "Please enter a valid email"
			"url":
				if not value is String or _url.search(value) == null:
					return "Please enter a valid URL"
			"numeric":
				if is_nan(_numeric(value)):
					return "Must be a number"
			"min", "max", "minLength", "maxLength":
				var measured := _numeric(value)
				if rule.ends_with("Length"):
					measured = float(value.to_utf16_buffer().size()) / 2.0 if value is String else NAN
				if rule.begins_with("min") and measured < Values.number(parameter):
					return "Must be at least %s" % Values.string(parameter)
				if rule.begins_with("max") and measured > Values.number(parameter):
					return "Must be no more than %s" % Values.string(parameter)
			"pattern":
				if parameter is String and value is String:
					var regex := RegEx.new()
					if regex.compile(parameter) == OK and regex.search(value) == null:
						return "Invalid format"
	return ""


static func _numeric(value: Variant) -> float:
	if value is int or value is float:
		return float(value)
	return Values.parse_float(value) if value is String else NAN
