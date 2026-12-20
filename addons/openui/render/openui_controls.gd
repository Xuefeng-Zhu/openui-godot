extends RefCounted
## Constructs native controls once and applies current component props on each frame.

const Sections = preload("openui_sections.gd")
const Text = preload("openui_text.gd")
const Tables = preload("openui_tables.gd")
const Chart = preload("openui_chart.gd")
const Fields = preload("openui_fields.gd")
const StackLayout = preload("openui_stack_layout.gd")
const Item = preload("openui_render_item.gd")
const Model = preload("../lang/openui_model.gd")
const Runtime = preload("../lang/openui_runtime.gd")
const Values = preload("../lang/openui_values.gd")
const Palette = preload("../theme/openui_theme.gd")

const CHARTS := ["BarChart", "LineChart", "AreaChart", "RadarChart", "HorizontalBarChart",
	"PieChart", "RadialChart", "SingleStackedBarChart", "ScatterChart"]
const STACKS := {"Stack": "children", "Card": "children", "Buttons": "buttons"}
const GAPS := ["none", "xs", "s", "m", "l", "xl", "2xl"]
const BUTTON_PADDING := {
	"extra-small": Vector2(-6, -4),
	"small": Vector2(-3, -2),
	"large": Vector2(5, 4),
}
const BUTTON_STYLES := [&"normal", &"hover", &"pressed", &"disabled"]
const LITERAL_TEXT := "#text"


## Returns the props that decide which native class is built. Later frames that
## change them need a new Control instead of an update.
static func creation_key(element: Model.Element) -> Variant:
	match element.type:
		"Separator":
			return "vertical" if element.props.get("orientation") == "vertical" else "horizontal"
	return null


## Reports whether the Control built for the item's element cannot show the next element.
static func needs_rebuild(item: Item, element: Model.Element) -> bool:
	if item.element == null:
		return false
	if item.element.type != element.type:
		return true
	return item.control != null and item.extra.get("creation_key") != creation_key(element)


static func create(item: Item, activate: Callable, edit: Callable, open_link: Callable) -> void:
	_create(item, activate, edit, open_link)
	if item.control != null:
		item.extra.creation_key = creation_key(item.element)


static func _create(item: Item, activate: Callable, edit: Callable, open_link: Callable) -> void:
	if Fields.TYPES.has(item.element.type):
		Fields.create(item, activate, edit)
		return
	var kind := item.element.type
	if kind in Text.TYPES:
		Text.create(item, open_link)
		return
	if kind in CHARTS:
		item.mount(Chart.new())
		return
	if kind in Tables.TYPES:
		Tables.create(item, activate, edit)
		return
	if Sections.handles(kind):
		Sections.create(item, activate, edit, open_link)
		return
	match kind:
		LITERAL_TEXT:
			item.mount(new_label())
		"Button", "IconButton", "FollowUpItem":
			var button := Button.new()
			button.pressed.connect(activate)
			item.mount(button)
		"Card":
			var panel := PanelContainer.new()
			item.mount(panel)
		"Stack", "Buttons":
			item.mount(VBoxContainer.new())
		"Form", "FormControl", "FollowUpBlock":
			var box := VBoxContainer.new()
			item.mount(box, box)
			if item.element.type == "FormControl":
				heading(item, box, "caption")
		"Separator":
			item.mount(VSeparator.new() if creation_key(item.element) == "vertical" else HSeparator.new())
		"ProgressBar":
			item.mount(ProgressBar.new())
		_:
			var box := VBoxContainer.new()
			item.mount(box, box)
			heading(item, box, "caption")


static func update(item: Item, runtime: Runtime, load_images: bool) -> void:
	var props := item.element.props
	var kind := item.element.type
	if Fields.TYPES.has(kind):
		Fields.update(item, runtime)
		return
	if kind in Text.TYPES:
		Text.update(item)
		return
	if kind in CHARTS:
		item.control.configure(item.element)
		return
	if kind in Tables.TYPES:
		Tables.update(item, runtime)
		return
	if Sections.handles(kind):
		Sections.update(item, runtime, load_images)
		return
	if STACKS.has(kind):
		_layout(item)
	match kind:
		LITERAL_TEXT:
			if item.control.text != props.text:
				item.control.text = props.text
		"Button", "IconButton", "FollowUpItem":
			var button := item.control as Button
			button.text = str(props.get("label", props.get("text", props.get("name", ""))))
			button.disabled = not runtime.frame.final
			button.theme_type_variation = &"OpenUIPrimary" if props.get("variant", "primary") == "primary" else &"Button"
			if kind == "IconButton":
				button.text = Text.glyph(props.get("icon"))
				button.tooltip_text = str(props.get("name", ""))
			elif kind == "FollowUpItem":
				button.theme_type_variation = &"Button"
			elif props.get("type") == "destructive":
				button.theme_type_variation = &"OpenUIDestructive"
			_size_button(item, button, BUTTON_PADDING.get(props.get("size"), Vector2.ZERO))
		"FormControl":
			_set_caption(item, str(props.get("label", "")), str(props.get("hint", "")))
		"Card":
			item.control.theme_type_variation = {"clear": &"OpenUIClear", "sunk": &"OpenUIInset"}.get(props.get("variant", ""), &"PanelContainer")
			_set_caption(item, str(props.get("title", "")))
		"ProgressBar":
			var progress := item.control as ProgressBar
			progress.max_value = maxf(1, float(props.get("max", 100)))
			progress.set_value_no_signal(float(props.get("value", 0)))
		"Stack", "Buttons", "Form", "FollowUpBlock", "Separator":
			pass
		_:
			_fallback(item)


static func _size_button(item: Item, button: Button, padding: Vector2) -> void:
	var was_sized: bool = item.extra.get("button_sized", false)
	if padding == Vector2.ZERO and not was_sized:
		return
	button.begin_bulk_theme_override()
	for state: StringName in BUTTON_STYLES:
		if was_sized:
			button.remove_theme_stylebox_override(state)
		if padding != Vector2.ZERO:
			var style := button.get_theme_stylebox(state).duplicate() as StyleBox
			for side: Side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
				var delta := padding.x if side == SIDE_LEFT or side == SIDE_RIGHT else padding.y
				style.set_content_margin(side, maxf(0, style.get_margin(side) + delta))
			button.add_theme_stylebox_override(state, style)
	button.end_bulk_theme_override()
	item.extra.button_sized = padding != Vector2.ZERO


static func children(item: Item) -> Dictionary:
	var type := item.element.type
	var props := item.element.props
	var result := {}
	match type:
		"Form":
			for slot: String in ["children", "fields", "buttons"]:
				result[slot] = elements(props.get(slot))
		"FormControl":
			result.input = elements(props.get("input"))
		"FollowUpBlock":
			result.items = elements(props.get("items"))
		_:
			if STACKS.has(type):
				var slot: String = STACKS[type]
				result[slot] = elements(props.get(slot))
			else:
				var slots := Sections.slots(item)
				for slot: String in slots:
					result[slot] = elements(slots[slot])
	return result


static func child_offset(item: Item) -> int:
	return 1 if item.extra.has("caption") else 0


static func action_for(item: Item) -> Variant:
	var plan: Variant = item.element.props.get("action")
	if plan != null:
		return plan
	if item.control is Button or item.element.type == "EditableTable":
		var props := item.element.props
		var message := str(props.get("label", props.get("text", props.get("name", ""))))
		if item.element.type == "EditableTable":
			message = "Save changes"
		return Model.Action.new([Model.Step.new("ToAssistant", [message])])
	return null


static func new_label() -> Label:
	var label := Label.new()
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label


static func heading(item: Item, parent: Control, key: String) -> Label:
	var label := new_label()
	label.visible = false
	item.extra[key] = label
	parent.add_child(label)
	return label


static func _set_caption(item: Item, title: String, subtitle: String = "") -> void:
	var label: Label = item.extra.get("caption")
	if label != null:
		label.text = "\n".join(PackedStringArray([title, subtitle])) if not subtitle.is_empty() else title
		label.visible = not label.text.is_empty()


static func _layout(item: Item) -> void:
	var props := item.element.props
	var row: bool = props.get("direction", "row" if item.element.type == "Buttons" else "column") == "row"
	var wrap: bool = props.get("wrap", false)
	var layout := ("row" if row else "column") + ("-wrap" if wrap else "")
	var explicit_alignment := item.element.type == "Stack" and (props.has("align") or props.has("justify"))
	if explicit_alignment:
		layout = "aligned"
	if item.extra.get("layout") != layout:
		if item.body != null:
			item.control.remove_child(item.body)
			item.body.queue_free()
		if explicit_alignment:
			item.body = StackLayout.new()
		elif wrap:
			item.body = HFlowContainer.new() if row else VFlowContainer.new()
		else:
			item.body = HBoxContainer.new() if row else VBoxContainer.new()
		item.control.add_child(item.body)
		item.extra.layout = layout
		item.extra.erase("caption")
		if item.element.type == "Card":
			heading(item, item.body, "caption")
	var size: String = props.get("gap", "m")
	var gap := Palette.metric(item.body, "gap_" + (size if size in GAPS else "m"), "OpenUILayout")
	if item.body is StackLayout:
		item.body.configure(row, wrap, props.get("align", "stretch"), props.get("justify", "start"), gap)
	elif item.body is FlowContainer:
		_set_gap(item.body, &"h_separation", gap)
		_set_gap(item.body, &"v_separation", gap)
	else:
		_set_gap(item.body, &"separation", gap)


static func _set_gap(body: Control, constant: StringName, gap: int) -> void:
	if not body.has_theme_constant_override(constant) or body.get_theme_constant(constant) != gap:
		body.add_theme_constant_override(constant, gap)


static func elements(value: Variant, include_text: bool = true) -> Array:
	if value is Model.Element:
		return [value]
	if include_text and (value is String or value is int or value is float or value is bool):
		return [Model.Element.new(LITERAL_TEXT, {"text": Values.string(value)}, LITERAL_TEXT)]
	var result: Array = []
	if value is Array:
		for child: Variant in value:
			result.append_array(elements(child, include_text))
	return result


static func _fallback(item: Item) -> void:
	var props := item.element.props
	var title := Values.string(props.get("title", props.get("label", props.get("category", props.get("name")))))
	var detail := Values.string(props.get("description", props.get("subtitle", props.get("value", props.get("values")))))
	if item.element.type == "Point":
		title = "(%s, %s)" % [Values.string(props.get("x")), Values.string(props.get("y"))]
	if title.is_empty() and detail.is_empty():
		title = item.element.type
	_set_caption(item, title, detail)
