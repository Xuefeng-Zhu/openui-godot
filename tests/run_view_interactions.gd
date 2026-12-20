extends SceneTree
## Runs the level-2 fixtures through the native controls and their signals.

const Suite = preload("fixture_suite.gd")
const Library = preload("../addons/openui/lang/openui_library_spec.gd")
const View = preload("../addons/openui/render/openui_view.gd")
const Provider = preload("../addons/openui/lang/openui_tool_provider.gd")
const Source = preload("../addons/openui/lang/openui_source.gd")
const Model = preload("../addons/openui/lang/openui_model.gd")
const Item = preload("../addons/openui/render/openui_render_item.gd")
const FormPolicy = preload("../addons/openui/render/openui_form_policy.gd")

# https://www.openui.com/docs/openui-lang/queries-mutations#complete-example
const TICKETS := """
root = Stack([CardHeader("Tickets"), form, createError, tbl])
$title = ""
$priority = "medium"
tickets = Query("list_tickets", {}, {rows: []})
createResult = Mutation("create_ticket", {title: $title, priority: $priority})
form = Form("create", Buttons([submitBtn]), [titleField, priorityField])
titleField = FormControl("Title", Input("title", "Ticket title", "text", {required: true}, $title))
priorityField = FormControl("Priority", Select("priority", [SelectItem("low", "Low"), SelectItem("medium", "Medium"), SelectItem("high", "High")], null, null, $priority))
submitBtn = Button("Create", Action([@Run(createResult), @Run(tickets), @Reset($title, $priority)]), "primary")
createError = createResult.status == "error" ? Callout("error", "Could not create the ticket", createResult.error) : null
tbl = Table([Col("Title", tickets.rows.title), Col("Priority", tickets.rows.priority)])
"""

# https://www.openui.com/docs/openui-lang/reactive-state#complete-example
const DASHBOARD := """
root = Stack([header, filter, summary, chart])
header = CardHeader("Usage")
$days = "7"
filter = FormControl("Date range", Select("days", [SelectItem("7", "7 days"), SelectItem("30", "30 days")], null, null, $days))
usage = Query("get_usage", {days: $days}, {rows: []})
summary = TextContent("Showing last " + $days + " days, " + @Sum(usage.rows.events) + " events")
chart = LineChart(usage.rows.day, [Series("Events", usage.rows.events)])
"""

signal query_replied(result: Variant)
signal mutation_replied(result: Variant)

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
	signal_failures.append_array(await _check_query_and_mutation_validation())
	signal_failures.append_array(_check_rejected_custom_actions())
	signal_failures.append_array(_check_signup_and_bindings())
	signal_failures.append_array(_check_form_policy())
	for failure: String in signal_failures:
		printerr("FAIL native field signals: ", failure)
	print("OpenUI native field signals: ", "passed" if signal_failures.is_empty() else "failed")
	var tail_failures := _check_growing_state_names()
	tail_failures.append_array(_check_field_splits())
	for failure: String in tail_failures:
		printerr("FAIL growing state name: ", failure)
	print("OpenUI growing state names: ", "passed" if tail_failures.is_empty() else "failed")
	var query_failures := await _check_query_feedback()
	query_failures.append_array(_check_fresh_reads())
	query_failures.append_array(await _check_query_edit())
	for failure: String in query_failures:
		printerr("FAIL query feedback: ", failure)
	print("OpenUI native query loading, errors, retry, and edits: ", "passed" if query_failures.is_empty() else "failed")
	var mutation_failures := await _check_mutation_edit()
	for failure: String in mutation_failures:
		printerr("FAIL mutation during edit: ", failure)
	print("OpenUI native mutation during edit: ", "passed" if mutation_failures.is_empty() else "failed")
	var ticket_failures := await _check_ticket_mutation_failure()
	for failure: String in ticket_failures:
		printerr("FAIL ticket mutation feedback: ", failure)
	print("OpenUI ticket mutation feedback: ", "passed" if ticket_failures.is_empty() else "failed")
	var storage_failures := _check_storage()
	for failure: String in storage_failures:
		printerr("FAIL state and message storage: ", failure)
	print("OpenUI view state and stored messages: ", "passed" if storage_failures.is_empty() else "failed")
	var status := Suite.report("OpenUI 1.0 level 2 (native Controls)", passed, cases.size(), 12)
	quit(status if signal_failures.is_empty() and tail_failures.is_empty() and query_failures.is_empty()
		and mutation_failures.is_empty() and ticket_failures.is_empty() and storage_failures.is_empty() else 1)


func _mount() -> View:
	var view := View.new()
	view.animate = false
	view.library = _library
	view.functions = Suite.functions()
	root.add_child(view)
	return view


func _check_fresh_reads() -> Array[String]:
	var failures: Array[String] = []
	var source := 'root = TextContent("new "+q.text)\nq = Query("read", {}, {text:"default"})'
	var view := _mount_with_example_tools()
	view.library = Library.load_file()
	var reads: Array = []
	view.tools.register("read", func(args: Dictionary) -> Dictionary:
		reads.append(args)
		return {"text": "result%d" % reads.size()})
	for explicit: bool in [false, true]:
		for split: int in range(1, source.length() + 1):
			view.reset()
			reads.clear()
			view.push(source.replace("new ", "old "))
			view.end()
			if explicit:
				view.begin_response()
			view.push(source.left(split))
			if split < source.length():
				view.push(source.substr(split))
			view.flush_pending_render()
			var label := view.control_for("root") as RichTextLabel
			var stage := "fresh read explicit=%s split=%d" % [explicit, split]
			Suite.compare("new default", label.get_parsed_text(), stage + " default", failures)
			Suite.compare(1, reads.size(), stage + " waits for end", failures)
			view.end()
			Suite.compare("new result2", label.get_parsed_text(), stage + " updated", failures)
			Suite.compare(2, reads.size(), stage + " call count", failures)
	view.free()
	return failures


func _check_field_splits() -> Array[String]:
	var failures: Array[String] = []
	var view := _mount_with_example_tools()
	view.library = Library.load_file()
	var events: Array[Dictionary] = []
	view.action.connect(func(event: Dictionary) -> void: events.append(event.formState))
	var prefix := '$p = "default"\nroot = Stack([i, b])\ni = '
	var call := 'Input("name", null, null, null, $p)'
	for split: int in range(1, call.length()):
		view.reset()
		events.clear()
		view.push(prefix + call.left(split))
		view.flush_pending_render()
		var field := view.control_for("i") as LineEdit
		if field != null:
			Suite.compare(false, field.editable, "unstable input at %d" % split, failures)
			field.text_changed.emit("premature")
		view.push(call.substr(split))
		view.flush_pending_render()
		var stable := view.control_for("i") as LineEdit
		Suite.compare(true, stable.editable, "completed input enables editing", failures)
		stable.text_changed.emit("Ada")
		view.push('\nb = Button("Go", Action([@Set($p, "Bea"), @ToAssistant("Go")]))')
		view.end()
		Suite.compare(stable, view.control_for("i"), "retained input", failures)
		Suite.compare("Ada", stable.text, "draft survives finalization", failures)
		Suite.compare({}, view.runtime.form_values(), "no temporary unbound key", failures)
		(view.control_for("b") as Button).pressed.emit()
		Suite.compare([{"$p": "Bea", "name": {"value": "Bea", "componentType": "input"}}],
			events, "bound page field reflects preceding Set at %d" % split, failures)
	view.free()
	return failures


func _check_query_edit() -> Array[String]:
	var failures: Array[String] = []
	var view := _mount()
	var calls: Array[Dictionary] = []
	var results: Array[String] = []
	view.tools.register("inventory", func(args: Dictionary) -> Variant:
		calls.append(args)
		return await query_replied)
	view.set_response('root = Stack([heading, status])\nheading = Text("Before")\n'
		+ 'status = Text(inventory)\ninventory = Query("inventory", {item: "lamp"}, "Waiting")')
	view.runtime.frame_changed.connect(func(_frame: RefCounted) -> void:
		var status := view.control_for("status") as RichTextLabel
		if status != null and status.get_parsed_text() == "In stock":
			results.append(status.get_parsed_text()))
	Suite.compare(true, view.begin_edit(), "begin heading edit while query is pending", failures)
	view.push('heading = Text("After")')
	view.end()
	var heading := view.control_for("heading") as RichTextLabel
	Suite.compare("After", heading.get_parsed_text() if heading != null else null, "heading committed", failures)
	Suite.compare(true, view.runtime.query_status("inventory").get("__openui_loading"),
		"query remains pending", failures)
	Suite.compare([{"item": "lamp"}], calls, "heading edit reuses the pending query", failures)
	query_replied.emit("In stock")
	await view.runtime.wait_idle()
	Suite.compare(["In stock"], results, "query result renders once", failures)
	Suite.compare(1, calls.size(), "query invoked once", failures)
	view.tools.register("poll", func(args: Dictionary) -> String:
		calls.append(args)
		return "OK")
	view.set_response('root = Text(q)\nq = Query("poll", {}, "waiting", 60)')
	var timer: SceneTreeTimer = view.runtime._tools._queries.q.timer
	view.begin_edit()
	timer.timeout.emit()
	Suite.compare(2, calls.size(), "buffered edits suspend automatic polling", failures)
	view.cancel_edit()
	var resumed: SceneTreeTimer = view.runtime._tools._queries.q.timer
	Suite.compare(true, resumed != null and resumed != timer, "cancel reschedules the poll", failures)
	view.free()
	return failures


func _check_mutation_edit() -> Array[String]:
	var failures: Array[String] = []
	var view := _mount()
	var calls: Array[Dictionary] = []
	var successes: Array[String] = []
	var events: Array[String] = []
	view.action.connect(func(event: Dictionary) -> void: events.append(event.humanFriendlyMessage))
	view.tools.register("reserve", func(args: Dictionary) -> Variant:
		calls.append(args)
		return await mutation_replied)
	view.set_response('root = Stack([heading, button, status])\nheading = Text("Before")\n'
		+ 'button = Button("Reserve", Action([@Run(reserve), @ToAssistant("saved")]))\n'
		+ 'reserve = Mutation("reserve", {})\nstatus = Text(reserve.status)')
	view.runtime.frame_changed.connect(func(_frame: RefCounted) -> void:
		var status := view.control_for("status") as RichTextLabel
		if status != null and status.get_parsed_text() == "success":
			successes.append(status.get_parsed_text()))
	var button := view.control_for("button") as Button
	if button == null:
		failures.append("expected a native button and editable response")
		view.free()
		return failures
	button.pressed.emit()
	Suite.compare(true, view.begin_edit(), "begin edit while pending", failures)
	view.push('heading = Text("After reservation")')
	view.end()
	Suite.compare(true, 'heading = Text("After reservation")' in view.runtime.frame.source, "heading committed", failures)
	Suite.compare(button, view.control_for("button"), "button retained", failures)
	var status := view.control_for("status") as RichTextLabel
	Suite.compare("loading", status.get_parsed_text() if status != null else null, "pending status after edit", failures)
	button.pressed.emit()
	button.pressed.emit()
	Suite.compare(1, calls.size(), "one invocation while pending", failures)
	mutation_replied.emit({"reserved": 1})
	await view.runtime.wait_idle()
	Suite.compare(["success"], successes, "one successful completion", failures)
	Suite.compare(["saved"], events, "unchanged plan completes exactly once", failures)
	button.pressed.emit()
	view.begin_edit()
	view.push('button = Button("Replace", @ToAssistant("other"))')
	view.end()
	mutation_replied.emit({"reserved": 2})
	await view.runtime.wait_idle()
	Suite.compare(2, calls.size(), "second write was in flight during replacement", failures)
	Suite.compare(["saved"], events, "replaced plan cannot emit its old follow-up", failures)
	view.free()
	return failures


func _check_storage() -> Array[String]:
	var failures: Array[String] = []
	var view := _mount()
	var restored := _mount()
	var source := Source.new()
	var program := 'root = Stack([form])\nform = Form("mission", [callsign, note, send])\n' \
		+ 'callsign = Input("callsign", null, $callsign)\nnote = Input("note")\nsend = Button("Send")\n' \
		+ '$callsign = "default"\n'
	var metadata := {"context": {"route": ["mission", "edit"]},
		"attributes": {"library": "relay / café+*", "revision": "v1=ready"}}
	var snapshots: Array[Dictionary] = []
	view.state_changed.connect(func(snapshot: Dictionary) -> void: snapshots.append(snapshot))
	view.set_response(program)
	var callsign := view.control_for("callsign") as LineEdit
	var note := view.control_for("note") as LineEdit
	if callsign == null or note == null:
		failures.append("Expected both mission fields")
		view.free()
		restored.free()
		return failures
	snapshots.clear()
	callsign.text_changed.emit("Beacon")
	note.text_changed.emit("Radio checked")
	note.text_changed.emit("Radio checked")
	Suite.compare(2, snapshots.size(), "one signal per changed value", failures)
	var snapshot := view.snapshot_state()
	if not snapshots.is_empty():
		snapshots.back().values["$callsign"] = "listener mutation"
	Suite.compare("Beacon", view.snapshot_state().values.get("$callsign"), "detached signal snapshot", failures)
	var stored := view.save_message(metadata)
	var parts := source.parse_message(stored)
	Suite.compare(metadata.context, parts.context, "context", failures)
	Suite.compare(metadata.attributes, parts.attributes, "decoded attributes", failures)
	Suite.compare(true, parts.end, "completion flag", failures)
	Suite.compare(program, parts.content, "exact content including trailing newline", failures)
	Suite.compare(true, "library=relay+%2F+caf%C3%A9%2B*" in stored, "form encoding", failures)
	var frame := restored.restore_message(stored, JSON.parse_string(JSON.stringify(snapshot)))
	Suite.compare(true, frame.final, "restored final frame", failures)
	var restored_callsign := restored.control_for("callsign") as LineEdit
	var restored_note := restored.control_for("note") as LineEdit
	Suite.compare("Beacon", restored_callsign.text if restored_callsign != null else null, "restored bound field", failures)
	Suite.compare("Radio checked", restored_note.text if restored_note != null else null, "restored scoped field", failures)
	Suite.compare(stored, restored.save_message(), "stored message round trip", failures)
	if restored.begin_edit():
		restored.push('send = Button("Transmit")')
		restored.end()
		var edited := source.parse_message(restored.save_message())
		Suite.compare(true, 'send = Button("Transmit")' in edited.content, "saved edited content", failures)
		Suite.compare(metadata.attributes, edited.attributes, "edited message attributes", failures)
	else:
		failures.append("Expected completed response to accept edits")
	restored.restore_state({})
	Suite.compare(restored_callsign, restored.control_for("callsign"), "restore retains Control", failures)
	Suite.compare("default", restored_callsign.text if restored_callsign != null else null, "restored source default", failures)

	var unfinished := Source.build_message('root = Text($title)\n$title = "par', "free text", metadata.attributes)
	frame = restored.restore_message(unfinished)
	Suite.compare(false, frame.final, "restored incomplete stream", failures)
	var reopened := source.parse_message(restored.save_message())
	Suite.compare("free text", reopened.context, "raw context", failures)
	Suite.compare(metadata.attributes, reopened.attributes, "incomplete attributes", failures)
	var partial_state := restored.snapshot_state()
	restored.restore_message(unfinished, partial_state)
	restored.push('tial"')
	frame = restored.end()
	Suite.compare("partial", frame.state.get("$title"), "resumed provisional default", failures)
	Suite.compare(true, source.parse_message(restored.save_message()).end, "completed resumed stream", failures)
	var retried := source.parse_message(stored + '\r\n]]>openui:content?library=next\r\nroot = Text("new")')
	Suite.compare({"content": 'root = Text("new")', "context": null,
		"attributes": {"library": "next"}, "end": false}, retried, "last attempt wins", failures)
	view.free()
	restored.free()
	return failures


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


func _check_signup_and_bindings() -> Array[String]:
	var failures: Array[String] = []
	var events: Array = []
	var view := View.new()
	view.animate = false
	root.add_child(view)
	view.action.connect(func(event: Dictionary) -> void: events.append(event))
	var signup := """root = Stack([title, form])
title = TextContent("Sign up", "large-heavy")
form = Form("signup", actions, [nameField, emailField])
nameField = FormControl("Name", Input("name", "Your name", "text", {required: true}))
emailField = FormControl("Email", Input("email", "you@example.com", "email", {required: true, email: true}))
actions = Buttons([submitBtn, cancelBtn], "row")
submitBtn = Button("Submit", @ToAssistant("Sign me up"), "primary")
cancelBtn = Button("Cancel", @ToAssistant("Cancel sign up"), "secondary")"""
	for line: String in signup.split("\n"):
		view.push(line + "\n")
		view.flush_pending_render()
	var submit := view.control_for("submitBtn") as Button
	var cancel := view.control_for("cancelBtn") as Button
	Suite.compare(true, submit.disabled and cancel.disabled, "streamed buttons disabled", failures)
	view.end()
	submit.pressed.emit()
	Suite.compare(2, view.runtime.field_errors("signup").size(), "required fields", failures)
	cancel.pressed.emit()
	Suite.compare(true, events.size() == 1 and events[0].humanFriendlyMessage == "Cancel sign up",
		"cancel blank signup", failures)
	events.clear()
	var inputs := view.find_children("*", "LineEdit", true, false)
	if inputs.size() == 2:
		inputs[0].text_changed.emit("Ada")
		inputs[1].text_changed.emit("bad")
		submit.pressed.emit()
		Suite.compare(["email"], view.runtime.field_errors("signup").keys(), "only invalid email", failures)
		inputs[1].text_changed.emit("ada@example.org")
		submit.pressed.emit()
		var expected := {"formName": "signup", "humanFriendlyMessage": "Sign me up",
			"formState": {"signup": {"name": {"value": "Ada", "componentType": "input"},
				"email": {"value": "ada@example.org", "componentType": "input"}}}}
		Suite.compare(true, events.size() == 1 and Suite.subset(expected, events[0]), "scoped signup", failures)
	else:
		failures.append("Expected two signup fields")
	view.reset()
	events.clear()
	view.cancel_button_ids.append("leave")
	view.set_response("""root = Stack([entry,submit,fill,leave])
$q = ""
entry = Input("q",null,null,{required:true},$q = "prefix-" + $value)
submit = Button("Submit", @ToAssistant("Send"))
fill = Button("Fill", @Set($q,"filled"))
leave = Button("Leave", @ToAssistant("Go back"))""")
	(view.control_for("submit") as Button).pressed.emit()
	Suite.compare(["q"], view.runtime.field_errors().keys(), "blank binding", failures)
	(view.control_for("leave") as Button).pressed.emit()
	Suite.compare(true, events.size() == 1 and events[0].humanFriendlyMessage == "Go back",
		"host-designated cancel action", failures)
	(view.control_for("fill") as Button).pressed.emit()
	Suite.compare({}, view.runtime.field_errors(), "Set rechecks an existing error", failures)
	(view.control_for("entry") as LineEdit).text_changed.emit("Ada")
	Suite.compare("prefix-Ada", view.runtime.frame.state.get("$q"), "assignment evaluates $value", failures)
	view.free()
	return failures


func _check_query_and_mutation_validation() -> Array[String]:
	var view := _mount()
	var calls: Array[String] = []
	var failures: Array[String] = []
	for tool: String in ["lookup", "save"]:
		view.tools.register(tool, func(_args: Dictionary) -> Dictionary:
			calls.append(tool)
			return {})
	view.set_response("""
root = Stack([form])
form = Form("settings", [name, refresh, save, send, cancel, back, quit, reset])
name = Input("name", "Your name", null, { required: true })
refresh = Button("Refresh", Action([@Run(lookup)]))
save = Button("Save", Action([@Run(write)]))
send = Button("Send", @ToAssistant("Send"), "secondary")
cancel = Button("Cancel", @ToAssistant("Cancel"), "secondary")
back = Button("Back", @ToAssistant("Back"), "secondary")
quit = Button("Cancel", @ToAssistant("Cancel"))
reset = Button("Reset", @Reset($flag), "secondary")
$flag = "initial"
lookup = Query("lookup", {})
write = Mutation("save", {})
""")
	await view.runtime.wait_idle()
	var refresh := view.control_for("refresh") as Button
	var save := view.control_for("save") as Button
	var input := view.control_for("name") as LineEdit
	if refresh == null or save == null or input == null:
		failures.append("Expected Refresh, Save and a required field")
	else:
		var events: Array[String] = []
		view.action.connect(func(event: Dictionary) -> void: events.append(event.humanFriendlyMessage))
		(view.control_for("send") as Button).pressed.emit()
		Suite.compare(["Send"], events, "secondary send skips validation", failures)
		(view.control_for("cancel") as Button).pressed.emit()
		Suite.compare(["Send", "Cancel"], events, "cancel remains available", failures)
		(view.control_for("back") as Button).pressed.emit()
		Suite.compare(["Send", "Cancel", "Back"], events, "secondary back skips validation", failures)
		(view.control_for("quit") as Button).pressed.emit()
		Suite.compare(["Send", "Cancel", "Back"], events, "primary Cancel label validates", failures)
		view.runtime.set_state("$flag", "changed")
		(view.control_for("reset") as Button).pressed.emit()
		Suite.compare("initial", view.runtime.frame.state["$flag"], "reset remains available", failures)
		refresh.pressed.emit()
		await view.runtime.wait_idle()
		Suite.compare(["lookup", "lookup"], calls, "query runs with blank required name", failures)
		save.pressed.emit()
		await view.runtime.wait_idle()
		Suite.compare(["lookup", "lookup"], calls, "mutation blocks with blank required name", failures)
		input.text_changed.emit("Ada")
		save.pressed.emit()
		await view.runtime.wait_idle()
		Suite.compare(["lookup", "lookup", "save"], calls, "mutation runs with valid name", failures)
	view.free()
	return failures


func _check_form_policy() -> Array[String]:
	var failures: Array[String] = []
	var statements := {"write": {"kind": "mutation"}, "lookup": {"kind": "query"}}
	var send := Model.Action.new([Model.Step.new("ToAssistant", ["Send"])])
	var cases := [
		["Button", {}, send, [], true, "primary ToAssistant"],
		["Button", {"variant": "secondary"}, send, [], false, "secondary ToAssistant"],
		["Button", {"variant": "tertiary"}, Model.Action.new([Model.Step.new("Run", ["write"])]), [], false,
			"tertiary mutation"],
		["Button", {}, send, ["btn"], false, "exempt primary"],
		["Button", {"label": "Cancel"}, Model.Action.new([Model.Step.new("ToAssistant", ["Cancel"])]), [], true,
			"primary Cancel label"],
		["Button", {}, Model.Action.new([Model.Step.new("Run", ["write"])]), [], true, "primary mutation"],
		["Button", {}, Model.Action.new([Model.Step.new("Run", ["lookup"]), Model.Step.new("Set", ["$a", 1])]), [],
			false, "query and Set"],
		["Button", {}, Model.Action.new([Model.Step.new("Copy", [])]), [], true, "custom action"],
		["ListItem", {"variant": "secondary"}, send, [], true, "non-Button ToAssistant"],
		["Button", {}, {"type": "open_url"}, [], false, "legacy open_url"],
	]
	for entry: Array in cases:
		var item := Item.new("btn")
		item.element = Model.Element.new(entry[0], entry[1], "btn")
		Suite.compare(entry[4], FormPolicy.validates(item, entry[2], statements, entry[3]), entry[5], failures)
	return failures


func _check_rejected_custom_actions() -> Array[String]:
	var failures: Array[String] = []
	var view := View.new()
	view.animate = false
	var spec: Dictionary = Library.load_file().document
	spec.schema.actions = {"CopyToClipboard": {"params": {
		"type": "object",
		"properties": {
			"text": {"type": "string"},
			"format": {"type": "string", "enum": ["plain", "markdown"], "default": "plain"},
		},
		"required": ["text"],
	}}}
	view.library = Library.new(spec)
	root.add_child(view)
	var events: Array[Dictionary] = []
	view.action.connect(func(event: Dictionary) -> void: events.append(event))
	view.set_response("""
root = Stack([literal, invalid, dynamic, unset, composite, omitted])
$format = "invalid"
literal = Button("Copy", @CopyToClipboard(7))
invalid = Button("Copy", @CopyToClipboard("text", "invalid"))
dynamic = Button("Copy", @CopyToClipboard("text", $format))
unset = Button("Copy", @CopyToClipboard($unset))
composite = Button("Copy", Action([@CopyToClipboard(7)]))
omitted = Button("Send")
""")
	for id: String in ["literal", "invalid", "dynamic", "unset", "composite"]:
		var button := view.control_for(id) as Button
		if button == null:
			failures.append("Expected button %s to remain mounted" % id)
		else:
			button.pressed.emit()
		Suite.compare([], events, "%s rejected action emits nothing" % id, failures)
	var omitted := view.control_for("omitted") as Button
	omitted.pressed.emit()
	Suite.compare(["continue_conversation"],
		events.map(func(event: Dictionary) -> String: return event.type), "omitted action event type", failures)
	if events.size() == 1:
		Suite.compare("Send", events[0].humanFriendlyMessage, "omitted action uses label", failures)
	view.free()
	return failures


func _check_growing_state_names() -> Array[String]:
	var failures: Array[String] = []
	var heading_go := 'root = Stack([heading, go])\ngo = Button("Go")\nheading = TextContent("Hi " + $name'
	var sources := {"dashboard": DASHBOARD, "tickets": TICKETS, "heading and Go": heading_go}
	var expected_keys := {"dashboard": ["$days"], "tickets": ["$title", "$priority"], "heading and Go": ["$name"]}
	for name: String in sources:
		var batch := _mount_with_example_tools()
		batch.set_response(sources[name])
		Suite.compare(expected_keys[name], batch.snapshot_state().values.keys(), name + " batch state keys", failures)
		var streamed := _mount_with_example_tools()
		var unexpected := {}
		for character: String in sources[name]:
			var frame := streamed.push(character)
			streamed.flush_pending_render()
			for key: String in frame.state:
				if key not in expected_keys[name]:
					unexpected[key] = true
		streamed.end()
		Suite.compare([], unexpected.keys(), name + " transient state keys", failures)
		Suite.compare(batch.snapshot_state(), streamed.snapshot_state(), name + " final state", failures)
		if name == "heading and Go":
			var payloads: Array[Dictionary] = []
			for view: View in [batch, streamed]:
				view.action.connect(func(event: Dictionary) -> void: payloads.append(event))
				(view.control_for("go") as Button).pressed.emit()
			var expected := {"type": "continue_conversation", "humanFriendlyMessage": "Go", "params": {},
				"formState": {"$name": null}}
			Suite.compare([expected, expected], payloads, "batch and streamed Go events", failures)
		batch.free()
		streamed.free()

	var view := _mount_with_example_tools()
	view.push('$name = "Default"\nroot = Input("name", null, null, null, $na')
	view.flush_pending_render()
	var field := view.control_for("root") as LineEdit
	Suite.compare(false, field.editable, "partial binding waits for the identifier delimiter", failures)
	field.text_changed.emit("Too soon")
	Suite.compare({}, view.snapshot_state().values, "attempted edit does not write a partial key", failures)
	view.push("me")
	view.flush_pending_render()
	Suite.compare(false, field.editable, "full spelling at the tail can still grow", failures)
	view.push(" ")
	view.flush_pending_render()
	Suite.compare(true, field.editable, "whitespace completes the binding", failures)
	Suite.compare("Default", field.text, "completed binding reads the declared default", failures)
	field.text_changed.emit("Ada")
	view.push(")")
	view.end()
	Suite.compare({"$name": "Ada"}, view.snapshot_state().values, "confirmed binding writes only the full key", failures)
	view.free()
	return failures


func _mount_with_example_tools() -> View:
	var view := View.new()
	view.animate = false
	for tool: String in ["get_usage", "list_tickets"]:
		view.tools.register(tool, func(_args: Dictionary) -> Dictionary: return {"rows": []})
	root.add_child(view)
	return view


func _check_ticket_mutation_failure() -> Array[String]:
	var failures: Array[String] = []
	var view := View.new()
	view.animate = false
	root.add_child(view)
	var calls: Array[Dictionary] = []
	var diagnostics: Array[Dictionary] = []
	view.errors_changed.connect(func(errors: Array[Dictionary]) -> void: diagnostics.assign(errors))
	view.tools.register("list_tickets", func(args: Dictionary) -> Dictionary:
		calls.append({"tool": "list", "args": args})
		return {"rows": []})
	view.tools.register("create_ticket", func(args: Dictionary) -> Variant:
		calls.append({"tool": "create", "args": args})
		return Provider.failure("Queue full", "tool-error", "Try again later"))
	view.set_response(TICKETS)
	await view.runtime.wait_idle()
	var title := view.control_for("titleField").find_children("*", "LineEdit", true, false).front() as LineEdit
	title.text = "Draft ticket"
	title.text_changed.emit(title.text)
	view.runtime.set_state("$priority", "high")
	var submit := view.control_for("submitBtn") as Button
	submit.pressed.emit()
	await view.runtime.wait_idle()

	var callout := view.control_for("createError.0") as PanelContainer
	var description := callout.get_child(0) as RichTextLabel if callout != null else null
	Suite.compare("Could not create the ticket\nQueue full", description.get_parsed_text() if description else null,
		"published ticket Callout renders the failure message", failures)
	Suite.compare([{"tool": "list", "args": {}},
		{"tool": "create", "args": {"title": "Draft ticket", "priority": "high"}}],
		calls, "failed mutation stops before query refresh", failures)
	Suite.compare("Draft ticket", title.text, "failed mutation keeps the visible draft", failures)
	Suite.compare("high", view.snapshot_state().values.get("$priority"), "failed mutation keeps priority", failures)
	var expected := {"source": "mutation", "code": "tool-error", "message": "Queue full",
		"statementId": "createResult", "toolName": "create_ticket", "hint": "Try again later"}
	if diagnostics.size() != 1 or not Suite.subset(expected, diagnostics.front()):
		failures.append("Expected only the structured mutation diagnostic, got %s" % [diagnostics])
	view.free()
	return failures


func _check_query_feedback() -> Array[String]:
	var view := _mount()
	var calls: Array[Dictionary] = []
	var failures: Array[String] = []
	view.tools.register("lookup", func(args: Dictionary) -> Variant:
		calls.append(args)
		return await query_replied)
	view.push("""root = Stack([field, summary])
field = Input("note")
summary = Text(stock.value)
$term = "first"
stock = Query("lookup", {term: $term}, {value: "default"})
""")
	Suite.compare([], calls, "queries wait until the stream ends", failures)
	view.end()
	var field := view.control_for("field") as LineEdit
	var summary := view.control_for("summary") as RichTextLabel
	var row: View.QueryStatusRow = view._query_status_rows.get("stock")
	if row == null or field == null or summary == null:
		failures.append("Expected a status row beside the root, an input and a summary")
		query_replied.emit({})
		view.free()
		return failures
	Suite.compare("Loading stock…", row.message.text, "initial loading", failures)
	Suite.compare(false, row.retry.visible, "Retry hidden during loading", failures)
	Suite.compare("default", summary.text, "rendered default while loading", failures)
	field.text = "typed"
	field.text_changed.emit(field.text)
	query_replied.emit(Provider.failure("Relay unavailable"))
	await view.runtime.wait_idle()
	Suite.compare("stock: Relay unavailable", row.message.text, "provider error is visible", failures)
	Suite.compare(true, row.retry.visible, "Retry is visible on failure", failures)
	Suite.compare("default", summary.text, "rendered default after initial failure", failures)
	row.retry.pressed.emit()
	Suite.compare(2, calls.size(), "Retry starts a fresh invocation with the same arguments", failures)
	Suite.compare(false, view.runtime.retry_query("stock"), "duplicate retry during loading", failures)
	query_replied.emit({"value": "ready"})
	await view.runtime.wait_idle()
	Suite.compare(false, view._query_feedback.visible, "successful query clears feedback", failures)
	Suite.compare("ready", summary.text, "retry data rendered in the same label", failures)

	view.runtime.set_state("$term", "second")
	row = view._query_status_rows.get("stock")
	if row == null:
		failures.append("Expected a refetch row after state changes")
	else:
		Suite.compare("Refreshing stock…", row.message.text, "refetch feedback", failures)
	query_replied.emit(Provider.failure("Relay disconnected"))
	await view.runtime.wait_idle()
	Suite.compare("ready", summary.text, "last successful result retained during refetch failure", failures)
	Suite.compare(true, view.control_for("field") == field and field.text == "typed",
		"query feedback preserves the mounted, interactive input", failures)
	Suite.compare([{"term": "first"}, {"term": "first"}, {"term": "second"}], calls, "tool invocations", failures)
	view.reset()
	Suite.compare(null, view._query_feedback, "reset removes query feedback", failures)
	view.free()
	return failures
