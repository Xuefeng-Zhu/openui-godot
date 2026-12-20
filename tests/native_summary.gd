extends RefCounted
## Flattens a mounted native tree into readable lines of class names and visible props.

const ChartView = preload("../addons/openui/render/openui_chart.gd")
const ImageView = preload("../addons/openui/render/openui_image.gd")


static func lines(root: Node) -> PackedStringArray:
	var out := PackedStringArray()
	if root != null:
		_walk(root, 0, out)
	return out


static func text(root: Node) -> String:
	return "\n".join(lines(root))


static func _walk(node: Node, depth: int, out: PackedStringArray) -> void:
	if node is HTTPRequest or node is Timer:
		return
	var parts := PackedStringArray([node.get_class()])
	if node is Control and not node.visible:
		parts.append("hidden")
	if node is ImageView:
		parts.append("src=" + node._source)
	if node is ChartView:
		parts.append("kind=%s series=%d names=%s sets=%s" % [node._kind, node._sets.size(), node._names, node._sets])
	if node is Label:
		parts.append("text=" + node.text)
	elif node is RichTextLabel:
		parts.append("text=" + node.get_parsed_text())
	elif node is OptionButton:
		var items := PackedStringArray()
		for index: int in node.item_count:
			items.append(node.get_item_text(index))
		parts.append("items=%s selected=%d" % [items, node.selected])
	elif node is BaseButton:
		if node is Button and not node.text.is_empty():
			parts.append("text=" + node.text)
		if node.toggle_mode:
			parts.append("pressed=%s" % node.button_pressed)
		if node.disabled:
			parts.append("disabled")
	elif node is LineEdit:
		parts.append("text=%s placeholder=%s" % [node.text, node.placeholder_text])
	elif node is TextEdit:
		parts.append("text=%s placeholder=%s" % [node.text, node.placeholder_text])
	elif node is Range:
		parts.append("value=%s min=%s max=%s" % [node.value, node.min_value, node.max_value])
	if node is GridContainer:
		parts.append("columns=%d" % node.columns)
	if node is TabContainer:
		var titles := PackedStringArray()
		for index: int in node.get_tab_count():
			titles.append(node.get_tab_title(index))
		parts.append("tabs=%s current=%d" % [titles, node.current_tab])
	if node is Tree:
		parts.append("columns=%d" % node.columns)
		var item: TreeItem = node.get_root()
		while item != null:
			var cells := PackedStringArray()
			for column: int in node.columns:
				cells.append(item.get_text(column))
			parts.append("row=" + "|".join(cells))
			item = item.get_next_in_tree()
	out.append("  ".repeat(depth) + " ".join(parts))
	for child: Node in node.get_children():
		_walk(child, depth + 1, out)
