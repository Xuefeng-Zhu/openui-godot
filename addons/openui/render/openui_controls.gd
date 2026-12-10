extends RefCounted
## Constructs native controls once and applies current component props on each frame.

const Item = preload("openui_render_item.gd")
const Model = preload("../lang/openui_model.gd")
const Runtime = preload("../lang/openui_runtime.gd")
const Values = preload("../lang/openui_values.gd")

const STACKS := {"Stack": "children", "Card": "children", "Buttons": "buttons"}
const GAPS := {"none": 0, "xs": 4, "s": 8, "m": 12, "l": 16, "xl": 24, "2xl": 32}


static func create(item: Item, activate: Callable, edit: Callable) -> void:
	match item.element.type:
		"Input":
			var input := LineEdit.new()
			input.text_changed.connect(edit)
			input.text_submitted.connect(func(_text: String) -> void: activate.call())
			item.mount(input)
		"Select":
			var select := OptionButton.new()
			select.allow_reselect = true
			select.item_selected.connect(func(index: int) -> void: edit.call(select.get_item_metadata(index)))
			item.mount(select)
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
		"Text", "TextContent", "Tag", "Label":
			item.mount(new_label())
		"Separator":
			item.mount(HSeparator.new())
		_:
			var box := VBoxContainer.new()
			item.mount(box, box)
			heading(item, box, "caption")


static func update(item: Item, runtime: Runtime, _frame_number: int) -> void:
	var props := item.element.props
	var kind := item.element.type
	if STACKS.has(kind):
		_layout(item)
	match kind:
		"Input":
			var input := item.control as LineEdit
			_field(item, runtime, "input", "")
			var text := Values.string(runtime.read_field(item.field, item.scope))
			if input.text != text:
				var caret := input.caret_column
				input.text = text
				input.caret_column = mini(caret, text.length())
			input.placeholder_text = str(props.get("placeholder", ""))
			input.secret = props.get("type") == "password"
			input.editable = props.has("name")
		"Select":
			_field(item, runtime, "select", null)
			_choices(item, runtime.read_field(item.field, item.scope))
		"Button", "IconButton", "FollowUpItem":
			var button := item.control as Button
			button.text = str(props.get("label", props.get("text", props.get("name", ""))))
			button.disabled = not runtime.frame.final
		"FormControl":
			_set_caption(item, str(props.get("label", "")), str(props.get("hint", "")))
		"Card":
			_set_caption(item, str(props.get("title", "")))
		"Text", "TextContent", "Tag", "Label":
			var label := item.control as Label
			label.text = str(props.get("text", props.get("value", "")))
			label.add_theme_font_size_override("font_size", 23 if props.get("variant") == "heading" else 16)
		"Stack", "Buttons", "Form", "FollowUpBlock", "Separator":
			pass
		_:
			_set_caption(item, str(props.get("title", props.get("label", kind))), Values.string(props.get("value")))


static func children(item: Item) -> Dictionary:
	var type := item.element.type
	var props := item.element.props
	var result := {}
	match type:
		"Form":
			for slot: String in ["children", "fields", "buttons"]:
				result[slot] = _elements(props.get(slot))
		"FormControl":
			result.input = _elements(props.get("input"))
		"FollowUpBlock":
			result.items = _elements(props.get("items"))
		_:
			if STACKS.has(type):
				var slot: String = STACKS[type]
				result[slot] = _elements(props.get(slot))
			else:
				for slot: String in props:
					result[slot] = _elements(props[slot])
	return result


static func child_offset(item: Item) -> int:
	return 1 if item.extra.has("caption") else 0


static func action_for(item: Item) -> Variant:
	var plan: Variant = item.element.props.get("action")
	if plan != null:
		return plan
	if item.control is Button:
		return Model.Action.new([Model.Step.new("ToAssistant", [item.control.text])])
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
	if item.extra.get("layout") != layout:
		if item.body != null:
			item.control.remove_child(item.body)
			item.body.queue_free()
		if wrap:
			item.body = HFlowContainer.new() if row else VFlowContainer.new()
		else:
			item.body = HBoxContainer.new() if row else VBoxContainer.new()
		item.control.add_child(item.body)
		item.extra.layout = layout
		item.extra.erase("caption")
		if item.element.type == "Card":
			heading(item, item.body, "caption")
	var gap: int = GAPS.get(props.get("gap", "m"), 12)
	if item.body is FlowContainer:
		item.body.add_theme_constant_override("h_separation", gap)
		item.body.add_theme_constant_override("v_separation", gap)
	else:
		item.body.add_theme_constant_override("separation", gap)


static func _elements(value: Variant) -> Array:
	if value is Model.Element:
		return [value]
	var result: Array = []
	if value is Array:
		for child: Variant in value:
			result.append_array(_elements(child))
	return result


static func _field(item: Item, runtime: Runtime, kind: String, fallback: Variant) -> void:
	var props := item.element.props
	item.field = Model.Field.new(str(props.get("name", "")), kind, props.get("value", fallback), props.get("rules", {}))
	var message: String = runtime.field_errors(item.scope).get(item.field.name, "")
	var error: Label = item.extra.get("error")
	if error == null and not message.is_empty():
		error = heading(item, item.shell, "error")
		error.add_theme_color_override("font_color", Color("#e56e80"))
	if error != null:
		error.text = message
		error.visible = not message.is_empty()


static func _choices(item: Item, value: Variant) -> void:
	var select := item.control as OptionButton
	var props := item.element.props
	var options: Array = [[str(props.get("placeholder", "Select…")), null]]
	for option: Variant in props.get("items", []):
		if option is Model.Element:
			options.append([str(option.props.get("label", "")), option.props.get("value")])
	if options != item.extra.get("options", []):
		select.clear()
		for option: Array in options:
			select.add_item(option[0])
			select.set_item_metadata(select.item_count - 1, option[1])
		select.set_item_disabled(0, true)
		item.extra.options = options
	var selected := 0
	for index: int in range(1, options.size()):
		if options[index][1] == value:
			selected = index
			break
	if selected != select.selected:
		select.select(selected)
