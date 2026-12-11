extends Container
## Stack layout for explicit alignment and justification.

class Line:
	var children: Array[Control] = []
	var sizes: Array[Vector2] = []
	var length := 0.0
	var breadth := 0.0


var _row := false
var _wrap := false
var _align := "stretch"
var _justify := "start"
var _gap := 0
var _wrapped_breadth := 0.0


func configure(row: bool, wrap: bool, align: String, justify: String, gap: int) -> void:
	if wrap and justify == "between":
		justify = "start"
	if _row == row and _wrap == wrap and _align == align and _justify == justify and _gap == gap:
		return
	_row = row
	_wrap = wrap
	_align = align
	_justify = justify
	_gap = gap
	_wrapped_breadth = 0.0
	update_minimum_size()
	queue_sort()


func _get_minimum_size() -> Vector2:
	var minimum := Vector2.ZERO
	var count := 0
	for node: Node in get_children():
		var child := node as Control
		if child == null or not child.visible or child.is_set_as_top_level():
			continue
		var child_size := _axes(child.get_combined_minimum_size())
		minimum.x = maxf(minimum.x, child_size.x) if _wrap else minimum.x + child_size.x
		minimum.y = maxf(minimum.y, child_size.y)
		count += 1
	if _wrap:
		minimum.y = maxf(minimum.y, _wrapped_breadth)
	else:
		minimum.x += maxi(0, count - 1) * _gap
	return _axes(minimum)


func _notification(what: int) -> void:
	if what != NOTIFICATION_SORT_CHILDREN:
		return
	var available := _axes(size)
	var lines := _lines(available.x if _wrap else INF)
	var breadth := 0.0
	for line: Line in lines:
		breadth += line.breadth + _gap
	breadth = maxf(0.0, breadth - _gap)
	if _wrap and _wrapped_breadth != breadth:
		_wrapped_breadth = breadth
		update_minimum_size()
	if lines.is_empty():
		return
	var extra_breadth := maxf(0.0, available.y - breadth) / lines.size()
	var cross := 0.0
	for line: Line in lines:
		var line_breadth := line.breadth + extra_breadth
		_layout_line(line, available.x, cross, line_breadth)
		cross += line_breadth + _gap


func _lines(limit: float) -> Array[Line]:
	var lines: Array[Line] = []
	var line: Line
	for node: Node in get_children():
		var child := node as Control
		if child == null or not child.visible or child.is_set_as_top_level():
			continue
		var child_size := _axes(child.get_combined_minimum_size())
		if line == null or line.length + _gap + child_size.x > limit:
			line = Line.new()
			lines.append(line)
		if not line.children.is_empty():
			line.length += _gap
		line.children.append(child)
		line.sizes.append(child_size)
		line.length += child_size.x
		line.breadth = maxf(line.breadth, child_size.y)
	return lines


func _layout_line(line: Line, length: float, cross: float, breadth: float) -> void:
	var free := maxf(0.0, length - line.length)
	var count := line.children.size()
	var offset := 0.0
	var spacing := 0.0
	match _justify:
		"center":
			offset = free / 2.0
		"end":
			offset = free
		"between":
			if count > 1:
				spacing = free / (count - 1)
		"around":
			spacing = free / count
			offset = spacing / 2.0
		"evenly":
			spacing = free / (count + 1)
			offset = spacing
	for index: int in count:
		var child_size := line.sizes[index]
		var cross_offset := 0.0
		match _align:
			"stretch":
				child_size.y = breadth
			"center":
				cross_offset = (breadth - child_size.y) / 2.0
			"end":
				cross_offset = breadth - child_size.y
			"baseline":
				# Controls without an exposed text baseline use their bottom edge.
				if _row:
					cross_offset = line.breadth - child_size.y
		var position := _axes(Vector2(offset, cross + cross_offset)).round()
		if is_layout_rtl():
			position.x = size.x - position.x - _axes(child_size).x
		fit_child_in_rect(line.children[index], Rect2(position, _axes(child_size)))
		offset += child_size.x + _gap + spacing


func _axes(value: Vector2) -> Vector2:
	return value if _row else Vector2(value.y, value.x)
