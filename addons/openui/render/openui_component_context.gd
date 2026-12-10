class_name OpenUIComponentContext
extends RefCounted
## Host services for a single mounted custom component.

const Model = preload("../lang/openui_model.gd")

var _children: Dictionary = {}
var _fields: Dictionary = {}
var _dispatch: Callable
var _write_field: Callable


func _init(dispatch_action: Callable, write_field: Callable) -> void:
	_dispatch = dispatch_action
	_write_field = write_field


## Mounts the element or array from a named prop in a Control owned by the
## component. Use first_index to leave room for native children such as a title.
## Pass null for parent to remove a previous mount.
func mount_children(slot: String, parent: Control, first_index: int = 0) -> void:
	if parent == null:
		_children.erase(slot)
	else:
		_children[slot] = {"parent": parent, "first_index": maxi(first_index, 0)}


## Runs an evaluated action in this component's form scope. Await tool actions.
func dispatch(plan: Variant, validate: bool = true) -> bool:
	return await _dispatch.call(self, plan, validate) if _dispatch.is_valid() else false


## Registers a field in the nearest form or the page scope. apply_value receives
## (value, error_message) on each render. Connect the returned Callable to the
## native Control's change signal. Rebind by name to update the field in place.
func bind_field(name: String, component_type: String, value: Variant, apply_value: Callable,
		rules: Dictionary = {}) -> Callable:
	_fields[name] = {"field": Model.Field.new(name, component_type, value, rules.duplicate(true)),
		"apply_value": apply_value}
	return _edit_field.bind(name)


func _edit_field(value: Variant, name: String) -> void:
	if _write_field.is_valid() and _fields.has(name):
		_write_field.call(self, _fields[name].field, value)
