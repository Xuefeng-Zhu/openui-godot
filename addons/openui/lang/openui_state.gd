class_name OpenUIState
extends RefCounted
## Persists variables and scoped fields across frames, complete responses, and edits.

const Model = preload("openui_model.gd")
const Validation = preload("openui_validation.gd")

var values: Dictionary
var field_errors: Dictionary = {}
var changed := false
var _written := {}
var _defaults := {}
var _completed := {}
var _provisional := {}
var _forms: Dictionary
var _invalid_bindings := {}


func _init(restored: Dictionary = {}, forms: Dictionary = {}) -> void:
	values = restored.duplicate(true)
	_forms = forms.duplicate(true)
	for name: String in values:
		_written[name] = true


func apply(program: Model.Result) -> void:
	_defaults = program.defaults
	_provisional.clear()
	for name: String in _defaults:
		var has_declaration: bool = program.statements.has(name) and program.statements[name].kind == "state"
		if not _written.has(name) and (not values.has(name) or (has_declaration and not _completed.has(name))):
			if program.final:
				_store_variable(name, _defaults[name])
			else:
				_provisional[name] = _defaults[name]
		if has_declaration and program.final and not _completed.has(name):
			_completed[name] = true
			changed = true


func write(name: String, value: Variant) -> void:
	if name.begins_with("$"):
		_provisional.erase(name)
		changed = changed or not _written.has(name)
		_written[name] = true
		_store_variable(name, value)
		# Recheck only fields already showing an error, including writes from Set and Reset.
		for scope: String in _invalid_bindings:
			for field: Model.Field in _invalid_bindings[scope].values():
				if field.value.name == name:
					_check_field(field, value, scope)


func _store_variable(name: String, value: Variant) -> void:
	if not values.has(name) or values[name] != value:
		values[name] = copy_value(value)
		changed = true


func reset(names: Array) -> void:
	for name: String in names:
		write(name, _defaults.get(name))


func read(value: Variant) -> Variant:
	if not value is Model.Binding:
		return value
	return null if value.pending else copy_value(_provisional.get(value.name, values.get(value.name)))


func current_values() -> Dictionary:
	return values if _provisional.is_empty() else values.merged(_provisional, true)


func write_field(field: Model.Field, value: Variant, scope: String) -> void:
	if field.value is Model.Binding and field.value.pending:
		return
	_check_field(field, value, scope)
	if field.value is Model.Binding:
		write(field.value.name, value)
	else:
		if not _forms.has(scope):
			_forms[scope] = {}
		var entry := _field_value(field, value)
		if _forms[scope].get(field.name) != entry:
			_forms[scope][field.name] = entry
			changed = true


func read_field(field: Model.Field, scope: String) -> Variant:
	if field.value is Model.Binding:
		return read(field.value)
	var fields: Dictionary = _forms.get(scope, {})
	return copy_value(fields.get(field.name, {}).get("value", field.value))


func validate(fields: Array, scope: String) -> bool:
	field_errors[scope] = {}
	_invalid_bindings.erase(scope)
	for field: Model.Field in fields:
		_check_field(field, read_field(field, scope), scope)
	return field_errors[scope].is_empty()


func _check_field(field: Model.Field, value: Variant, scope: String) -> void:
	if not field_errors.has(scope):
		field_errors[scope] = {}
	if _invalid_bindings.has(scope):
		_invalid_bindings[scope].erase(field.name)
	var error := Validation.check(value, field.rules)
	if error.is_empty():
		field_errors[scope].erase(field.name)
	else:
		field_errors[scope][field.name] = error
		if field.value is Model.Binding:
			if not _invalid_bindings.has(scope):
				_invalid_bindings[scope] = {}
			_invalid_bindings[scope][field.name] = field


func form_state(scope: String, controls: Array) -> Dictionary:
	var saved: Dictionary = _forms.get(scope, {}).duplicate(true)
	for field: Model.Field in controls:
		if field.value is Model.Binding:
			saved[field.name] = _field_value(field, read(field.value))
		elif field.value != null and not saved.has(field.name):
			saved[field.name] = _field_value(field, field.value)
	if not scope.is_empty():
		return {scope: saved}
	var page := values.duplicate(true)
	page.merge(saved, true)
	return page


func stored_forms() -> Dictionary:
	## Includes component types so hosts can persist and restore the form store.
	return _forms.duplicate(true)


func snapshot() -> Dictionary:
	return {"values": values.duplicate(true), "forms": stored_forms(),
		"written": _written.keys(), "completed": _completed.keys()}


func restore(data: Dictionary) -> void:
	var previous := snapshot()
	_provisional.clear()
	values = data.get("values", {}).duplicate(true)
	_forms = data.get("forms", {}).duplicate(true)
	_written.clear()
	for name: String in data.get("written", values.keys()):
		if values.has(name):
			_written[name] = true
	_completed.clear()
	for name: String in data.get("completed", []):
		if values.has(name):
			_completed[name] = true
	field_errors.clear()
	_invalid_bindings.clear()
	changed = changed or previous != snapshot()


static func copy_value(value: Variant) -> Variant:
	return value.duplicate(true) if value is Array or value is Dictionary else value


static func _field_value(field: Model.Field, value: Variant) -> Dictionary:
	return {"value": copy_value(value), "componentType": field.component_type}
