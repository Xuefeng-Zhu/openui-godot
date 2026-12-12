extends SceneTree
## Exercises native widgets through their Controls and the shared runtime.

const Suite = preload("fixture_suite.gd")
const Calendar = preload("../addons/openui/render/openui_calendar.gd")
const Table = preload("../addons/openui/render/openui_table.gd")
const View = preload("../addons/openui/render/openui_view.gd")
const Palette = preload("../addons/openui/theme/openui_theme.gd")

const MODAL_SOURCE := """
root = Stack([launch, dialog])
$shown = false
launch = Button("Open", @Set($shown, true))
dialog = Modal("Field notes", $shown, [form], "sm")
form = Form("notes", Buttons([]), [FormControl("Note", field)])
field = Input("note")
"""


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var modal := await _check_modal()
	var callouts := await _check_callout()
	var tables := await _check_table()
	var dates := await _check_dates()
	var stacks := await _check_stacks()
	var buttons := _check_buttons()
	var themes := _check_themes()
	quit(Suite.report("OpenUI native modal", modal, 8, 8)
		| Suite.report("OpenUI native Callout", callouts, 3, 3)
		| Suite.report("OpenUI native table", tables, 6, 6)
		| Suite.report("OpenUI native calendar", dates, 7, 7)
		| Suite.report("OpenUI native buttons", buttons, 6, 6)
		| Suite.report("OpenUI themes", themes, 5, 5)
		| Suite.report("OpenUI Stack layout", stacks, 4, 4))


func _mount() -> View:
	var view := View.new()
	view.load_remote_images = false
	view.animate = false
	root.add_child(view)
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return view


func _check_callout() -> int:
	var view := _mount()
	view.set_response('root = Stack([transient, persistent])\n$show = true\n'
		+ 'transient = Callout("success", "Saved", "Done", $show)\n'
		+ 'persistent = Callout("info", "Notice", "Stays visible")')
	var transient := view.control_for("transient")
	var persistent := view.control_for("persistent")
	var passed := _expect(transient.is_visible_in_tree() and persistent.is_visible_in_tree(),
		"bound and unbound callouts start visible")
	await create_timer(1.5).timeout
	view.runtime.set_state("$unrelated", true)
	passed += _expect(transient.is_visible_in_tree() and view.snapshot_state().values.get("$show") == true,
		"bound callout remains visible before its timeout")
	await create_timer(1.7).timeout
	passed += _expect(not transient.is_visible_in_tree() and view.snapshot_state().values.get("$show") == false
		and persistent.is_visible_in_tree(), "binding turns false after three seconds while unbound callout stays visible")
	view.free()
	return passed


func _check_buttons() -> int:
	var view := _mount()
	var frame := view.set_response("""
root = Stack([xs, small, medium, large, danger, iconSmall, iconLarge])
xs = Button("Remove", @ToAssistant("Remove"), "primary", "normal", "extra-small")
small = Button("Remove", @ToAssistant("Remove"), "primary", "normal", "small")
medium = Button("Remove", @ToAssistant("Remove"), "primary", "normal", "medium")
large = Button("Remove", @ToAssistant("Remove"), "primary", "normal", "large")
danger = Button("Remove", @ToAssistant("Remove"), "primary", "destructive")
iconSmall = IconButton("Search", Icon("search"), @ToAssistant("Search"), "primary", "extra-small")
iconLarge = IconButton("Search", Icon("search"), @ToAssistant("Search"), "primary", "large")
""")
	var passed := _expect(frame.errors.is_empty(), "button size and type are valid props")
	var previous := Vector2.ZERO
	var increasing := true
	for id: String in ["xs", "small", "medium", "large"]:
		var measured := view.control_for(id).get_combined_minimum_size()
		increasing = increasing and measured.x > previous.x and measured.y > previous.y
		previous = measured
	passed += _expect(increasing, "all four button sizes have increasing minimum widths and heights")
	var icon_small := view.control_for("iconSmall")
	var icon_large := view.control_for("iconLarge")
	passed += _expect(icon_small.get_combined_minimum_size().y < icon_large.get_combined_minimum_size().y,
		"icon button size changes its minimum height")
	var medium := view.control_for("medium") as Button
	var large := view.control_for("large") as Button
	var danger := view.control_for("danger") as Button
	var distinct := true
	for light: bool in [false, true]:
		view.light_theme = light
		for state: StringName in [&"normal", &"hover", &"pressed"]:
			var normal_style := medium.get_theme_stylebox(state) as StyleBoxFlat
			var danger_style := danger.get_theme_stylebox(state) as StyleBoxFlat
			distinct = distinct and danger_style != null and normal_style != null \
				and danger_style.bg_color != normal_style.bg_color
	passed += _expect(distinct, "destructive normal, hover, and pressed fills differ in both palettes")
	var overrides := Theme.new()
	var custom_fill := StyleBoxFlat.new()
	custom_fill.bg_color = Color.DARK_MAGENTA
	overrides.set_stylebox(&"normal", &"OpenUIDestructive", custom_fill)
	view.custom_theme = overrides
	view.runtime.apply_patch('large = Button("Remove", @ToAssistant("Remove"), "primary", "destructive", "large")')
	var applied := large.get_theme_stylebox(&"normal") as StyleBoxFlat
	passed += _expect(view.control_for("large") == large and large.has_theme_stylebox_override(&"normal")
		and applied.bg_color == custom_fill.bg_color and applied.get_margin(SIDE_TOP) > custom_fill.get_margin(SIDE_TOP),
		"a retained sized button applies the destructive style from the host theme")
	view.runtime.apply_patch('large = Button("Remove")')
	passed += _expect(view.control_for("large") == large and not large.has_theme_stylebox_override(&"normal")
		and large.get_combined_minimum_size() == medium.get_combined_minimum_size()
		and large.get_theme_stylebox(&"normal") == medium.get_theme_stylebox(&"normal"),
		"omitting size and type restores the default geometry and style")
	view.free()
	return passed


func _check_themes() -> int:
	var passed := 0
	var view := View.new()
	var overrides := Theme.new()
	overrides.set_color("backdrop", "OpenUIModal", Color.DARK_BLUE)
	overrides.set_constant("width_sm", "OpenUIModal", 300)
	overrides.set_constant("min_height", "OpenUISkeleton", 52)
	overrides.set_font_size("heading", "OpenUIText", 31)
	view.custom_theme = overrides
	view.pending_placeholder = View.PendingPlaceholder.SHIMMER
	view.animate = false
	root.add_child(view)
	view.push('root = Stack([missing])\n')
	view.flush_pending_render()
	var missing := view.control_for("missing")
	passed += _expect(missing is Panel and missing.custom_minimum_size.y == 52
		and missing.get_theme_stylebox("panel") is StyleBoxFlat, "custom size and bundled skeleton style merge")
	view.set_response('root = Modal("Preview", true, [title], "sm")\ntitle = TextContent("Heading", "large")')
	var modal := view.control_for("root")
	var title := view.control_for("title") as RichTextLabel
	var dark := modal.panel.get_theme_stylebox("panel") as StyleBoxFlat
	passed += _expect(modal.backdrop.color == Color.DARK_BLUE and modal.panel.custom_minimum_size.x == 300
		and "[font_size=31]" in title.text, "modal and title consume the configured theme values")
	view.light_theme = true
	var light := modal.panel.get_theme_stylebox("panel") as StyleBoxFlat
	passed += _expect(dark.bg_color != light.bg_color and modal.backdrop.color == Color.DARK_BLUE,
		"palette switch updates a mounted modal and keeps overrides")
	view.custom_theme = null
	passed += _expect(modal.backdrop.color == Palette.LIGHT.get_color("backdrop", "OpenUIModal")
		and "[font_size=23]" in title.text, "clearing overrides restores the bundled values")
	passed += _expect(not overrides.has_stylebox("panel", "PanelContainer")
		and Palette.DARK.get_constant("width_sm", "OpenUIModal") == 360, "merging does not mutate either input")
	view.free()
	return passed


func _check_stacks() -> int:
	var passed := 0
	var view := View.new()
	view.animate = false
	root.add_child(view)
	view.size = Vector2(180, 400)
	# Empty labels keep font metrics from overriding the fixed test sizes.
	var items := 'a = Button("")\nb = Button("")\nc = Button("")'
	view.set_response('root = Stack([a, b], "row", "none", "center", "center")\n' + items)
	var a := view.control_for("a") as Button
	var b := view.control_for("b") as Button
	a.custom_minimum_size = Vector2(40, 44)
	b.custom_minimum_size = Vector2(60, 64)
	await process_frame
	await process_frame
	passed += _expect(a.global_position.is_equal_approx(Vector2(40, 10))
		and b.global_position.is_equal_approx(Vector2(80, 0)), "row centers fixed children on both axes")
	view.set_response('root = Stack([a, b], "row", "none", "end", "end")\n' + items)
	await process_frame
	passed += _expect(view.control_for("a") == a and a.global_position.is_equal_approx(Vector2(80, 20))
		and b.global_position.is_equal_approx(Vector2(120, 0)), "row end-aligns retained children")
	view.set_response('root = Stack([a, b], "row", "none", "stretch", "evenly")\n' + items)
	await process_frame
	passed += _expect(is_equal_approx(a.size.y, 64.0) and is_equal_approx(a.global_position.x, 27.0)
		and is_equal_approx(b.global_position.x, 93.0), "stretch and equal spaces change the actual child rectangles")
	view.set_response('root = Stack([a, b, c], "row", "none", "end", "between", true)\n' + items)
	var c := view.control_for("c") as Button
	c.custom_minimum_size = Vector2(90, 44)
	await process_frame
	await process_frame
	passed += _expect(a.global_position.is_equal_approx(Vector2(0, 20))
		and b.global_position.is_equal_approx(Vector2(40, 0))
		and c.global_position.is_equal_approx(Vector2(0, 64)), "wrapping aligns each line and maps between to start")
	view.free()
	return passed


func _check_modal() -> int:
	var passed := 0
	var view := _mount()
	view.set_response(MODAL_SOURCE)
	var modal := view.control_for("dialog")
	var launch := view.control_for("launch") as Button
	var field := view.control_for("field") as LineEdit
	passed += _expect(not modal.backdrop.visible and not field.is_visible_in_tree(), "bound false keeps modal hidden")
	launch.grab_focus()
	launch.pressed.emit()
	await process_frame
	await process_frame
	passed += _expect(modal.backdrop.visible and root.gui_get_focus_owner() == modal.close_button
		and modal.backdrop.size.is_equal_approx(root.get_visible_rect().size)
		and Rect2(Vector2.ZERO, modal.backdrop.size).get_center().distance_to(modal.panel.get_rect().get_center()) < 2,
		"open action shows full viewport backdrop and centers the panel")
	_key(KEY_TAB)
	passed += _expect(root.gui_get_focus_owner() == field, "Tab focuses the dialog field")
	_key(KEY_TAB)
	await process_frame
	passed += _expect(root.gui_get_focus_owner() == modal.close_button, "Tab wraps within the overlay")
	_key(KEY_ESCAPE)
	passed += _expect(not modal.backdrop.visible and view.runtime.read(view.runtime.frame.root.props.children[1].props.open) == false
		and root.gui_get_focus_owner() == launch, "Escape writes the binding and restores focus")
	launch.pressed.emit()
	modal.close_button.pressed.emit()
	var closed_by_button: bool = not modal.backdrop.visible
	launch.pressed.emit()
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	modal.backdrop.gui_input.emit(click)
	passed += _expect(closed_by_button and not modal.backdrop.visible, "close button and backdrop dismiss reopened modal")
	view.set_response('root = Modal("Default", null, [TextContent("Hidden")])')
	passed += _expect(not view.control_for("root").backdrop.visible, "omitted open value defaults to closed")
	view.set_response('root = Modal("Open", true, [TextContent("Visible")])')
	view.control_for("root").close_button.pressed.emit()
	view.runtime.set_state("unrelated", true)
	var stayed_closed: bool = not view.control_for("root").backdrop.visible
	view.set_response('root = Modal("Fresh response", true, [TextContent("Visible")])')
	passed += _expect(stayed_closed and view.control_for("root").backdrop.visible, "literal dismissal lasts until a fresh response")
	view.free()
	return passed


func _check_table() -> int:
	var passed := 0
	var view := _mount()
	var events: Array[Dictionary] = []
	view.action.connect(func(event: Dictionary) -> void: events.append(event))
	var frame := view.set_response("""
root = Table([Col("Station", ["A", "B", "C", "D", "E", "F", "G", "H", "I", "J", "K"]), Col("Details", [badge, text, action], "action"), Col("Count", [12, 24], "number")])
badge = Tag("Ready")
text = TextContent("North")
action = Button("Open", @ToAssistant("Open station"))
""")
	var table := view.control_for("root") as Table
	await process_frame
	passed += _expect(frame.errors.is_empty() and table.data.size() == 30 and table.page_label.text == "1 / 2"
		and table.previous.disabled and not table.next.disabled, "first page shows 10 rows")
	var action := view.control_for("action") as Button
	passed += _expect(view.control_for("badge") is PanelContainer and view.control_for("text") is RichTextLabel
		and action != null and table.cell_body(7).is_ancestor_of(action), "table can render native component cells")
	if action != null:
		action.pressed.emit()
	passed += _expect(events.size() == 1, "embedded Button can dispatch its action")
	var header := table.grid.get_child(2) as Control
	var number := table.cell_body(2).get_child(0) as Label
	passed += _expect(is_equal_approx(header.position.x, number.get_parent().get_parent().position.x)
		and number.horizontal_alignment == HORIZONTAL_ALIGNMENT_RIGHT, "numeric cells align with their header")
	table.next.pressed.emit()
	passed += _expect(table.page_label.text == "2 / 2" and table.data.size() == 3 and table.data[0] == "K"
		and table.data[1] == null and view.control_for("action") == null and table.next.disabled, "last page pads short columns")
	table.previous.pressed.emit()
	passed += _expect(table.page_label.text == "1 / 2" and view.control_for("action") is Button, "previous restores the first page")
	view.free()
	return passed


func _check_dates() -> int:
	var passed := 0
	var view := _mount()
	view.set_response("""
root = Form("booking", Buttons([submit]), [FormControl("Visit", single), FormControl("Stay", span)])
$visit = "2024-02-28"
single = DatePicker("visit", "single", {required: true}, $visit)
span = DatePicker("stay", "range", null, {from: "2026-12-01", to: "2026-12-12"})
submit = Button("Send", @ToAssistant("Book"))
""")
	var single := view.control_for("single").get_child(0) as Calendar
	var start := view.control_for("span").get_child(0) as Calendar
	var finish := view.control_for("span").get_child(1) as Calendar
	await process_frame
	single.pressed.emit()
	await process_frame
	passed += _expect(single.popup.visible and single.month_label.text == "February 2024"
		and single.popup.gui_get_focus_owner().text == "28", "calendar opens on the bound date")
	single.next.pressed.emit()
	var march := single.month_label.text == "March 2024"
	var compact_height := single.popup.size.y
	var compact := single.days[34].visible and not single.days[35].visible and not single.days[41].visible
	for _month: int in 6:
		single.next.pressed.emit()
	await process_frame
	var expanded := single.month_label.text == "September 2024" and single.days[35].visible and single.popup.size.y > compact_height
	for _month: int in 7:
		single.previous.pressed.emit()
	await process_frame
	passed += _expect(march and compact and expanded and single.month_label.text == "February 2024"
		and not single.days[35].visible and single.popup.size.y == compact_height,
		"month navigation grows and shrinks the popup to match its calendar rows")
	single.popup.hide()
	await process_frame
	single.pressed.emit()
	await process_frame
	_key(KEY_RIGHT)
	var focused := single.popup.gui_get_focus_owner() as Button
	passed += _expect(focused != null and focused.text == "29", "arrow navigation reaches the leap day")
	focused.pressed.emit()
	passed += _expect(not single.popup.visible and single.text == "2024-02-29"
		and view.runtime.read(view.runtime.frame.root.props.fields[0].props.input.props.value) == "2024-02-29",
		"choosing a day updates the ISO binding")
	finish.pressed.emit()
	finish.today.pressed.emit()
	var events: Array[Dictionary] = []
	view.action.connect(func(event: Dictionary) -> void: events.append(event))
	(view.control_for("submit") as Button).pressed.emit()
	var local_today := Time.get_date_string_from_system()
	passed += _expect(start.text == "2026-12-01" and finish.text == local_today and events.size() == 1
		and Suite.subset({"formState": {"booking": {"visit": {"value": "2024-02-29", "componentType": "DatePicker"},
				"stay": {"value": {"from": "2026-12-01", "to": local_today}, "componentType": "DatePicker"}}}},
			events[0]), "range submission preserves both ISO strings and Today uses the local date")
	start.pressed.emit()
	await process_frame
	_key(KEY_ESCAPE)
	await process_frame
	passed += _expect(not start.popup.visible and start.text == "2026-12-01", "Escape closes without selecting")
	view.set_response('root = EditableTable("stock", [{type: "date-single", key: "day"}], [{id: "first", values: ["2026-12-10"]}])')
	var editable := view.control_for("root").get_child(0).get_child(1) as Calendar
	editable.pressed.emit()
	editable.today.pressed.emit()
	passed += _expect(editable.text == local_today and not editable.popup.visible, "editable date cells use the same calendar")
	view.free()
	return passed


func _key(code: int) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	root.push_input(event)


func _expect(condition: bool, description: String) -> int:
	if not condition:
		printerr("FAIL ", description)
	return int(condition)
