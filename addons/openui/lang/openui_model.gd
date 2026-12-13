class_name OpenUIModel
extends RefCounted
## Data shared by the parser, runtime, serializer, and renderer adapters.

const OMIT := &"openui:omitted"

class Element:
	## statement_id is stable across chunks. Inline calls append a local ordinal.
	var type: String
	var props: Dictionary
	var statement_id: String
	var named: bool
	var pending := false

	func _init(component_type: String, values: Dictionary, id: String = "", is_named: bool = false) -> void:
		type = component_type
		props = values
		statement_id = id
		named = is_named


class Binding:
	var name: String
	var pending: bool
	var transform: Deferred

	func _init(variable: String, is_pending: bool = false) -> void:
		name = variable
		pending = is_pending


class Deferred:
	var expression: Dictionary
	var locals: Dictionary
	var statement_id: String
	var statements: Dictionary

	func _init(ast: Dictionary, scope: Dictionary, id: String, program: Dictionary = {}) -> void:
		expression = ast
		locals = scope
		statement_id = id
		statements = program

class FunctionFailure:
	## Host functions can return this to report a failure through the runtime.
	var message: String

	func _init(detail: String) -> void:
		message = detail


class Step:
	var name: String
	var args: Array
	var params: Dictionary

	func _init(action_name: String, arguments: Array, named_params: Dictionary = {}) -> void:
		name = action_name
		args = arguments
		params = named_params


class Action:
	var steps: Array

	func _init(actions: Array) -> void:
		steps = actions


class Field:
	var name: String
	var component_type: String
	var value: Variant
	var rules: Dictionary

	func _init(field_name: String, type: String, initial: Variant = null, validation: Dictionary = {}) -> void:
		name = field_name
		component_type = type
		value = initial
		rules = validation


class Result:
	## Treat collections on a published result as read-only snapshots.
	var root: Element
	var entry := ""
	var errors: Array[Dictionary] = []
	var unresolved: Array[String] = []
	var orphans: Array[String] = []
	var incomplete := false
	var final := false
	var state: Dictionary = {}
	var defaults: Dictionary = {}
	var statements: Dictionary = {}
	var source := ""
	var provisional := ""
	var query_dependencies: Dictionary = {}
	var query_order: Array[String] = []
	var query_state_reads: Dictionary = {}
	var cyclic_queries: Dictionary = {}
	var parser_errors: Array[Dictionary] = []
	var _resolve_deferred: Callable

	func summary() -> Dictionary:
		## Converts the frame to the canonical shape used in the OpenUI fixtures.
		return {"root": summarize_value(root, _resolve_deferred), "errors": errors,
			"unresolved": unresolved, "orphans": orphans, "incomplete": incomplete,
			"state": summarize_value(state, _resolve_deferred), "statements": statements.keys()}


	static func summarize_value(value: Variant, resolve_deferred: Callable, depth: int = 0) -> Variant:
		if depth >= 128 or (value is StringName and value == OMIT):
			return null
		if value is Deferred:
			if not resolve_deferred.is_valid():
				return null
			return summarize_value(resolve_deferred.call(value), resolve_deferred, depth + 1)
		if value is Binding:
			return {"$binding": value.name}
		if value is Element:
			var props := {}
			for key: String in value.props:
				var prop: Variant = value.props[key]
				if prop != null and not (prop is StringName and prop == OMIT):
					props[key] = summarize_value(prop, resolve_deferred, depth + 1)
			return {"type": value.type, "props": props}
		if value is Action:
			var steps: Array[Dictionary] = []
			for step: Step in value.steps:
				steps.append({"action": step.name, "args": summarize_value(step.args, resolve_deferred, depth + 1)})
			return {"actions": steps}
		if value is Array:
			var items: Array = []
			for item: Variant in value:
				items.append(summarize_value(item, resolve_deferred, depth + 1))
			return items
		if value is Dictionary:
			var result := {}
			for key: Variant in value:
				result[key] = summarize_value(value[key], resolve_deferred, depth + 1)
			return result
		return value


static func omitted(value: Variant) -> bool:
	return value is StringName and value == OMIT
