extends Button
## Selects a calendar date while publishing a yyyy-mm-dd string.

signal date_changed(value: String)

const MONTHS := ["January", "February", "March", "April", "May", "June",
	"July", "August", "September", "October", "November", "December"]
const SECONDS_PER_DAY := 86400

var popup := PopupPanel.new()
var month_label := Label.new()
var previous := Button.new()
var next := Button.new()
var today := Button.new()
var days: Array[Button] = []
var date := ""
var _empty_label := "Choose date"
var _year := 2000
var _month := 1
var _first_weekday := 0


func _init() -> void:
	alignment = HORIZONTAL_ALIGNMENT_LEFT
	size_flags_horizontal = SIZE_EXPAND_FILL
	text = _empty_label
	popup.wrap_controls = true
	add_child(popup)
	var panel := PanelContainer.new()
	popup.add_child(panel)
	var column := VBoxContainer.new()
	panel.add_child(column)
	var header := HBoxContainer.new()
	column.add_child(header)
	previous.text = "‹"
	previous.tooltip_text = "Previous month"
	next.text = "›"
	next.tooltip_text = "Next month"
	previous.pressed.connect(_step_month.bind(-1))
	next.pressed.connect(_step_month.bind(1))
	month_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	month_label.size_flags_horizontal = SIZE_EXPAND_FILL
	header.add_child(previous)
	header.add_child(month_label)
	header.add_child(next)

	var grid := GridContainer.new()
	grid.columns = 7
	grid.theme_type_variation = &"OpenUICalendarGrid"
	column.add_child(grid)
	for weekday: String in ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"]:
		var label := Label.new()
		label.text = weekday
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		grid.add_child(label)
	for index: int in 42:
		var day := Button.new()
		day.toggle_mode = true
		day.size_flags_horizontal = SIZE_EXPAND_FILL
		day.pressed.connect(_select_day.bind(index))
		day.gui_input.connect(_day_input.bind(index))
		grid.add_child(day)
		days.append(day)

	var footer := HBoxContainer.new()
	column.add_child(footer)
	today.text = "Today"
	today.pressed.connect(func() -> void: _choose(_iso(Time.get_date_dict_from_system())))
	footer.add_child(today)
	var clear := Button.new()
	clear.text = "Clear"
	clear.pressed.connect(_choose.bind(""))
	footer.add_child(clear)
	pressed.connect(_open)
	popup.popup_hide.connect(_restore_focus)
	visibility_changed.connect(_hide_if_detached)


func set_date(value: String, empty_label: String = "Choose date") -> void:
	date = value
	_empty_label = empty_label
	text = date if not date.is_empty() else _empty_label
	if popup.visible:
		_refresh()


func _open() -> void:
	var chosen := _parse(date)
	if chosen.is_empty():
		chosen = Time.get_date_dict_from_system()
	_year = chosen.year
	_month = chosen.month
	_refresh()
	var anchor := get_global_transform_with_canvas() if get_window().gui_embed_subwindows else get_screen_transform()
	var start := Vector2i(anchor * Vector2(0, size.y))
	popup.popup(Rect2i(start, popup.get_contents_minimum_size()))
	days[_first_weekday + int(chosen.day) - 1].grab_focus()


func _step_month(step: int) -> void:
	var absolute := clampi((_year - 1) * 12 + _month - 1 + step, 0, 9999 * 12 - 1)
	@warning_ignore("integer_division")
	_year = absolute / 12 + 1
	_month = absolute % 12 + 1
	_refresh()


func _refresh() -> void:
	var first := {"year": _year, "month": _month, "day": 1}
	var first_day := Time.get_unix_time_from_datetime_dict(first)
	_first_weekday = posmod(Time.get_date_dict_from_unix_time(first_day).weekday - 1, 7)
	month_label.text = "%s %d" % [MONTHS[_month - 1], _year]
	previous.disabled = _year == 1 and _month == 1
	next.disabled = _year == 9999 and _month == 12
	var last := _month_length(_year, _month)
	var visible_slots := ceili((_first_weekday + last) / 7.0) * 7
	for index: int in days.size():
		var day := index - _first_weekday + 1
		var button := days[index]
		var available := day >= 1 and day <= last
		button.visible = index < visible_slots
		button.disabled = not available
		button.text = str(day) if available else ""
		button.set_pressed_no_signal(available and date == _iso({"year": _year, "month": _month, "day": day}))
	if popup.visible:
		popup.size = popup.get_contents_minimum_size()


func _day_input(event: InputEvent, index: int) -> void:
	if not event is InputEventKey or not event.pressed:
		return
	var day := index - _first_weekday + 1
	match event.keycode:
		KEY_LEFT: day -= 1
		KEY_RIGHT: day += 1
		KEY_UP: day -= 7
		KEY_DOWN: day += 7
		KEY_PAGEUP, KEY_PAGEDOWN:
			_step_month(-1 if event.keycode == KEY_PAGEUP else 1)
			day = mini(day, _month_length(_year, _month))
		_: return
	var first := Time.get_unix_time_from_datetime_dict({"year": _year, "month": _month, "day": 1})
	var moved := Time.get_date_dict_from_unix_time(first + (day - 1) * SECONDS_PER_DAY)
	if moved.year >= 1 and moved.year <= 9999:
		_year = moved.year
		_month = moved.month
		_refresh()
		days[_first_weekday + int(moved.day) - 1].grab_focus()
	days[index].accept_event()


func _select_day(index: int) -> void:
	if not days[index].disabled:
		_choose(_iso({"year": _year, "month": _month, "day": index - _first_weekday + 1}))


func _choose(value: String) -> void:
	set_date(value, _empty_label)
	popup.hide()
	date_changed.emit(value)


func _restore_focus() -> void:
	if is_visible_in_tree():
		grab_focus()


func _hide_if_detached() -> void:
	if not is_visible_in_tree() and popup.visible:
		popup.hide()


static func _iso(date: Dictionary) -> String:
	return "%04d-%02d-%02d" % [date.year, date.month, date.day]


static func _parse(value: String) -> Dictionary:
	if value.length() != 10:
		return {}
	var year := value.substr(0, 4).to_int()
	var month := value.substr(5, 2).to_int()
	var day := value.substr(8, 2).to_int()
	if year < 1 or month < 1 or month > 12 or day < 1 or day > _month_length(year, month):
		return {}
	var parsed := {"year": year, "month": month, "day": day}
	return parsed if _iso(parsed) == value else {}


static func _month_length(year: int, month: int) -> int:
	if month == 2 and year % 4 == 0 and (year % 100 != 0 or year % 400 == 0):
		return 29
	return [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][month - 1]
