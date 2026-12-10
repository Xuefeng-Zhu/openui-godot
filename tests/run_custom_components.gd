extends SceneTree
## Exercises registration through prompt generation, streaming and rendering.

const Library = preload("../addons/openui/lang/openui_library.gd")
const Prompt = preload("../addons/openui/llm/openui_prompt.gd")
const View = preload("../addons/openui/render/openui_view.gd")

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
	print("OpenUI custom components: %d/15 passed" % _passed)
	quit(0 if _passed == 15 else 1)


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
