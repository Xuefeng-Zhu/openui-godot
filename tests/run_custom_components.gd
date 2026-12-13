extends SceneTree
## Exercises registration through prompt generation, streaming and rendering.

const Library = preload("../addons/openui/lang/openui_library.gd")
const Prompt = preload("../addons/openui/llm/openui_prompt.gd")
const View = preload("../addons/openui/render/openui_view.gd")
const Context = preload("../addons/openui/render/openui_component_context.gd")

class EditorCard extends VBoxContainer:
	var caption := Label.new()
	var input := LineEdit.new()
	var submit := Button.new()
	var error := Label.new()
	var children := VBoxContainer.new()
	var context: Context
	var plan: Variant
	var prop_updates := 0

	func _init(props: Dictionary, view_context: Context) -> void:
		context = view_context
		add_child(caption)
		add_child(input)
		add_child(error)
		add_child(submit)
		add_child(children)
		submit.text = "Send"
		submit.pressed.connect(_submit)
		context.mount_children("children", children)
		input.text_changed.connect(context.bind_field("handle", "input", props.value, _apply_field, {"required": true}))
		update_openui_props(props, context)

	func update_openui_props(props: Dictionary, view_context: Context) -> void:
		prop_updates += 1
		caption.text = props.title
		plan = props.onSubmit
		view_context.bind_field("handle", "input", props.value, _apply_field, {"required": true})

	func _apply_field(value: Variant, error_message: String) -> void:
		var text := str(value) if value != null else ""
		if input.text != text:
			input.text = text
		error.text = error_message

	func _submit() -> void:
		await context.dispatch(plan)

var _passed := 0
var _builds := 0
var _parented: Label


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var library := Library.new()
	var schema := {
		"type": "object",
		"description": "Display a slot from the host inventory.",
		"properties": {
			"item": {"type": "string"},
			"quantity": {"type": "integer", "default": 1},
		},
		"required": ["item"],
	}
	_check(library.register_component("InventorySlot", schema, _build_slot) == OK, "register a component")
	for name: String in ["inventorySlot", "_Inventory"]:
		_check(library.register_component(name, schema, _build_slot) == ERR_INVALID_PARAMETER
			and not library.components.has(name) and not library.custom_builders.has(name),
			"reject uncallable component registration " + name)
		var loaded := Library.from_json(JSON.stringify({"schema": {"properties": {name: schema}}}))
		_check(name in loaded.load_error and "A-Z" in loaded.load_error and loaded.components.is_empty(),
			"reject uncallable component in a loaded LibrarySpec " + name)
	_check(library.register_component("InventorySlot", schema, _build_slot) == ERR_ALREADY_EXISTS
		and library.register_component("Stack", schema, _build_slot) == ERR_ALREADY_EXISTS
		and library.register_component("Query", schema, _build_slot) == ERR_ALREADY_EXISTS
		and library.register_component("bad-name", schema, _build_slot) == ERR_INVALID_PARAMETER
		and library.register_component("BadSchema", {"required": ["missing"]}, _build_slot) == ERR_INVALID_PARAMETER,
		"reject invalid registrations without replacing the original")

	schema.properties.quantity.default = 99
	var prompt := Prompt.generate(library)
	_check("InventorySlot(item: string, quantity?: number)" in prompt
		and "Display a slot from the host inventory." in prompt
		and "root = Stack(...)" in prompt,
		"advertise registered props in positional order alongside the bundled library")
	_check("InventorySlot(" not in Prompt.generate(Library.new()), "registration belongs to one library")

	var view := View.new()
	view.library = library
	view.pending_placeholder = View.PendingPlaceholder.SHIMMER
	view.animate = false
	root.add_child(view)
	view.push('root = Stack([slot])\nslot = InventorySlot(')
	view.flush_pending_render()
	_check(_builds == 0 and view.control_for("slot") is Panel, "reserve a placeholder while required props are missing")
	view.push('"Kit")\n')
	var frame := view.end()
	var mounted := view.control_for("slot") as Label
	_check(frame.errors.is_empty() and mounted != null and mounted.text == "Kit x1",
		"factory gets validated props and uses the registered default")

	view.runtime.apply_patch('slot = InventorySlot("Kit", 1)')
	_check(view.control_for("slot") == mounted and _builds == 1, "unchanged props retain the native Control")
	view.runtime.apply_patch('slot = InventorySlot("Kit", 3)')
	_check(view.control_for("slot") != mounted and view.control_for("slot").text == "Kit x3" and _builds == 2,
		"changed props rebuild the native Control")

	frame = view.set_response('root = InventorySlot(42)')
	_check(not frame.errors.is_empty() and view.control_for("root") == null and _builds == 2,
		"invalid required props never reach the factory")
	_check_factory_recovery(view)
	await _check_context(view)
	_check_readme_extensions()
	_check_library_setup()
	print("OpenUI custom components and extensions: %d/44 passed" % _passed)
	quit(0 if _passed == 44 else 1)


func _check_library_setup() -> void:
	var view := View.new()
	view.animate = false
	root.add_child(view)
	var changes: Array[Array] = []
	view.errors_changed.connect(func(errors: Array[Dictionary]) -> void: changes.append(errors))
	var source := 'root = TextContent("Hello")'
	for example: Array in [
		['{"schema":{"properties":[]}}', "schema.properties"],
		['{"schema":{"properties":{"Good":{},"Bad":{"required":"label"}}}}', "Bad.required"],
		['{"schema":{"functions":{"Fn":{"params":[]}}}}', "Fn.params"],
		['{"schema":{"$defs":{"Field":{"properties":{"label":true}}}}}', "Field.properties.label"],
	]:
		view.reset()
		changes.clear()
		view.library = Library.from_json(example[0])
		var failed := view.set_response(source)
		var diagnostics := failed.errors.filter(func(error: Dictionary) -> bool:
			return error.code == "library-load-error")
		_check(example[1] in view.library.load_error and view.library.components.is_empty()
			and diagnostics.size() == 1 and changes == [failed.errors],
			"reject malformed schema before registration at " + example[1])
	view.reset()
	view.reset()
	_check(changes.size() == 2 and changes.back() == [], "reset signals recovery once")
	var missing := "res://tests/fixtures/missing-library-spec.json"
	var directory := "res://tests/fixtures/"
	# The directory exists but cannot be read as a spec file.
	var directory_file := FileAccess.open(directory, FileAccess.READ)
	var directory_cause := error_string(FileAccess.get_open_error())
	for expectation: Array in [
		[missing, "Cannot read LibrarySpec %s: %s" % [missing, error_string(ERR_FILE_NOT_FOUND)]],
		[directory, "Cannot read LibrarySpec %s: %s" % [directory, directory_cause]],
		["res://project.godot", "res://project.godot: Invalid LibrarySpec JSON at line"],
	]:
		view.reset()
		changes.clear()
		view.library = Library.load_file(expectation[0])
		var frame := view.set_response(source)
		var setup_errors := frame.errors.filter(func(error: Dictionary) -> bool:
			return error.code == "library-load-error")
		_check(directory_file == null and setup_errors.size() == 1
			and setup_errors[0].message.begins_with(expectation[1]) and changes == [frame.errors],
			"LibrarySpec path and cause reach both the frame and host signal for " + expectation[0])
	view.reset()
	changes.clear()
	view.library = null
	var frame := view.set_response(source)
	var hello := view.control_for("root") as RichTextLabel
	_check(frame.errors.is_empty() and changes.is_empty() and hello != null and hello.get_parsed_text() == "Hello",
		"a clean library setup renders Hello without diagnostics")
	view.free()


func _check_readme_extensions() -> void:
	var readme := FileAccess.get_file_as_string("res://README.md")
	var section := readme.split("## Add custom functions and actions\n", true, 1)
	var snippet := GDScript.new()
	snippet.source_code = section[1].get_slice("```gdscript\n", 1).get_slice("```", 0) if section.size() == 2 else ""
	var status := snippet.reload()
	_check(status == OK and snippet.can_instantiate(), "compile the README extension example")
	if status != OK or not snippet.can_instantiate():
		return
	var host: Node = snippet.new()
	var view := View.new()
	view.animate = false
	host.add_child(view)
	root.add_child(host)
	var prompt: String = host.configure_extensions(view)
	_check(view.library.load_error.is_empty() and view.functions.has("Percent")
		and view.library.actions.has("CopyToClipboard"), "register the documented extensions")
	_check("@Percent(value: number, digits?: number) -> string" in prompt
		and '@CopyToClipboard(text: string, format?: "plain" | "markdown")' in prompt,
		"advertise both extension signatures")
	var events: Array[Dictionary] = []
	view.action.connect(func(event: Dictionary) -> void: events.append(event))
	var example := section[1].get_slice("```openui-lang\n", 1).get_slice("```", 0)
	var frame := view.set_response(example)
	var output := view.control_for("result") as RichTextLabel
	_check(frame.errors.is_empty() and output != null and output.get_parsed_text() == "35.0%",
		"run the documented percentage with default precision")
	(view.control_for("copy") as Button).pressed.emit()
	_check(events.size() == 1 and events[0].type == "CopyToClipboard"
		and events[0].params == {"text": "35.0%", "format": "plain"},
		"emit the documented clipboard event with default format")
	events.clear()
	frame = view.set_response("""
root = Stack([precise, badPercent, badCopy])
precise = TextContent(@Percent(0.7413, 2))
badPercent = TextContent("Bad ratio: " + @Percent("35"))
badCopy = Button("Copy", @CopyToClipboard(35))
""")
	var precise := view.control_for("precise") as RichTextLabel
	_check(precise != null and precise.get_parsed_text() == "74.13%" and frame.errors.any(
		func(error: Dictionary) -> bool: return error.get("statementId") == "badPercent" and error.code == "type-mismatch"),
		"accept explicit precision and diagnose invalid function arguments")
	(view.control_for("badCopy") as Button).pressed.emit()
	_check(events.is_empty() and frame.errors.any(
		func(error: Dictionary) -> bool: return error.get("statementId") == "badCopy" and error.code == "type-mismatch"),
		"reject invalid action arguments without emitting an event")
	host.free()


func _check_context(view: View) -> void:
	view.pending_placeholder = View.PendingPlaceholder.OMIT
	view.reset()
	var schema := {"type": "object", "properties": {
		"title": {"type": "string"},
		"value": {"type": "string", "x-openui-binding": true},
		"children": {"type": "array", "items": {"$ref": "#/$defs/TextContent"}},
		"onSubmit": {"$ref": "#/$defs/ActionExpression"},
	}, "required": ["title", "value", "onSubmit"]}
	_check(view.library.register_component("EditorCard", schema,
		func(props: Dictionary, context: Context) -> Control: return EditorCard.new(props, context), true) == OK,
		"register a factory with a view context")
	_check('value: $binding<string>' in Prompt.generate(view.library), "advertise custom binding")
	var events: Array[Dictionary] = []
	view.action.connect(func(event: Dictionary) -> void: events.append(event))
	view.push('root = Form("mission", Buttons([]), [card])\n$handle = ""\n'
		+ 'card = EditorCard("Before", $handle, [child], @ToAssistant("Send"))\n')
	view.flush_pending_render()
	var mounted := view.control_for("card") as EditorCard
	_check(mounted != null and view.control_for("child") == null, "mount contextual factory while streaming")
	if mounted == null:
		return
	view.push('child = TextContent("Child")\n')
	view.end()
	var child := view.control_for("child")
	_check(child != null and mounted.children.is_ancestor_of(child), "reconcile a late child into the custom container")
	mounted.submit.pressed.emit()
	_check(events.is_empty() and not mounted.error.text.is_empty(), "custom action uses scoped validation")
	mounted.input.grab_focus()
	await process_frame
	mounted.input.text = "Beacon"
	mounted.input.caret_column = 3
	mounted.input.text_changed.emit(mounted.input.text)
	_check(view.snapshot_state().values.get("$handle") == "Beacon" and mounted.error.text.is_empty(),
		"custom field writes the binding and clears its validation error")
	var previous_updates := mounted.prop_updates
	view.runtime.set_state("$irrelevant", true)
	_check(mounted.prop_updates == previous_updates, "semantically unchanged props skip the update hook")
	view.begin_edit()
	view.push('card = EditorCard("After", $handle, [child], @ToAssistant("Patch sent"))')
	view.end()
	_check(view.control_for("card") == mounted and view.control_for("child") == child
		and mounted.caption.text == "After" and mounted.input.has_focus()
		and mounted.input.text == "Beacon" and mounted.input.caret_column == 3,
		"patch preserves the custom Control, its child, focus and caret while updating props")
	mounted.submit.pressed.emit()
	_check(events.size() == 1 and events[0].humanFriendlyMessage == "Patch sent"
		and events[0].formName == "mission" and events[0].formState.mission.handle.value == "Beacon",
		"custom action dispatch uses current props and scoped field values")


func _check_factory_recovery(view: View) -> void:
	_parented = Label.new()
	root.add_child(_parented)
	view.set_response('root = Stack([slot, sibling])\nslot = InventorySlot("Kit", 3)\nsibling = TextContent("Stable")')
	var original := view.control_for("slot") as Label
	var sibling := view.control_for("sibling")
	var changes: Array[Array] = []
	view.errors_changed.connect(func(errors: Array[Dictionary]) -> void: changes.append(errors))
	var frame := view.runtime.apply_patch('slot = InventorySlot("Kit", -1)')
	var expected := {"code": "render-error", "source": "runtime", "statementId": "slot",
		"component": "InventorySlot", "message": "InventorySlot builder must return a new, unparented Control"}
	_check(frame.errors == [expected] and changes == [[expected]],
		"invalid factory result is a structured render diagnostic in the frame and signal")
	_check(view.control_for("slot") == original and original.text == "Kit x3"
		and view.control_for("sibling") == sibling and not original.is_queued_for_deletion(),
		"a bad return keeps the last good Control and its sibling mounted")
	frame = view.runtime.apply_patch('slot = InventorySlot("Kit", -2)')
	_check(frame.errors == [expected] and changes.size() == 1 and _parented.get_parent() == root
		and view.control_for("slot") == original,
		"parented Controls remain with their owner and repeat diagnostics are coalesced")
	frame = view.runtime.apply_patch('slot = InventorySlot("Kit", 4)')
	_check(frame.errors.is_empty() and changes.back().is_empty()
		and view.control_for("slot") != original and view.control_for("slot").text == "Kit x4",
		"a valid factory result replaces the previous Control and clears the diagnostic")
	var old_root := view.control_for("root")
	frame = view.runtime.apply_patch('root = InventorySlot("Kit", -3)')
	_check(frame.errors.size() == 1 and frame.errors[0].statementId == "root"
		and view.control_for("root") == old_root and view.control_for("sibling") == sibling,
		"a failed root type change retains the existing subtree")
	view.reset()
	frame = view.set_response('root = Stack([a, b, sibling])\na = InventorySlot("A", -3)\n'
		+ 'b = InventorySlot("B", -1)\nsibling = TextContent("Still here")')
	_check(frame.errors.size() == 2 and view.control_for("a") == null and view.control_for("b") == null
		and view.control_for("sibling") != null, "first-time factory failures report every branch and keep good siblings")
	_parented.queue_free()


func _build_slot(props: Dictionary) -> Variant:
	_builds += 1
	match int(props.quantity):
		-1: return Node.new()
		-2: return _parented
		-3: return null
	var label := Label.new()
	label.text = "%s x%d" % [props.item, props.quantity]
	return label


func _check(condition: bool, label: String) -> void:
	if condition:
		_passed += 1
	else:
		push_error("Failed: " + label)
