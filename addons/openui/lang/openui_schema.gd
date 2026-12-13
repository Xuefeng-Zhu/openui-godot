class_name OpenUISchema
extends RefCounted
## Matches LibrarySpec schemas, including OpenUI component and action slots.

const Library = preload("openui_library_spec.gd")
const Model = preload("openui_model.gd")


static func matches(value: Variant, schema: Dictionary, library: Library,
		final: bool, depth: int = 0) -> bool:
	if depth >= 96:
		return false
	schema = library.data_schema(schema)
	match library.slot(schema):
		"component":
			return value is Model.Element
		"action":
			if value is Model.Action:
				return true
			if value is Array:
				return value.all(func(item: Variant) -> bool: return item is Model.Action)
			if not value is Dictionary or not value.get("type") is String:
				return false
			var name := Library.ref_name(schema)
			if not name.is_empty():
				schema = library.definitions.get(name, {})
	var options := Library.alternatives(schema)
	if not options.is_empty() and not options.any(func(option: Dictionary) -> bool:
		return matches(value, option, library, final, depth + 1)):
		return false
	for option: Dictionary in schema.get("allOf", []):
		if not matches(value, option, library, final, depth + 1):
			return false
	if not scalar_matches(value, schema, final):
		return false
	var items: Variant = schema.get("items")
	if value is Array and items is Dictionary:
		var component_items := library.slot(items) == "component"
		for item: Variant in value:
			if item == null and component_items:
				continue
			if not matches(item, items, library, final, depth + 1):
				return false
	if value is Dictionary:
		var props: Dictionary = schema.get("properties", {})
		for key: String in schema.get("required", []):
			if not value.has(key):
				return false
		for key: String in value:
			var rule: Variant = props.get(key, schema.get("additionalProperties", {}))
			if (rule is bool and not rule) or (rule is Dictionary and not matches(value[key], rule, library, final, depth + 1)):
				return false
	return true


static func scalar_matches(value: Variant, schema: Dictionary, final: bool) -> bool:
	if not type_matches(value, schema.get("type")):
		return false
	if final:
		if schema.has("enum") and not schema.enum.any(func(item: Variant) -> bool: return json_equal(value, item)):
			return false
		if schema.has("const") and not json_equal(value, schema["const"]):
			return false
	if value is int or value is float:
		var numeric := float(value)
		if not is_finite(numeric):
			return false
		if numeric < float(schema.get("minimum", -INF)) or numeric > float(schema.get("maximum", INF)):
			return false
		if numeric <= float(schema.get("exclusiveMinimum", -INF)) or numeric >= float(schema.get("exclusiveMaximum", INF)):
			return false
		var multiple := float(schema.get("multipleOf", 0.0))
		if multiple > 0.0 and absf(numeric / multiple - roundf(numeric / multiple)) > 1e-10:
			return false
	var suffix := ""
	var length := 0
	if value is Array:
		suffix = "Items"
		length = value.size()
	elif value is Dictionary:
		suffix = "Properties"
		length = value.size()
	elif value is String:
		suffix = "Length"
		length = value.length()
	if not suffix.is_empty() and (length < schema.get("min" + suffix, 0) or length > schema.get("max" + suffix, INF)):
		return false
	if value is String and schema.has("pattern"):
		var regex := RegEx.create_from_string(schema.pattern)
		return not regex.is_valid() or regex.search(value) != null
	return true


static func type_matches(value: Variant, expected: Variant) -> bool:
	if expected == null:
		return true
	var options: Array = expected if expected is Array else [expected]
	match typeof(value):
		TYPE_NIL: return "null" in options
		TYPE_BOOL: return "boolean" in options
		TYPE_STRING: return "string" in options
		TYPE_INT, TYPE_FLOAT:
			return "number" in options or ("integer" in options and is_finite(float(value))
				and floorf(float(value)) == float(value))
		TYPE_DICTIONARY: return "object" in options
		TYPE_ARRAY: return "array" in options
	return false


static func json_equal(left: Variant, right: Variant) -> bool:
	if (left is int or left is float) and (right is int or right is float):
		return left == right
	if typeof(left) != typeof(right):
		return false
	if left is Array:
		if left.size() != right.size():
			return false
		for index: int in left.size():
			if not json_equal(left[index], right[index]):
				return false
		return true
	if left is Dictionary:
		if left.size() != right.size():
			return false
		for key: Variant in left:
			if not right.has(key) or not json_equal(left[key], right[key]):
				return false
		return true
	if left is Model.Binding:
		return right is Model.Binding and left.name == right.name and left.pending == right.pending \
			and json_equal(left.transform, right.transform)
	if left is Model.Element:
		return right is Model.Element and left.type == right.type and left.statement_id == right.statement_id \
			and left.named == right.named and left.pending == right.pending and json_equal(left.props, right.props)
	if left is Model.Action:
		return right is Model.Action and json_equal(left.steps, right.steps)
	if left is Model.Step:
		return right is Model.Step and left.name == right.name \
			and json_equal(left.args, right.args) and json_equal(left.params, right.params)
	if left is Model.Deferred:
		return right is Model.Deferred and left.statement_id == right.statement_id \
			and json_equal(left.expression, right.expression) and json_equal(left.locals, right.locals)
	return left == right
