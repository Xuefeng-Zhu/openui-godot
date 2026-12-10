extends VBoxContainer
## Displays one page of a column-oriented Table in a shared cell grid.

const Model = preload("../lang/openui_model.gd")
const Values = preload("../lang/openui_values.gd")
const Palette = preload("../theme/openui_theme.gd")
const PAGE_SIZE := 10

signal page_changed

var grid := GridContainer.new()
var previous := Button.new()
var next := Button.new()
var page_label := Label.new()
var first_row := 0
var data: Array = []
var _page := 0


func _init() -> void:
	var scroll := ScrollContainer.new()
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	add_child(scroll)
	grid.size_flags_horizontal = SIZE_EXPAND_FILL
	grid.theme_type_variation = &"OpenUITableGrid"
	scroll.add_child(grid)

	var pages := HBoxContainer.new()
	pages.alignment = BoxContainer.ALIGNMENT_END
	previous.text = "‹"
	previous.tooltip_text = "Previous page"
	previous.pressed.connect(_turn.bind(-1))
	next.text = "›"
	next.tooltip_text = "Next page"
	next.pressed.connect(_turn.bind(1))
	pages.add_child(previous)
	pages.add_child(page_label)
	pages.add_child(next)
	add_child(pages)


func configure(columns: Array) -> void:
	var column_data: Array[Array] = []
	var headings: Array = []
	var alignment: Array[HorizontalAlignment] = []
	var row_count := 0
	for column: Variant in columns:
		if column is Model.Element:
			var entries: Variant = column.props.get("data")
			var values: Array = entries if entries is Array else []
			column_data.append(values)
			headings.append(column.props.get("label", "…"))
			alignment.append(HORIZONTAL_ALIGNMENT_RIGHT if column.props.get("type") == "number" else HORIZONTAL_ALIGNMENT_LEFT)
			row_count = maxi(row_count, values.size())
	var page_count := ceili(float(row_count) / PAGE_SIZE)
	_page = clampi(_page, 0, maxi(0, page_count - 1))
	first_row = _page * PAGE_SIZE
	previous.disabled = _page == 0
	next.disabled = _page + 1 >= page_count
	previous.get_parent().visible = page_count > 1
	page_label.text = "%d / %d" % [_page + 1, page_count]

	data.clear()
	for row: int in range(first_row, mini(first_row + PAGE_SIZE, row_count)):
		for values: Array in column_data:
			data.append(values[row] if row < values.size() else null)
	var width := headings.size()
	grid.columns = maxi(1, width)
	var cell_count := width + data.size()
	while grid.get_child_count() > cell_count:
		var cell := grid.get_child(-1)
		grid.remove_child(cell)
		cell.queue_free()
	while grid.get_child_count() < cell_count:
		_add_cell()
	var min_width := Palette.metric(grid, "min_width", "OpenUITableCell")
	for index: int in cell_count:
		var header := index < width
		var panel := grid.get_child(index) as PanelContainer
		panel.theme_type_variation = &"OpenUITableHeader" if header else &"OpenUITableCell"
		var label := panel.get_child(0).get_child(0) as Label
		label.custom_minimum_size.x = min_width
		var value: Variant = headings[index] if header else data[index - width]
		label.horizontal_alignment = alignment[index % width]
		label.visible = not value is Model.Element
		label.text = Values.string(value) if label.visible else ""


func cell_body(index: int) -> VBoxContainer:
	return grid.get_child(grid.columns + index).get_child(0) as VBoxContainer


func _add_cell() -> void:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = SIZE_EXPAND_FILL
	panel.mouse_filter = MOUSE_FILTER_PASS
	var column := VBoxContainer.new()
	panel.add_child(column)
	var label := Label.new()
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	column.add_child(label)
	grid.add_child(panel)


func _turn(step: int) -> void:
	if (step < 0 and previous.disabled) or (step > 0 and next.disabled):
		return
	_page += step
	page_changed.emit()
	if previous.has_focus() and previous.disabled:
		next.grab_focus()
	elif next.has_focus() and next.disabled:
		previous.grab_focus()
