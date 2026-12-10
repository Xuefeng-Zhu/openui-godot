extends SceneTree
## Runs the level-2 fixtures through the native controls and their signals.

const Suite = preload("fixture_suite.gd")
const Library = preload("../addons/openui/lang/openui_library_spec.gd")
const View = preload("../addons/openui/render/openui_view.gd")

var _library: Library


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var view_script: Script = View
	if not view_script.can_instantiate():
		quit(1)
		return
	_library = Library.load_file(Suite.FIXTURES.path_join("library.json"))
	var cases := Suite.cases("interactions.json")
	var passed := 0
	for case_id: String in cases:
		var failures: Array[String] = await _replay(case_id)
		if failures.is_empty():
			passed += 1
		else:
			printerr("FAIL %s\n  %s" % [case_id, "\n  ".join(failures)])
	var signal_failures: Array[String] = await _check_submit_and_select()
	for failure: String in signal_failures:
		printerr("FAIL native field signals: ", failure)
	print("OpenUI native field signals: ", "passed" if signal_failures.is_empty() else "failed")
	var status := Suite.report("OpenUI 1.0 level 2 (native Controls)", passed, cases.size(), 12)
	quit(status if signal_failures.is_empty() else 1)


func _mount() -> View:
	var view := View.new()
	view.animate = false
	view.library = _library
	view.functions = Suite.functions()
	root.add_child(view)
	return view


func _replay(case_id: String) -> Array[String]:
	var fixture: Dictionary = Suite.json(case_id, "interactions.json")
	var view := _mount()
	var calls: Array[Dictionary] = []
	var events: Array[Dictionary] = []
	var failures: Array[String] = []
	view.action.connect(func(event: Dictionary) -> void: events.append(event))
	var mounted := false
	for step: Dictionary in fixture.interactions:
		if step.has("tool"):
			var tool: String = step.tool
			var result: Variant = step.result
			view.tools.register(tool, func(args: Dictionary) -> Variant:
				var call := {"tool": tool, "args": args.duplicate(true)}
				if calls.is_empty() or calls.back() != call:
					calls.append(call)
				return result)
			continue
		if not mounted:
			view.set_response(Suite.read(case_id, "input.oui"))
			mounted = true
		var id: String = step.click if step.has("click") else step.type[0]
		var control := view.control_for(id)
		if step.has("type") and control is LineEdit:
			control.text = step.type[1]
			control.text_changed.emit(control.text)
		elif step.has("click") and control is Button:
			control.pressed.emit()
		else:
			failures.append("Unexpected control for %s: %s" % [id, control])
		await view.runtime.wait_idle()
	if not mounted:
		view.set_response(Suite.read(case_id, "input.oui"))
		await view.runtime.wait_idle()
	var expected: Dictionary = fixture.expected
	Suite.compare(expected.events.size(), events.size(), "event count", failures)
	for index: int in mini(expected.events.size(), events.size()):
		if not Suite.subset(expected.events[index], events[index]):
			failures.append("Event %d expected %s, got %s" % [index, expected.events[index], events[index]])
	for key: String in expected.get("state", {}):
		if not view.runtime.frame.state.has(key):
			failures.append("Missing state key %s" % key)
		else:
			Suite.compare(expected.state[key], view.runtime.frame.state[key], key, failures)
	if expected.has("toolCalls"):
		Suite.compare(expected.toolCalls, calls, "tool calls", failures)
	view.free()
	return failures


func _check_submit_and_select() -> Array[String]:
	var view := _mount()
	var events: Array[Dictionary] = []
	var failures: Array[String] = []
	view.action.connect(func(event: Dictionary) -> void: events.append(event))
	view.set_response("""
root = Stack([form])
form = Form("settings", [name, choice, save])
name = Input("name", "Your name", null, { required: true })
choice = Select("choice", [SelectItem("a", "A"), SelectItem("b", "B")])
save = Button("Save")
""")
	var input := view.control_for("name") as LineEdit
	var select := view.control_for("choice") as OptionButton
	if input == null or select == null:
		failures.append("Expected a LineEdit and OptionButton")
	else:
		input.text_submitted.emit(input.text)
		Suite.compare(0, events.size(), "invalid submit", failures)
		input.text = "Ada"
		input.text_changed.emit(input.text)
		select.select(2)
		select.item_selected.emit(2)
		input.text_submitted.emit(input.text)
		await view.runtime.wait_idle()
		var expected := {"formName": "settings", "formState": {"settings": {
			"name": {"value": "Ada", "componentType": "input"},
			"choice": {"value": "b", "componentType": "select"},
		}}}
		if events.size() != 1 or not Suite.subset(expected, events[0]):
			failures.append("Expected one submit with both field values, got %s" % [events])
	view.free()
	return failures
