extends SceneTree

const Suite = preload("fixture_suite.gd")
const Library = preload("../addons/openui/lang/openui_library_spec.gd")
const Model = preload("../addons/openui/lang/openui_model.gd")
const Runtime = preload("../addons/openui/lang/openui_runtime.gd")
const Tools = preload("../addons/openui/lang/openui_tool_provider.gd")

var library: Library


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	library = Library.load_file(Suite.FIXTURES.path_join("library.json"))
	var cases := Suite.cases("interactions.json")
	var passed := 0
	for case_id: String in cases:
		var failures: Array[String] = await _replay(case_id)
		if failures.is_empty():
			passed += 1
		else:
			printerr("FAIL %s\n  %s" % [case_id, "\n  ".join(failures)])
	quit(Suite.report("OpenUI 1.0 level 2 (headless)", passed, cases.size(), 12))


func _replay(case_id: String) -> Array[String]:
	var fixture: Dictionary = Suite.json(case_id, "interactions.json")
	var tools := Tools.new()
	var runtime := Runtime.new(library, tools, Suite.functions())
	var calls: Array[Dictionary] = []
	var events: Array[Dictionary] = []
	var failures: Array[String] = []
	runtime.action_emitted.connect(func(event: Dictionary) -> void: events.append(event))
	runtime.load_source(Suite.read(case_id, "input.oui"))
	var mounted := false
	for step: Dictionary in fixture.interactions:
		if step.has("tool"):
			var tool: String = step.tool
			var result: Variant = step.result
			tools.register(tool, func(args: Dictionary) -> Variant:
				var call := {"tool": tool, "args": args.duplicate(true)}
				if calls.is_empty() or calls.back() != call:
					calls.append(call)
				return result)
			continue
		if not mounted:
			runtime.start()
			mounted = true
		var statement_id: String = step.click if step.has("click") else step.type[0]
		var target := _locate(runtime.frame.root, statement_id)
		if target.is_empty():
			failures.append("Could not find %s" % statement_id)
			continue
		var element: Model.Element = target.element
		var scope: String = target.scope
		if step.has("type") and element.type == "Input":
			runtime.write_field(_field(element), step.type[1], scope)
		elif step.has("click") and element.type == "Button":
			var action: Variant = element.props.get("action")
			if action == null:
				action = Model.Action.new([Model.Step.new("ToAssistant", [element.props.get("label", "")])])
			await runtime.dispatch(action, scope, _fields(runtime.frame.root, scope))
		else:
			failures.append("Wrong component for %s: %s" % [statement_id, element.type])
	if not mounted:
		runtime.start()
	var expected: Dictionary = fixture.expected
	Suite.compare(expected.events.size(), events.size(), "event count", failures)
	for index: int in mini(expected.events.size(), events.size()):
		if not Suite.subset(expected.events[index], events[index]):
			failures.append("Event %d expected %s, got %s" % [index, expected.events[index], events[index]])
	for key: String in expected.get("state", {}):
		if not runtime.frame.state.has(key):
			failures.append("Missing state key %s" % key)
		else:
			Suite.compare(expected.state[key], runtime.frame.state[key], key, failures)
	if expected.has("toolCalls"):
		Suite.compare(expected.toolCalls, calls, "tool calls", failures)
	runtime.stop()
	return failures


func _locate(value: Variant, id: String, scope: String = "") -> Dictionary:
	if value is Model.Element:
		var next_scope := str(value.props.get("name", "")) if value.type == "Form" else scope
		if value.statement_id == id:
			return {"element": value, "scope": next_scope}
		return _locate(value.props, id, next_scope)
	if value is Dictionary or value is Array:
		var values: Array = value.values() if value is Dictionary else value
		for child: Variant in values:
			var found := _locate(child, id, scope)
			if not found.is_empty():
				return found
	return {}


func _fields(value: Variant, target_scope: String, scope: String = "") -> Array[Model.Field]:
	var fields: Array[Model.Field] = []
	if value is Model.Element:
		var next_scope := str(value.props.get("name", "")) if value.type == "Form" else scope
		if value.type == "Input" and next_scope == target_scope:
			fields.append(_field(value))
		fields.append_array(_fields(value.props, target_scope, next_scope))
	elif value is Dictionary or value is Array:
		var values: Array = value.values() if value is Dictionary else value
		for child: Variant in values:
			fields.append_array(_fields(child, target_scope, scope))
	return fields


func _field(element: Model.Element) -> Model.Field:
	return Model.Field.new(element.props.get("name", ""), "input",
		element.props.get("value"), element.props.get("rules", {}))
