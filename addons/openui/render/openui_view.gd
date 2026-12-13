@icon("../openui_view.svg")
class_name OpenUIView
extends VBoxContainer
## Mounts OpenUI Lang responses as retained native Godot Controls.

const Runtime = preload("../lang/openui_runtime.gd")
const Provider = preload("../lang/openui_tool_provider.gd")
const Library = preload("../lang/openui_library_spec.gd")
const Model = preload("../lang/openui_model.gd")
const Schema = preload("../lang/openui_schema.gd")
const Source = preload("../lang/openui_source.gd")
const State = preload("../lang/openui_state.gd")
const Diagnostic = preload("../lang/openui_error.gd")
const Item = preload("openui_render_item.gd")
const ComponentContext = preload("openui_component_context.gd")
const Palette = preload("../theme/openui_theme.gd")
const Markdown = preload("openui_markdown.gd")
const Controls = preload("openui_controls.gd")
const Table = preload("openui_table.gd")
const LIVE_COMPONENTS := ["AccordionItem", "Callout", "Modal"]

## Receives the runtime's continue_conversation, open_url, and custom events.
signal action(event: Dictionary)
signal errors_changed(errors: Array[Dictionary])
## Receives a copy of the variable and field stores when they change.
signal state_changed(snapshot: Dictionary)

enum PendingPlaceholder { OMIT, SHIMMER }

class QueryStatusRow extends PanelContainer:
	var message := Label.new()
	var retry := Button.new()

	func _init() -> void:
		var row := HBoxContainer.new()
		message.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		retry.text = "Retry"
		row.add_child(message)
		row.add_child(retry)
		add_child(row)


## Register tool Callables here. Set library and functions before the first response.
var tools: Provider = Provider.new()
## Named buttons that cancel via a single ToAssistant step without submitting the form.
var cancel_button_ids: Array[String] = []
var library: Library
var functions: Dictionary = {}
## Disable automatic HTTP requests when previewing offline or running tests.
var load_remote_images := true
## Animate newly revealed Controls and unresolved placeholders.
@export var animate := true
## Shimmer reserves slots for pending components. With animation off, the slots are static.
## Policy changes take effect on the next stream update.
@export var pending_placeholder := PendingPlaceholder.OMIT:
	set(value):
		pending_placeholder = value
		if runtime != null:
			runtime.parser.show_pending = value == PendingPlaceholder.SHIMMER
@export var light_theme := false:
	set(value):
		light_theme = value
		if is_node_ready():
			_apply_theme()
## Optional overrides merged with the active bundled palette.
@export var custom_theme: Theme:
	set(value):
		custom_theme = value
		if is_node_ready():
			_apply_theme()

var runtime: Runtime

var _items: Dictionary = {}
var _by_id: Dictionary = {}
var _fields: Dictionary = {}
var _submitters: Dictionary = {}
var _frame_number := 0
var _draw_order: Array[Item] = []
var _previous_draw_order: Array[Item] = []
var _live_visits := 0
var _theme_revision := 0
var _last_render_options: Array = []
var _last_builders: Dictionary = {}
var _reuse_subtrees := false
var _applying := false
var _pushing := false
var _pending_frame: Model.Result
var _editing := false
var _edit_patch := ""
var _message_metadata: Dictionary = {}
var _query_feedback: VBoxContainer
var _query_status_rows: Dictionary = {}
var _render_errors: Array[Dictionary] = []
var _has_errors := false


func _ready() -> void:
	if theme == null or custom_theme != null:
		_apply_theme()
	set_process(_pending_frame != null)


func _notification(what: int) -> void:
	if what == NOTIFICATION_THEME_CHANGED:
		_theme_revision += 1


func _apply_theme() -> void:
	theme = Palette.create(light_theme)
	if custom_theme != null:
		theme.merge_with(custom_theme)
	if runtime != null and runtime.frame != null:
		_render(runtime.frame)


## Appends a streamed chunk. During an edit, returns the mounted frame unchanged.
## Otherwise, the first push after end starts a fresh response.
func push(chunk: String) -> Model.Result:
	_ensure_runtime()
	if _editing:
		_edit_patch += chunk
		return runtime.frame
	if runtime.frame == null or runtime.frame.final:
		_reset_transient_controls()
	if runtime.frame != null and runtime.frame.final:
		_message_metadata.clear()
	_pushing = true
	var frame := runtime.push(chunk)
	_pushing = false
	return frame


## Begins a fresh stream while keeping the view's stored user state.
func begin_response() -> void:
	cancel_edit()
	_ensure_runtime()
	_message_metadata.clear()
	_reset_transient_controls()
	_clear_pending_frame()
	runtime.begin_response()


## Starts buffering a patch against a completed, mounted response.
func begin_edit() -> bool:
	if runtime == null or runtime.frame == null or not runtime.frame.final or runtime.frame.root == null:
		return false
	runtime.set_polling_paused(true)
	_editing = true
	_edit_patch = ""
	return true


## Discards a pending edit and leaves the mounted response active.
func cancel_edit() -> void:
	if not _editing:
		return
	_editing = false
	_edit_patch = ""
	runtime.set_polling_paused(false)


## Finalizes a response or merges a buffered edit, then enables tools.
func end() -> Model.Result:
	_ensure_runtime()
	if _editing:
		var patch := _edit_patch
		cancel_edit()
		var before := runtime.frame
		var message := _message_parts(before.source)
		if runtime.apply_patch(patch) == before:
			return before
		_message_metadata = {"context": message.context, "attributes": message.attributes}
		return runtime.start()
	return runtime.end()


## Mounts a complete response and starts its tools. User state persists until reset.
func set_response(source: String) -> Model.Result:
	cancel_edit()
	_ensure_runtime()
	_message_metadata.clear()
	_reset_transient_controls()
	runtime.load_source(source)
	return runtime.start()


## Clears the current tree, user state, and running tools.
func reset() -> void:
	var had_state := runtime != null and snapshot_state() != State.new().snapshot()
	_clear_response()
	if _has_errors:
		_on_errors_changed([])
	if had_state:
		state_changed.emit(snapshot_state())


func _clear_response() -> void:
	cancel_edit()
	_message_metadata.clear()
	_clear_pending_frame()
	_detach_runtime()
	for item: Item in _items.values():
		_remove(item)
	_items.clear()
	_draw_order.clear()
	_previous_draw_order.clear()
	_by_id.clear()
	_fields.clear()
	_submitters.clear()
	if _query_feedback != null:
		remove_child(_query_feedback)
		_query_feedback.queue_free()
		_query_feedback = null
	_query_status_rows.clear()


## Copies the current response's variables and scoped fields for storage.
func snapshot_state() -> Dictionary:
	return runtime.snapshot_state() if runtime != null else State.new().snapshot()


## Restores a snapshot and updates mounted Controls in place.
func restore_state(snapshot: Dictionary) -> Model.Result:
	_ensure_runtime()
	return runtime.restore_state(snapshot)


## Stores the displayed source and stream completion flag. Optional metadata
## keys context and attributes override any metadata read from the response.
func save_message(metadata: Dictionary = {}) -> String:
	var frame := runtime.frame if runtime != null else null
	var message := _message_parts(frame.source if frame != null else "")
	return Source.build_message(message.content, metadata.get("context", message.context),
		metadata.get("attributes", message.attributes), frame != null and frame.final)


## Restores a saved response with the host's configured library and tools.
## Incomplete messages can accept more push() calls before end().
func restore_message(stored: String, snapshot: Dictionary = {}) -> Model.Result:
	var message := Source.new().parse_message(stored)
	reset()
	restore_state(snapshot)
	if message.end:
		return set_response(stored)
	_message_metadata = {"context": message.context, "attributes": message.attributes}
	return push(message.content)


func _message_parts(source: String) -> Dictionary:
	var parts := Source.new().parse_message(source)
	if not _message_metadata.is_empty() and parts.context == null and parts.attributes.is_empty() and not parts.end:
		parts.merge(_message_metadata, true)
	return parts


## Returns the primary native Control for the first occurrence of a statement.
func control_for(statement_id: String) -> Control:
	var item: Item = _by_id.get(statement_id)
	if item == null:
		return null
	if is_instance_valid(item.control) and item.control.visible:
		return item.control
	return item.placeholder if item.placeholder.visible else null


func _ensure_runtime() -> void:
	if runtime != null:
		return
	runtime = Runtime.new(library, tools, functions)
	runtime.parser.show_pending = pending_placeholder == PendingPlaceholder.SHIMMER
	runtime.frame_changed.connect(_on_frame_changed)
	runtime.action_emitted.connect(action.emit)
	runtime.errors_changed.connect(_on_errors_changed)
	runtime.state_changed.connect(state_changed.emit)


func _on_errors_changed(errors: Array[Dictionary]) -> void:
	_has_errors = not errors.is_empty()
	errors_changed.emit(errors)


func _exit_tree() -> void:
	_clear_response()


func _detach_runtime() -> void:
	if runtime == null:
		return
	runtime.frame_changed.disconnect(_on_frame_changed)
	runtime.action_emitted.disconnect(action.emit)
	runtime.errors_changed.disconnect(_on_errors_changed)
	runtime.state_changed.disconnect(state_changed.emit)
	runtime.stop()
	runtime = null


func _on_frame_changed(frame: Model.Result) -> void:
	if _pushing:
		_pending_frame = frame
		set_process(true)
	else:
		_clear_pending_frame()
		_render(frame)


func _process(_delta: float) -> void:
	flush_pending_render()


## Mounts the latest partial frame without finalizing the response or starting its tools.
func flush_pending_render() -> void:
	if _pending_frame != null:
		var frame := _pending_frame
		_clear_pending_frame()
		_render(frame)


func _clear_pending_frame() -> void:
	_pending_frame = null
	set_process(false)


func _render(frame: Model.Result) -> void:
	_applying = true
	_frame_number += 1
	var options := [_theme_revision, frame.final, animate, load_remote_images]
	var builders := runtime.parser.library.custom_builders
	_reuse_subtrees = options == _last_render_options and builders == _last_builders
	if builders != _last_builders:
		_last_builders = builders.duplicate()
	_last_render_options = options
	_previous_draw_order = _draw_order
	_draw_order = []
	_live_visits = 0
	_render_errors.clear()
	_by_id.clear()
	_fields.clear()
	_submitters.clear()
	if frame.root != null:
		_visit(frame.root, "root", self, "", 0)
	elif not frame.final and pending_placeholder == PendingPlaceholder.SHIMMER:
		_visit(Model.Element.new("", {}, "root", true), "root", self, "", 0)
	for key: String in _items.keys():
		var item: Item = _items[key]
		if item.seen != _frame_number:
			_remove(item)
			_items.erase(key)
	_previous_draw_order = []
	_update_query_feedback()
	_applying = false
	runtime.report_render_errors(_render_errors)


func _update_query_feedback() -> void:
	var statuses := runtime.active_query_statuses()
	if _query_feedback == null:
		if statuses.is_empty():
			return
		_query_feedback = VBoxContainer.new()
		add_child(_query_feedback)
	for name: String in _query_status_rows.keys():
		if not statuses.has(name):
			var row: QueryStatusRow = _query_status_rows[name]
			_query_feedback.remove_child(row)
			row.queue_free()
			_query_status_rows.erase(name)
	for name: String in statuses:
		var row: QueryStatusRow = _query_status_rows.get(name)
		if row == null:
			row = QueryStatusRow.new()
			row.retry.pressed.connect(func() -> void: runtime.retry_query(name))
			_query_feedback.add_child(row)
			_query_status_rows[name] = row
		var status: Dictionary = statuses[name]
		var failed: bool = not status.__openui_errors.is_empty()
		row.theme_type_variation = &"OpenUIError" if failed else &"OpenUIInfo"
		row.retry.visible = failed
		if failed:
			row.message.text = "%s: %s" % [name, status.__openui_errors[0].message]
		else:
			row.message.text = ("Refreshing %s…" if status.__openui_refetching else "Loading %s…") % name
	_query_feedback.visible = not statuses.is_empty()


func _visit(element: Model.Element, key: String, parent: Control, scope: String, index: int) -> void:
	var item: Item = _items.get(key)
	if item == null:
		item = Item.new(element.statement_id)
		_items[key] = item
	var previous_index := item.draw_index
	var previous_span := item.reusable_span
	var same_parent := item.shell.get_parent() == parent
	_record_visit(item, element)
	if not same_parent:
		if item.shell.get_parent() == null:
			parent.add_child(item.shell)
		else:
			item.shell.reparent(parent, false)
	var position := mini(index, parent.get_child_count() - 1)
	if item.shell.get_index() != position:
		parent.move_child(item.shell, position)
	var element_scope := str(element.props.get("name", "")) if element.type == "Form" else scope
	if _reuse_subtrees and previous_span > 0 and same_parent and item.scope == element_scope \
			and (is_same(element, item.element) or Schema.json_equal(element, item.element)):
		# Preserve preorder for lookups and form submitters while reusing the mounted branch.
		_replay_submitter(item)
		for child_index: int in range(previous_index + 1, previous_index + previous_span):
			var child := _previous_draw_order[child_index]
			_record_visit(child, child.element)
			_replay_submitter(child)
		if parent is TabContainer:
			parent.set_tab_title(index, str(element.props.get("trigger", "…")))
		return
	item.reusable_span = 0
	item.submitter_key = ""
	var live_visits := _live_visits
	var builders := runtime.parser.library.custom_builders
	var previous := item.control
	if builders.has(element.type) and element.pending and is_instance_valid(previous):
		element = item.element
	var custom := builders.has(element.type)
	if custom and not element.pending:
		if not _update_custom(item, element, builders[element.type], key):
			_live_visits += 1
			if not is_instance_valid(previous):
				item.placeholder.hide()
				item.shell.hide()
				return
			element = item.element
			custom = builders.has(element.type)
	elif item.element != null and (item.element.type != element.type or (
			element.type == "Separator" and (item.control is VSeparator) != (element.props.get("orientation") == "vertical"))):
		item.clear()
	item.element = element
	item.scope = str(element.props.get("name", "")) if element.type == "Form" else scope
	if element.type == "Button" and not item.scope.is_empty() and element.props.get("variant", "primary") == "primary":
		item.submitter_key = key
		_replay_submitter(item)
	if element.pending or element.type.is_empty():
		item.update_placeholder(animate, theme if theme != null else Palette.create(light_theme))
	if element.type.is_empty() or (custom and element.pending):
		_live_visits += 1
		if not parent is TabContainer:
			item.shell.show()
		item.placeholder.show()
		if item.control != null:
			item.control.hide()
		if parent is TabContainer:
			parent.set_tab_title(index, "…")
		return
	var reveal := item.control != previous or item.control == null or (not item.control.visible and not element.pending)
	if not custom:
		if item.control == null:
			Controls.create(item, _activate.bind(key), _edit.bind(key), _open_link.bind(key))
			if item.control is Table:
				item.control.page_changed.connect(_refresh_table_page)
		Controls.update(item, runtime, load_remote_images)
	item.placeholder.visible = element.pending
	item.control.visible = not element.pending or item.body != null
	if animate and reveal and item.control.visible and not _revealing_ancestor(parent):
		item.reveal()
	if item.field != null:
		_register_field(item.field, item.scope)
	# These components have runtime or native state beyond their evaluated props.
	if custom or item.field != null or item.control is Table or element.pending or element.type in LIVE_COMPONENTS:
		_live_visits += 1
	if element.type == "Modal":
		item.control.backdrop.theme = theme
	if custom and item.context != null:
		_update_custom_context(item, key)
	elif not custom and item.control is Table:
		_table_children(item, key)
	elif item.body != null:
		_children(item, key)
	if element.type == "Callout":
		_update_callout(item, key)
	elif element.type == "Modal":
		var open: Variant = runtime.read(element.props.get("open"))
		var requested: bool = open if open is bool else (open is String and open == "true")
		if not requested:
			item.extra.erase("dismissed")
		item.control.configure(str(element.props.get("title", "")), str(element.props.get("size", "md")),
			requested and not item.extra.get("dismissed", false))
	# Showing a hidden page selects it and steals focus from the active tab.
	if parent is TabContainer:
		parent.set_tab_title(index, str(element.props.get("trigger", "…")))
	elif element.type != "Callout":
		item.shell.show()
	if _live_visits == live_visits:
		item.reusable_span = _draw_order.size() - item.draw_index


func _record_visit(item: Item, element: Model.Element) -> void:
	item.seen = _frame_number
	item.draw_index = _draw_order.size()
	_draw_order.append(item)
	if element.type != Controls.LITERAL_TEXT and not _by_id.has(element.statement_id):
		_by_id[element.statement_id] = item


func _replay_submitter(item: Item) -> void:
	if not item.submitter_key.is_empty() and not _submitters.has(item.scope):
		_submitters[item.scope] = item.submitter_key


func _update_custom(item: Item, element: Model.Element, builder: Callable, key: String) -> bool:
	var props := element.props
	if is_instance_valid(item.control) and item.element.type == element.type:
		if Schema.json_equal(item.extra.get("custom_props"), props):
			return true
		if item.control.has_method(&"update_openui_props"):
			item.control.call(&"update_openui_props", props.duplicate(true), item.context)
			item.extra.custom_props = props.duplicate(true)
			return true
	var context: ComponentContext
	var node: Variant
	if builder.is_valid():
		if runtime.parser.library.contextual_builders.has(element.type):
			context = _create_component_context(key)
			node = builder.call(props.duplicate(true), context)
		else:
			node = builder.call(props.duplicate(true))
	if typeof(node) == TYPE_OBJECT and is_instance_valid(node) and node is Node \
			and node.get_parent() == null and not node.is_queued_for_deletion():
		if node is Control:
			item.clear()
			item.mount(node)
			if context == null and node.has_method(&"update_openui_props"):
				context = _create_component_context(key)
			item.context = context
			item.extra.custom_props = props.duplicate(true)
			return true
		node.free()
	_render_errors.append(Diagnostic.make("runtime", Diagnostic.RENDER_ERROR,
		"%s builder must return a new, unparented Control" % element.type, element.statement_id, element.type))
	return false


func _create_component_context(key: String) -> ComponentContext:
	return ComponentContext.new(_custom_dispatch.bind(key), _custom_write_field.bind(key))


func _update_custom_context(item: Item, key: String) -> void:
	for binding: Dictionary in item.context._fields.values():
		var field: Model.Field = binding.field
		_register_field(field, item.scope)
		var apply_value: Callable = binding.apply_value
		if apply_value.is_valid():
			var error: String = runtime.field_errors(item.scope).get(field.name, "")
			apply_value.call(runtime.read_field(field, item.scope), error)
	for slot: String in item.context._children:
		var mount: Dictionary = item.context._children[slot]
		if not is_instance_valid(mount.parent):
			continue
		var parent: Control = mount.parent
		if parent == item.control or item.control.is_ancestor_of(parent):
			var offset := mini(mount.first_index, parent.get_child_count())
			_mount_children(Controls.elements(item.element.props.get(slot)), key, slot, parent, item.scope, offset)


func _register_field(field: Model.Field, scope: String) -> void:
	if not _fields.has(scope):
		_fields[scope] = []
	_fields[scope].append(field)


func _custom_dispatch(context: ComponentContext, plan: Variant, validate: bool, key: String) -> bool:
	var item: Item = _items.get(key)
	if _applying or runtime == null or item == null or item.context != context:
		return false
	return await runtime.dispatch(plan, item.scope, _fields.get(item.scope, []), validate)


func _custom_write_field(context: ComponentContext, field: Model.Field, value: Variant, key: String) -> void:
	var item: Item = _items.get(key)
	if not _applying and runtime != null and item != null and item.context == context:
		runtime.write_field(field, value, item.scope)


static func _revealing_ancestor(parent: Node) -> bool:
	while parent != null:
		if parent is Item.Shell and parent.reveal_target != null:
			return true
		parent = parent.get_parent()
	return false


func _refresh_table_page() -> void:
	_render(runtime.frame)


func _table_children(item: Item, key: String) -> void:
	var table := item.control as Table
	for cell: int in table.data.size():
		var elements := Controls.elements(table.data[cell], false)
		if elements.is_empty():
			continue
		var parent := table.cell_body(cell)
		parent.get_child(0).hide()
		@warning_ignore("integer_division")
		var row := table.first_row + cell / table.grid.columns
		var column := cell % table.grid.columns
		for index: int in elements.size():
			var element: Model.Element = elements[index]
			var child_key := "%s/cell:%d:%d:%s:%d" % [key, row, column, element.statement_id, index]
			_visit(element, child_key, parent, item.scope, index + 1)


func _children(item: Item, key: String) -> void:
	var children := Controls.children(item)
	var index := Controls.child_offset(item)
	for slot: String in children:
		index = _mount_children(children[slot], key, slot, item.body, item.scope, index)


func _mount_children(elements: Array, key: String, slot: String, parent: Control, scope: String, index: int) -> int:
	var counts := {}
	for child: Model.Element in elements:
		var occurrence: int = counts.get(child.statement_id, 0)
		counts[child.statement_id] = occurrence + 1
		var id := JSON.stringify([slot, child.statement_id])
		var child_key := "%s/%s:%d" % [key, id, occurrence]
		_visit(child, child_key, parent, scope, index)
		if child.type in Controls.Sections.CARDS and _items[key].element.type in Controls.Sections.BLOCKS:
			var block: Item = _items[key]
			Controls.Sections.configure_card(_items[child_key], index, block.element.props.has("action"),
				runtime.frame.final, _activate_card.bind(key, child_key))
		index += 1
	return index


func _activate_card(key: String, child_key: String) -> void:
	if _applying or not _items.has(key) or not _items.has(child_key) or not runtime.frame.final:
		return
	var block: Item = _items[key]
	var plan: Variant = Controls.Sections.card_action(_items[child_key], Controls.action_for(block))
	if plan != null:
		await runtime.dispatch(plan, block.scope, _fields.get(block.scope, []), _validates(block, plan),
			block.element.statement_id)


func _activate(key: String) -> void:
	if _applying or not _items.has(key):
		return
	var item: Item = _items[key]
	if item.element.type == "Input" and _submitters.has(item.scope):
		item = _items[_submitters[item.scope]]
	var plan: Variant = Controls.action_for(item)
	if plan != null:
		var validates := _validates(item, plan)
		await runtime.dispatch(plan, item.scope, _fields.get(item.scope, []), validates, item.element.statement_id)


func _validates(item: Item, plan: Variant) -> bool:
	if plan is Model.Action:
		if item.element.type == "Button" and plan.steps.size() == 1 and plan.steps[0].name == "ToAssistant":
			var message: String = plan.steps[0].args[0]
			if item.element.statement_id in cancel_button_ids or (item.element.props.get("label") == "Cancel"
					and (message == "Cancel" or message.begins_with("Cancel "))):
				return false
		for step: Model.Step in plan.steps:
			if step.name == "Run":
				var target: Dictionary = runtime.frame.statements.get(step.args[0], {})
				if target.get("kind") == "mutation":
					return true
			elif step.name not in ["Set", "Reset", "OpenUrl"]:
				return true
		return false
	return not plan is Dictionary or plan.get("type") not in ["open_url", "cancel"]


func _edit(value: Variant, key: String) -> void:
	if _applying or not _items.has(key):
		return
	var item: Item = _items[key]
	if item.field != null:
		if item.extra.get("field_pending", false):
			return
		runtime.write_field(item.field, value, item.scope)
	elif item.element.type == "Modal":
		var binding: Variant = item.element.props.get("open")
		if binding is Model.Binding:
			if not binding.pending:
				runtime.set_state(binding.name, value)
		else:
			item.extra.dismissed = true
			item.control.set_open(false)


func _update_callout(item: Item, key: String) -> void:
	var binding: Variant = item.element.props.get("visible", true)
	var value: Variant = runtime.read(binding)
	var timer: Timer = item.extra.get("dismiss_timer")
	if binding is Model.Binding:
		item.shell.visible = value if value is bool else (value is String and value == "true")
		if item.shell.visible:
			if timer == null:
				timer = Timer.new()
				timer.one_shot = true
				item.control.add_child(timer)
				timer.timeout.connect(_dismiss_callout.bind(key))
				item.extra.dismiss_timer = timer
			if timer.is_stopped() or item.extra.get("dismiss_binding") != binding.name:
				item.extra.dismiss_binding = binding.name
				timer.start(3.0)
			return
	else:
		item.shell.visible = bool(value)
	if timer != null:
		timer.stop()


func _dismiss_callout(key: String) -> void:
	var item: Item = _items.get(key)
	if item != null:
		runtime.set_state(item.extra.dismiss_binding, false)


func _reset_transient_controls() -> void:
	for item: Item in _items.values():
		item.extra.erase("dismissed")
		var timer: Timer = item.extra.get("dismiss_timer")
		if timer != null:
			timer.stop()


func _open_link(meta: Variant, key: String) -> void:
	if _applying or not _items.has(key) or not meta is String or not Markdown.safe_link(meta):
		return
	var item: Item = _items[key]
	var plan := Model.Action.new([Model.Step.new("OpenUrl", [meta])])
	await runtime.dispatch(plan, item.scope, _fields.get(item.scope, []), false)


static func _remove(item: Item) -> void:
	if item.shell.get_parent() != null:
		item.shell.get_parent().remove_child(item.shell)
	item.shell.queue_free()
