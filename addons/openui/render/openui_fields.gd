extends RefCounted
## Connects Godot input signals to the runtime's scoped field store.

const Calendar = preload("openui_calendar.gd")
const Item = preload("openui_render_item.gd")
const Model = preload("../lang/openui_model.gd")
const Runtime = preload("../lang/openui_runtime.gd")
const Values = preload("../lang/openui_values.gd")
const Palette = preload("../theme/openui_theme.gd")

const TYPES := {
	"Input": "input", "Select": "select", "TextArea": "textarea", "DatePicker": "DatePicker",
	"Slider": "Slider", "CheckBoxGroup": "CheckBoxGroup", "SwitchGroup": "SwitchGroup",
	"RadioGroup": "RadioGroup", "Chips": "Chips", "OptionCards": "OptionCards",
}


static func create(item: Item, activate: Callable, edit: Callable) -> void:
	item.extra.edit = edit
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
		"TextArea":
			var area := TextEdit.new()
			area.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
			area.text_changed.connect(func() -> void: edit.call(area.text))
			item.mount(area)
		"Slider":
			item.mount(VBoxContainer.new())
		"DatePicker":
			var dates := HBoxContainer.new()
			for key: String in ["from", "to"]:
				var calendar := Calendar.new()
				dates.add_child(calendar)
				calendar.date_changed.connect(_date_changed.bind(dates, key, edit))
			item.mount(dates)
		"Chips":
			item.mount(HFlowContainer.new())
		"OptionCards":
			var grid := GridContainer.new()
			grid.columns = 2
			item.mount(grid)
		_:
			item.mount(VBoxContainer.new())


static func update(item: Item, runtime: Runtime) -> void:
	var props := item.element.props
	var kind := item.element.type
	var fallback: Variant = props.get("defaultValue")
	if kind == "RadioGroup" and fallback == null:
		fallback = ""
	elif kind in ["CheckBoxGroup", "SwitchGroup"]:
		fallback = {}
		for option: Variant in props.get("items", []):
			if option is Model.Element and option.props.has("name"):
				fallback[option.props.name] = option.props.get("defaultChecked", false)
	var defaults: Variant = props.get("value", fallback)
	item.field = Model.Field.new(str(props.get("name", "")), TYPES[kind], defaults, props.get("rules", {}))
	var frame := runtime.frame
	var provisional := not frame.final and frame.incomplete \
		and frame.provisional == item.element.statement_id.get_slice(".", 0)
	item.extra.field_pending = not props.has("name") or (defaults.pending if defaults is Model.Binding else provisional)
	var value: Variant = runtime.read_field(item.field, item.scope)
	match kind:
		"Input":
			var input := item.control as LineEdit
			_line_text(input, Values.string(value))
			input.placeholder_text = str(props.get("placeholder", ""))
			input.secret = props.get("type") == "password"
			input.editable = not item.extra.field_pending
		"Select":
			_choices(item, value)
		"TextArea":
			var area := item.control as TextEdit
			area.editable = not item.extra.field_pending
			var text := Values.string(value)
			if area.text != text:
				var line := area.get_caret_line()
				var column := area.get_caret_column()
				area.text = text
				area.set_caret_line(mini(line, area.get_line_count() - 1))
				area.set_caret_column(column)
			area.placeholder_text = str(props.get("placeholder", ""))
			var row_height := Palette.metric(area, "row_height", "OpenUITextArea")
			var padding := Palette.metric(area, "extra_height", "OpenUITextArea")
			area.custom_minimum_size.y = clampf(float(props.get("rows", 3)), 2, 12) * row_height + padding
		"DatePicker":
			var first := item.control.get_child(0) as Calendar
			var last := item.control.get_child(1) as Calendar
			last.visible = props.get("mode") == "range"
			first.set_date(Values.string(value.get("from") if value is Dictionary else value),
				"Start date" if last.visible else "Choose date")
			last.set_date(Values.string(value.get("to") if value is Dictionary else null), "End date")
		"Slider":
			_sliders(item, value if value is Array else fallback)
		_:
			_toggles(item, value if value != null else fallback)
	_show_error(item, runtime)


static func _line_text(input: LineEdit, text: String) -> void:
	if input.text != text:
		var caret := input.caret_column
		input.text = text
		input.caret_column = mini(caret, text.length())


static func _date_changed(date: String, dates: HBoxContainer, key: String, edit: Callable) -> void:
	var other := dates.get_child(1 if key == "from" else 0) as Calendar
	if not dates.get_child(1).visible:
		edit.call(date)
		return
	var other_date := other.date
	var range_value := {"from": date, "to": other_date} if key == "from" else {"from": other_date, "to": date}
	edit.call(range_value)


static func _choices(item: Item, value: Variant) -> void:
	var select := item.control as OptionButton
	var props := item.element.props
	var options: Array = [[str(props.get("placeholder", "Select…")), null]]
	for option: Variant in props.get("items", []):
		if option is Model.Element and option.props.has("value"):
			options.append([str(option.props.get("label", "")), option.props.value])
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


static func _sliders(item: Item, value: Variant) -> void:
	var props := item.element.props
	var low := float(props.get("min", 0))
	var high := maxf(low, float(props.get("max", 100)))
	var numbers: Array = [low]
	if value is Array and not value.is_empty():
		numbers = value.filter(func(number: Variant) -> bool: return number != null)
	var box := item.control as VBoxContainer
	if box.get_child_count() == 0:
		box.add_child(Label.new())
	var caption := box.get_child(0) as Label
	caption.text = "%s  %s" % [str(props.get("label", props.get("name", ""))), Values.string(numbers)]
	while box.get_child_count() > numbers.size() + 1:
		_remove(box.get_child(-1))
	for index: int in numbers.size():
		var slider := box.get_child(index + 1) as HSlider if index + 1 < box.get_child_count() else null
		if slider == null:
			slider = HSlider.new()
			slider.value_changed.connect(_slider_changed.bind(box, item.extra.edit))
			box.add_child(slider)
		slider.set_block_signals(true)
		slider.min_value = low
		slider.max_value = high
		slider.step = maxf(0.0, float(props.get("step", 1.0 if props.get("variant") == "discrete" else 0.01)))
		slider.set_value_no_signal(float(numbers[index]))
		slider.set_block_signals(false)


static func _slider_changed(_value: float, box: VBoxContainer, edit: Callable) -> void:
	var values: Array = []
	for index: int in range(1, box.get_child_count()):
		var slider := box.get_child(index) as HSlider
		values.append(slider.value)
	edit.call(values)


static func _toggles(item: Item, value: Variant) -> void:
	var kind := item.element.type
	var props := item.element.props
	var aggregate := kind in ["CheckBoxGroup", "SwitchGroup"]
	var mode := "map" if aggregate else str(props.get("type", "single"))
	var options: Array = []
	for option: Variant in props.get("items", []):
		if option is Model.Element:
			var data: Dictionary = option.props
			var token: Variant = data.get("name" if aggregate else "value")
			if token != null:
				options.append([token, str(data.get("label", data.get("title", token))),
					str(data.get("description", data.get("subtitle", ""))), bool(data.get("disabled", false)),
					bool(data.get("defaultChecked", false))])
	var box := item.control
	box.set_meta("selection", value if value != null else [])
	if options != item.extra.get("options", []) or mode != item.extra.get("mode"):
		for child: Node in box.get_children():
			_remove(child)
		for option: Array in options:
			var button: Button
			match kind:
				"SwitchGroup": button = CheckButton.new()
				"CheckBoxGroup", "RadioGroup": button = CheckBox.new()
				_: button = Button.new()
			button.set_meta("token", option[0])
			button.toggle_mode = true
			button.text = option[1] + ("\n" + option[2] if not option[2].is_empty() else "")
			button.disabled = option[3]
			button.toggled.connect(_toggle.bind(box, item.extra.edit, option[0], mode))
			box.add_child(button)
		item.extra.options = options
		item.extra.mode = mode
	for index: int in options.size():
		var checked: bool
		match mode:
			"map": checked = value.get(options[index][0], options[index][4]) if value is Dictionary else options[index][4]
			"multiple": checked = options[index][0] in value if value is Array else value == options[index][0]
			_: checked = value == options[index][0]
		var button := box.get_child(index) as BaseButton
		button.set_pressed_no_signal(checked)


static func _toggle(checked: bool, box: Control, edit: Callable, token: Variant, mode: String) -> void:
	var value: Variant = box.get_meta("selection")
	match mode:
		"map":
			var flags: Dictionary = {}
			for button: BaseButton in box.get_children():
				flags[button.get_meta("token")] = button.button_pressed
			flags[token] = checked
			edit.call(flags)
		"multiple":
			var selected: Array = value.duplicate() if value is Array else ([value] if value != null else [])
			if checked and token not in selected:
				selected.append(token)
			elif not checked:
				selected.erase(token)
			edit.call(selected)
		_:
			edit.call(token)


static func _show_error(item: Item, runtime: Runtime) -> void:
	var message: String = runtime.field_errors(item.scope).get(item.field.name, "")
	var error: Label = item.extra.get("error")
	if error == null and not message.is_empty():
		error = Label.new()
		error.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		error.theme_type_variation = &"OpenUIValidation"
		item.extra.error = error
		item.shell.add_child(error)
	if error != null:
		error.text = message
		error.visible = not message.is_empty()


static func _remove(child: Node) -> void:
	child.get_parent().remove_child(child)
	child.queue_free()
