extends RefCounted
## Renders column-oriented data and editable rows with native table controls.

const Item = preload("openui_render_item.gd")
const Model = preload("../lang/openui_model.gd")
const Runtime = preload("../lang/openui_runtime.gd")
const Values = preload("../lang/openui_values.gd")

const TYPES := ["Table", "EditableTable", "EntityList"]


static func create(item: Item, activate: Callable, edit: Callable) -> void:
	if item.element.type == "EditableTable":
		var box := VBoxContainer.new()
		var grid := GridContainer.new()
		var save := Button.new()
		save.text = "Save changes"
		save.pressed.connect(activate)
		box.add_child(grid)
		box.add_child(save)
		item.extra.grid = grid
		item.extra.save = save
		item.extra.edit = edit
		item.mount(box)
	else:
		var tree := Tree.new()
		tree.hide_root = true
		tree.hide_folding = true
		tree.set_column_titles_visible(item.element.type == "Table")
		tree.custom_minimum_size = Vector2(180, 76)
		tree.theme_changed.connect(_fit_rows.bind(tree))
		item.mount(tree)


static func update(item: Item, runtime: Runtime) -> void:
	var props := item.element.props
	if item.element.type == "EditableTable":
		item.field = Model.Field.new(str(props.get("name", "table")), "EditableTable", props.get("data", []))
		_editable(item, props.get("columns", []), runtime.read_field(item.field, item.scope))
		item.extra.save.disabled = not runtime.frame.final
		return
	var columns: Array = []
	var rows: Array = []
	var alignments: Array = []
	if item.element.type == "EntityList":
		columns = ["", ""]
		for entry: Variant in [props.get("header")] + props.get("rows", []) + [props.get("footer")]:
			if entry is Dictionary:
				rows.append([entry.get("left"), entry.get("right")])
		alignments = [HORIZONTAL_ALIGNMENT_LEFT, HORIZONTAL_ALIGNMENT_RIGHT]
	else:
		var values: Array = []
		var length := 0
		for column: Variant in props.get("columns", []):
			if column is Model.Element:
				columns.append(str(column.props.get("label", "…")))
				var data: Variant = column.props.get("data")
				values.append(data if data is Array else [])
				length = maxi(length, values[-1].size())
				alignments.append(HORIZONTAL_ALIGNMENT_RIGHT if column.props.get("type") == "number" else HORIZONTAL_ALIGNMENT_LEFT)
		for row: int in length:
			var cells: Array = []
			for entries: Array in values:
				cells.append(entries[row] if row < entries.size() else null)
			rows.append(cells)
	_read_only(item, columns, rows, alignments)


static func _read_only(item: Item, columns: Array, rows: Array, alignments: Array) -> void:
	var snapshot := [columns, rows, alignments]
	if snapshot == item.extra.get("table"):
		return
	item.extra.table = snapshot
	var tree := item.control as Tree
	tree.clear()
	tree.columns = maxi(1, columns.size())
	for column: int in columns.size():
		tree.set_column_title(column, columns[column])
		tree.set_column_title_alignment(column, alignments[column])
	var top := tree.create_item()
	for row: Array in rows:
		var entry := tree.create_item(top)
		for column: int in row.size():
			entry.set_text(column, Values.string(row[column]))
			entry.set_text_alignment(column, alignments[column])
	_fit_rows(tree)


static func _fit_rows(tree: Tree) -> void:
	var root := tree.get_root()
	if root == null:
		return
	var font_height := tree.get_theme_font("font").get_height(tree.get_theme_font_size("font_size"))
	var row_height := ceili(font_height) + 2 * tree.get_theme_constant("v_separation")
	var padding := tree.get_theme_stylebox("panel").get_minimum_size().y
	if tree.are_column_titles_visible():
		padding += font_height + tree.get_theme_stylebox("title_button_normal").get_minimum_size().y
	# Tree includes the hidden root and its separation when computing its scroll range.
	tree.custom_minimum_size.y = clampf(ceilf(padding) + row_height * (root.get_child_count() + 1), 76, 280)


static func _editable(item: Item, columns: Array, value: Variant) -> void:
	var grid: GridContainer = item.extra.grid
	var rows: Array = value if value is Array else []
	var ids: Array = []
	for row: Dictionary in rows:
		ids.append(row.get("id"))
	var layout := [columns, ids]
	if layout != item.extra.get("layout"):
		for child: Node in grid.get_children():
			grid.remove_child(child)
			child.queue_free()
		item.extra.layout = layout
		grid.columns = maxi(1, columns.size())
		for column: Dictionary in columns:
			var label := Label.new()
			label.text = str(column.get("header", column.get("key", "")))
			grid.add_child(label)
		for row_index: int in rows.size():
			for column_index: int in columns.size():
				var cell := _cell(columns[column_index], _write.bind(grid, row_index, column_index, item.extra.edit))
				cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				grid.add_child(cell)
	grid.set_meta("rows", rows)
	for row_index: int in rows.size():
		var cells: Array = rows[row_index].get("values", [])
		for column_index: int in columns.size():
			var cell := grid.get_child((row_index + 1) * grid.columns + column_index) as Control
			var data: Variant = cells[column_index] if column_index < cells.size() else null
			if cell is LineEdit and cell.text != Values.string(data):
				cell.text = Values.string(data)
			elif cell is SpinBox:
				cell.set_value_no_signal(float(data) if data is float or data is int else 0.0)
			elif cell is OptionButton:
				cell.select(-1)
				for choice: int in cell.item_count:
					if cell.get_item_metadata(choice) == data:
						cell.select(choice)
						break


static func _cell(column: Dictionary, change: Callable) -> Control:
	match column.get("type", "text"):
		"number":
			var number := SpinBox.new()
			number.allow_greater = true
			number.allow_lesser = true
			number.step = 0.01
			number.value_changed.connect(change)
			return number
		"select":
			var select := OptionButton.new()
			for option: Dictionary in column.get("options", []):
				select.add_item(str(option.get("label", "")))
				select.set_item_metadata(select.item_count - 1, option.get("value"))
			select.item_selected.connect(func(index: int) -> void: change.call(select.get_item_metadata(index)))
			return select
		_:
			var input := LineEdit.new()
			if column.get("type") == "date-single":
				input.placeholder_text = "YYYY-MM-DD"
			input.text_changed.connect(change)
			return input


static func _write(value: Variant, grid: GridContainer, row: int, column: int, edit: Callable) -> void:
	var rows: Array = grid.get_meta("rows").duplicate(true)
	var cells: Array = rows[row].get("values", [])
	if cells.size() <= column:
		cells.resize(column + 1)
	cells[column] = value
	rows[row].values = cells
	edit.call(rows)
