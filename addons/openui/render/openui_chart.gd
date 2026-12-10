class_name OpenUIChart
extends Control
## Draws the bundled chart variants using the active Godot theme.

const Model = preload("../lang/openui_model.gd")
const Palette = preload("../theme/openui_theme.gd")
const SERIES_COLORS := 6

var _kind := ""
var _props: Dictionary = {}
var _labels: Array = []
var _names: Array = []
var _sets: Array = []
var _range := Vector2.ZERO


func _init() -> void:
	size_flags_horizontal = SIZE_EXPAND_FILL
	clip_contents = true
	mouse_filter = MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)


## Accepts the same element used by the other native presenters.
func configure(element: Model.Element) -> void:
	_kind = element.type
	_props = element.props
	_labels = _props.get("labels", [])
	_names = []
	_sets = []
	if _kind == "ScatterChart":
		for series: Variant in _props.get("datasets", []):
			if not series is Model.Element or not series.props.has("name"):
				continue
			var points := PackedVector2Array()
			for point: Variant in series.props.get("points", []):
				if point is Model.Element and point.props.has("x") and point.props.has("y"):
					points.append(Vector2(point.props.x, point.props.y))
			_names.append(series.props.name)
			_sets.append(points)
	elif _props.has("values"):
		_names = _labels
		_sets = [_props.values]
	else:
		for series: Variant in _props.get("series", []):
			if series is Model.Element and series.props.has("category"):
				_names.append(series.props.category)
				_sets.append(series.props.get("values", []))
	var height := float(_props.get("height", Palette.metric(self, "height", "OpenUIChart")))
	var min_height := Palette.metric(self, "min_height", "OpenUIChart")
	var max_height := Palette.metric(self, "max_height", "OpenUIChart")
	custom_minimum_size = Vector2(Palette.metric(self, "min_width", "OpenUIChart"), clampf(height, min_height, max_height))
	if _kind == "SingleStackedBarChart":
		custom_minimum_size.y = Palette.metric(self, "stacked_height", "OpenUIChart")
	queue_redraw()


func _draw() -> void:
	if _sets.is_empty() or _sets.all(func(series: Variant) -> bool: return series.is_empty()):
		_text("Waiting for data…", Vector2(12, size.y * 0.5), size.x - 24)
		return
	match _kind:
		"PieChart", "RadialChart", "SingleStackedBarChart":
			_proportions()
		"RadarChart":
			_radar()
		"ScatterChart":
			_scatter()
		_:
			_cartesian()
	_legend()


func _color(index: int) -> Color:
	return Palette.color(self, "series_%d" % (index % SERIES_COLORS), "OpenUIChart")


func _ink() -> Color:
	return get_theme_color("font_color", "Label")


func _text(value: String, baseline: Vector2, width: float = -1) -> void:
	if width == -1 or width > 0:
		draw_string(get_theme_default_font(), baseline, value, HORIZONTAL_ALIGNMENT_LEFT, width,
			Palette.font_size(self, "label", "OpenUIChart"), _ink())


func _legend() -> void:
	var x := 12.0
	var font := get_theme_default_font()
	var size_px := Palette.font_size(self, "label", "OpenUIChart")
	for index: int in _names.size():
		var title := str(_names[index])
		var width := minf(110, font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x)
		if x + width + 19 > size.x:
			break
		draw_circle(Vector2(x + 4, size.y - 13), 4, _color(index), true, -1, true)
		_text(title, Vector2(x + 13, size.y - 9), width + 1)
		x += width + 26


func _plot(left: float = 49.0) -> Rect2:
	return Rect2(left, 13, maxf(1, size.x - left - 16), maxf(1, size.y - 77))


func _cartesian() -> void:
	var horizontal := _kind == "HorizontalBarChart"
	var bars := horizontal or _kind == "BarChart"
	var stacked: bool = bars and _props.get("variant") == "stacked"
	var plot := _plot(86 if horizontal else 49)
	var categories := _labels.size()
	for series: Array in _sets:
		categories = maxi(categories, series.size())
	if categories == 0:
		return
	var scale := _axis_scale(_limits(categories, stacked))
	_range = Vector2(scale.x, scale.y)
	_axes(plot, horizontal, scale.z)
	var interval := (plot.size.y if horizontal else plot.size.x) / categories
	var label_stride := maxi(1, ceili((19.0 if horizontal else 46.0) / interval))
	for index: int in range(0, _labels.size(), label_stride):
		var offset := (index + 0.5) * interval
		if horizontal:
			_text(str(_labels[index]), Vector2(4, plot.position.y + offset + 4), plot.position.x - 9)
		else:
			var width := minf(interval * label_stride, plot.end.x - plot.position.x - index * interval)
			_text(str(_labels[index]), Vector2(plot.position.x + index * interval + 2, plot.end.y + 14), width - 3)
	if bars:
		_bars(plot, categories, interval, horizontal, stacked)
	else:
		_lines(plot, interval)


func _limits(categories: int, stacked: bool) -> Vector2:
	var low := 0.0
	var high := 0.0
	for category: int in categories:
		var negative := 0.0
		var positive := 0.0
		for series: Array in _sets:
			if series.size() <= category:
				continue
			var value := float(series[category])
			negative += minf(value, 0)
			positive += maxf(value, 0)
			if not stacked:
				low = minf(low, value)
				high = maxf(high, value)
		if stacked:
			low = minf(low, negative)
			high = maxf(high, positive)
	return Vector2(low, high if high > low else low + 1)


func _axis_scale(limits: Vector2) -> Vector3:
	var span := float(limits.y) - float(limits.x)
	if span <= 0:
		span = maxf(1e-6, absf(limits.x) * 0.1)
	var ideal := span / 4.0
	var magnitude := pow(10.0, floorf(log(ideal) / log(10.0)))
	var fraction := ideal / magnitude
	var step := magnitude * (1.0 if fraction <= 1.0 else 2.0 if fraction <= 2.0 else 5.0 if fraction <= 5.0 else 10.0)
	var lower := floorf(limits.x / step)
	var upper := maxf(lower + 1, ceilf(limits.y / step))
	return Vector3(lower * step, upper * step, step)


func _tick_label(value: float, step: float) -> String:
	if absf(value) < step * 0.001:
		return "0"
	if absf(value) >= 1e6 or absf(value) < 1e-4:
		return String.num_scientific(value)
	var digits := maxi(0, -floori(log(step) / log(10.0) + 0.00001))
	return String.num(value, digits)


func _axes(plot: Rect2, horizontal: bool, step: float) -> void:
	var grid := Palette.color(self, "grid", "OpenUIChart")
	var intervals := roundi((_range.y - _range.x) / step)
	for index: int in range(intervals + 1):
		var ratio := float(index) / intervals
		var tick := _tick_label(_range.x + index * step, step)
		if horizontal:
			var x := lerpf(plot.position.x, plot.end.x, ratio)
			draw_line(Vector2(x, plot.position.y), Vector2(x, plot.end.y), grid)
			_text(tick, Vector2(x - 8, plot.end.y + 15), 40)
		else:
			var y := lerpf(plot.end.y, plot.position.y, ratio)
			draw_line(Vector2(plot.position.x, y), Vector2(plot.end.x, y), grid)
			_text(tick, Vector2(4, y + 4), plot.position.x - 7)
	_text(str(_props.get("xLabel", "")), Vector2(plot.get_center().x - 20, plot.end.y + 31), plot.size.x * 0.5)
	_text(str(_props.get("yLabel", "")), Vector2(4, plot.end.y + 31), plot.position.x - 4)


func _value_position(value: float, plot: Rect2, horizontal: bool) -> float:
	var ratio := inverse_lerp(_range.x, _range.y, value)
	return lerpf(plot.position.x, plot.end.x, ratio) if horizontal else lerpf(plot.end.y, plot.position.y, ratio)


func _bars(plot: Rect2, categories: int, interval: float, horizontal: bool, stacked: bool) -> void:
	var width := interval * 0.72 / (1 if stacked else _sets.size())
	for category: int in categories:
		var positive := 0.0
		var negative := 0.0
		for index: int in _sets.size():
			var series: Array = _sets[index]
			if series.size() <= category:
				continue
			var value := float(series[category])
			var base := 0.0
			if stacked:
				base = positive if value >= 0 else negative
				positive += maxf(value, 0)
				negative += minf(value, 0)
			var offset := (category + 0.14) * interval + (0.0 if stacked else width * index)
			var start := _value_position(base, plot, horizontal)
			var finish := _value_position(base + value, plot, horizontal)
			var short := minf(start, finish)
			var length := absf(finish - start)
			var rect := Rect2(short, plot.position.y + offset, length, width) if horizontal \
				else Rect2(plot.position.x + offset, short, width, length)
			draw_rect(rect, _color(index))


func _lines(plot: Rect2, interval: float) -> void:
	for index: int in _sets.size():
		var series: Array = _sets[index]
		var points := PackedVector2Array()
		for column: int in series.size():
			var point := Vector2(plot.position.x + (column + 0.5) * interval,
				_value_position(float(series[column]), plot, false))
			if _props.get("variant") == "step" and not points.is_empty():
				points.append(Vector2(point.x, points[-1].y))
			points.append(point)
		var color := _color(index)
		if points.size() > 1:
			if _kind == "AreaChart":
				var baseline := _value_position(0.0, plot, false)
				for segment: int in range(1, points.size()):
					var a := points[segment - 1]
					var b := points[segment]
					if a.x < b.x and (a.y != baseline or b.y != baseline):
						var y := clampf(baseline, minf(a.y, b.y), maxf(a.y, b.y))
						var polygon := PackedVector2Array([a, b, Vector2(b.x, baseline), Vector2(a.x, baseline)])
						if y == baseline and a.y != baseline and b.y != baseline:
							var cross := Vector2(lerpf(a.x, b.x, inverse_lerp(a.y, b.y, baseline)), baseline)
							draw_colored_polygon(PackedVector2Array([a, cross, Vector2(a.x, baseline)]), Color(color, 0.20))
							draw_colored_polygon(PackedVector2Array([cross, b, Vector2(b.x, baseline)]), Color(color, 0.20))
						elif a.y == baseline:
							draw_colored_polygon(PackedVector2Array([a, b, Vector2(b.x, baseline)]), Color(color, 0.20))
						elif b.y == baseline:
							draw_colored_polygon(PackedVector2Array([a, b, Vector2(a.x, baseline)]), Color(color, 0.20))
						else:
							draw_colored_polygon(polygon, Color(color, 0.20))
			draw_polyline(points, color, 2, true)
		for point: Vector2 in points:
			draw_circle(point, 3, color, true, -1, true)


func _scatter() -> void:
	var plot := _plot()
	var low := Vector2(INF, INF)
	var high := Vector2(-INF, -INF)
	for series: PackedVector2Array in _sets:
		for point: Vector2 in series:
			low = low.min(point)
			high = high.max(point)
	var x_scale := _axis_scale(Vector2(low.x, high.x))
	var y_scale := _axis_scale(Vector2(low.y, high.y))
	_range = Vector2(y_scale.x, y_scale.y)
	_axes(plot, false, y_scale.z)
	var intervals := roundi((x_scale.y - x_scale.x) / x_scale.z)
	for index: int in range(intervals + 1):
		var x_value := x_scale.x + index * x_scale.z
		_text(_tick_label(x_value, x_scale.z),
			Vector2(lerpf(plot.position.x, plot.end.x, float(index) / intervals) - 6, plot.end.y + 14), 40)
	for index: int in _sets.size():
		for point: Vector2 in _sets[index]:
			var x := remap(point.x, x_scale.x, x_scale.y, plot.position.x, plot.end.x)
			draw_circle(Vector2(x, _value_position(point.y, plot, false)), 4, _color(index), true, -1, true)


func _radar() -> void:
	var count := _labels.size()
	if count < 3:
		_text("At least three categories are required", Vector2(12, size.y * 0.5), size.x - 24)
		return
	var center := Vector2(size.x * 0.5, (size.y - 25) * 0.5)
	var radius := maxf(2, minf((size.y - 70) * 0.5, size.x * 0.28))
	var grid := Palette.color(self, "grid", "OpenUIChart")
	var units := PackedVector2Array()
	for index: int in count:
		var unit := Vector2.from_angle(-PI * 0.5 + index * TAU / count)
		units.append(unit)
		draw_line(center, center + unit * radius, grid)
		var label := center + unit * (radius + 15)
		_text(str(_labels[index]), Vector2(clampf(label.x - 20, 1, size.x - 60), label.y + 4), 68)
	for ring: int in range(1, 5):
		var points := PackedVector2Array()
		for unit: Vector2 in units:
			points.append(center + unit * radius * ring / 4.0)
		points.append(points[0])
		draw_polyline(points, grid, 1, true)
	var limits := _limits(count, false)
	for index: int in _sets.size():
		var series: Array = _sets[index]
		var points := PackedVector2Array()
		for spoke: int in count:
			var value := float(series[spoke]) if spoke < series.size() else 0.0
			points.append(center + units[spoke] * radius * inverse_lerp(limits.x, limits.y, value))
		points.append(points[0])
		draw_polyline(points, _color(index), 2, true)
		for point: Vector2 in points:
			draw_circle(point, 3, _color(index))


func _proportions() -> void:
	var values: Array = _sets[0]
	var total := 0.0
	var maximum := 0.0
	for value: Variant in values:
		total += maxf(0, float(value))
		maximum = maxf(maximum, float(value))
	if total <= 0:
		_text("No positive values", Vector2(12, size.y * 0.5), size.x - 24)
		return
	var center := Vector2(size.x * 0.5, (size.y - 25) * 0.5)
	var radius := maxf(1, minf(size.x, size.y - 48) * 0.5)
	var semi: bool = _props.get("appearance") == "semiCircular"
	if semi:
		center.y += radius * 0.5
	var angle := PI if semi else -PI * 0.5
	var cursor := 13.0
	for index: int in values.size():
		var value := maxf(0, float(values[index]))
		if value == 0:
			continue
		var color := _color(index)
		match _kind:
			"SingleStackedBarChart":
				var width := (size.x - 26) * value / total
				draw_rect(Rect2(cursor, 23, width, 26), color)
				cursor += width
			"RadialChart":
				var ring := radius * (1.0 - float(index) / (values.size() + 1.0))
				draw_arc(center, ring, -PI * 0.5, -PI * 0.5 + TAU * value / maximum, 48,
					color, clampf(radius / values.size() * 0.65, 1, 12), true)
			_:
				var sweep := (PI if semi else TAU) * value / total
				_slice(center, radius, angle, sweep, color)
				angle += sweep


func _slice(center: Vector2, radius: float, angle: float, sweep: float, color: Color) -> void:
	var segments := maxi(2, ceili(sweep * 14))
	if _props.get("variant") == "donut":
		draw_arc(center, radius * 0.74, angle, angle + sweep, segments, color, radius * 0.45, true)
		return
	var points := PackedVector2Array([center])
	for index: int in range(segments + 1):
		points.append(center + Vector2.from_angle(angle + sweep * index / segments) * radius)
	if is_equal_approx(sweep, TAU):
		draw_circle(center, radius, color, true, -1, true)
	else:
		draw_colored_polygon(points, color)
