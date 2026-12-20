extends SceneTree
## Exercises retained controls, bundled examples, and every default signature.

const Suite = preload("fixture_suite.gd")
const View = preload("../addons/openui/render/openui_view.gd")
const Library = preload("../addons/openui/lang/openui_library_spec.gd")
const Model = preload("../addons/openui/lang/openui_model.gd")
const Samples = preload("view_samples.gd")
const Summary = preload("native_summary.gd")
const Controls = preload("../addons/openui/render/openui_controls.gd")
const Item = preload("../addons/openui/render/openui_render_item.gd")
const CHILD_RUN := "--streaming-test-child"

var _library: Library


func _initialize() -> void:
	if CHILD_RUN in OS.get_cmdline_user_args():
		call_deferred("_run")
	else:
		call_deferred("_run_checked")


func _run_checked() -> void:
	# Godot 4.3 can print script errors and still exit successfully.
	var output: Array = []
	var status := OS.execute(OS.get_executable_path(), ["--headless", "--path",
		ProjectSettings.globalize_path("res://"), "--script", get_script().resource_path, "--", CHILD_RUN],
		output, true)
	var log_text := "".join(output)
	print(log_text.strip_edges())
	for raw_line: String in log_text.split("\n"):
		var line := raw_line.strip_edges()
		if line.begins_with("ERROR:") or line.begins_with("SCRIPT ERROR:") or line.begins_with("USER ERROR:"):
			printerr("FAIL native streaming process logged an engine or script error")
			quit(1)
			return
	quit(0 if status == 0 else 1)


func _run() -> void:
	var view_script: Script = View
	if not view_script.can_instantiate():
		quit(1)
		return
	_library = Library.load_file()
	var streaming := await _check_streaming()
	streaming += await _check_animation()
	streaming += _check_omit()
	streaming += _check_literal_children()
	var nullable := _check_nullable_lists()
	var retained := await _check_tab_focus()
	retained += _check_separators()
	retained += _check_creation_props()
	retained += _check_recovered_edits()
	retained += _check_sparse_tables()
	retained += await _check_card_actions()
	retained += await _check_card_contexts()
	streaming += _check_missing_operand()
	streaming += _check_reused_text()
	streaming += _check_equivalent_subtrees()
	streaming += _check_discarded_defaults()
	var examples: int = await _check_examples()
	var signatures: int = await _check_signatures()
	var status := Suite.report("OpenUI native streaming and links", streaming, 30, 30)
	status |= Suite.report("OpenUI retained native controls", retained, 16, 16)
	status |= Suite.report("OpenUI nullable native lists", nullable, 7, 7)
	var example_count: int = _library.document.promptOptions.examples.size()
	status |= Suite.report("OpenUI bundled examples", examples, example_count, 6)
	status |= Suite.report("OpenUI bundled native signatures", signatures, _library.components.size(), 84)
	quit(status)


func _mount() -> View:
	var view := View.new()
	view.library = _library
	view.load_remote_images = false
	view.animate = false
	view.size = Vector2(1100, 700)
	root.add_child(view)
	return view


func _check_discarded_defaults() -> int:
	var prefix := '$draft = "stray"\n'
	var fenced := '```openui-lang\nroot = TextContent("[" + $draft + "]")\n```'
	var source := prefix + fenced
	var batch := _mount()
	batch.set_response(source)
	var expected := batch.snapshot_state()
	var batch_label := batch.control_for("root") as RichTextLabel
	var differing := PackedStringArray()
	for split: int in range(1, source.length()):
		var view := _mount()
		view.push(source.left(split))
		view.flush_pending_render()
		var durable: bool = view.snapshot_state().values.is_empty()
		view.push(source.substr(split))
		view.end()
		var label := view.control_for("root") as RichTextLabel
		if not durable or label == null or label.get_parsed_text() != "[]" or view.snapshot_state() != expected:
			differing.append(str(split))
		view.free()
	var passed := _expect(source.length() - 1 == 73 and batch_label != null
		and batch_label.get_parsed_text() == "[]" and differing.is_empty(),
		"discarded prefix matches batch at all 73 splits (differing: %s)" % ", ".join(differing))
	batch.free()

	var typed := _mount()
	typed.push(prefix + 'root = Input("draft", null, null, null, $draft)\n')
	typed.flush_pending_render()
	var input := typed.control_for("root") as LineEdit
	if input != null:
		input.text_changed.emit("typed")
	typed.push(fenced)
	typed.end()
	passed += _expect(input != null and typed.snapshot_state().values == {"$draft": "typed"}
		and (typed.control_for("root") as RichTextLabel).get_parsed_text() == "[typed]",
		"discarded defaults preserve user-entered values")
	typed.free()

	var restored := _mount()
	restored.restore_state({"values": {"$draft": "restored"}})
	restored.push(prefix)
	restored.push(fenced)
	restored.end()
	passed += _expect(restored.snapshot_state().values == {"$draft": "restored"}
		and (restored.control_for("root") as RichTextLabel).get_parsed_text() == "[restored]",
		"discarded defaults preserve restored values")
	restored.free()
	return passed


func _check_streaming() -> int:
	var passed := 0
	var view := _mount()
	view.pending_placeholder = View.PendingPlaceholder.SHIMMER
	view.push("root = Stack([missing, header, field])\nheader = CardHeader(\"Status\")\n")
	view.push("")
	passed += _expect(view._frame_number == 0, "pushes in one frame defer reconciliation")
	await process_frame
	await process_frame
	passed += _expect(view._frame_number == 1, "multiple pushes reconcile once")
	var missing := view.control_for("missing") as Panel
	var shell := missing.get_parent() if missing != null else null
	passed += _expect(missing != null and missing.get_theme_stylebox("panel") is StyleBoxFlat and missing.material == null, "forward reference placeholder")
	var header := view.control_for("header")
	view.push("missing = TextContent(\"Ready\")\nfield = Input(")
	await process_frame
	await process_frame
	var partial := view.control_for("field") as Panel
	passed += _expect(partial != null and partial.visible, "incomplete component placeholder")
	passed += _expect(view.control_for("missing") is RichTextLabel and view.control_for("missing").get_parent() == shell,
		"resolved component uses its placeholder's layout node")
	view.push("\"search\")")
	await process_frame
	await process_frame
	var input := view.control_for("field") as LineEdit
	if input != null:
		input.text = "oak"
		input.text_changed.emit(input.text)
	view.end()
	passed += _expect(header != null and is_same(header, view.control_for("header")) and input != null
		and is_same(input, view.control_for("field")) and input.text == "oak", "retained controls and user text across chunks and end")
	var events: Array[Dictionary] = []
	view.action.connect(func(event: Dictionary) -> void: events.append(event))
	view.set_response('root = TextContent("[Docs](https://example.org)")')
	var link := view.control_for("root") as RichTextLabel
	if link != null:
		link.meta_clicked.emit("https://example.org")
	passed += _expect(link != null and "[url=https://example.org]" in link.text and events.size() == 1
		and Suite.subset({"type": "open_url", "params": {"url": "https://example.org"}}, events[0]), "Markdown link event")
	view.free()
	return passed


func _check_animation() -> int:
	var view := _mount()
	view.animate = true
	view.pending_placeholder = View.PendingPlaceholder.SHIMMER
	view.push('root = Stack([title])')
	await process_frame
	await process_frame
	var placeholder := view.control_for("title") as Panel
	var passed := _expect(placeholder != null and placeholder.material is ShaderMaterial,
		"animated placeholder has a shimmer material")
	await create_timer(0.2).timeout
	view.push('\ntitle = TextContent("Ready")')
	await process_frame
	await process_frame
	var title := view.control_for("title") as RichTextLabel
	passed += _expect(title != null and title.modulate.a < 1.0 and title.position.y > 0.0,
		"newly resolved Control fades and slides in")
	await create_timer(0.2).timeout
	passed += _expect(title != null and is_equal_approx(title.modulate.a, 1.0)
		and is_zero_approx(title.position.y), "reveal settles at the container layout position")
	view.free()
	return passed


func _check_omit() -> int:
	var view := _mount()
	var passed := 0
	for animated: bool in [false, true]:
		view.reset()
		view.animate = animated
		view.push("root = ")
		view.flush_pending_render()
		passed += _expect(view.control_for("root") == null, "default omits unresolved root")
		view.push('Stack([missing, field])\nfield = Input(')
		view.flush_pending_render()
		passed += _expect(view.control_for("root") != null and view.control_for("missing") == null
			and view.control_for("field") == null, "default omits unresolved slots and incomplete field")
	view.free()
	return passed


func _check_literal_children() -> int:
	var view := _mount()
	view.push('root = Stack(["badge", null, [42, missing, false], TextContent("tail")])')
	view.flush_pending_render()
	var stack := view.control_for("root")
	var texts := PackedStringArray()
	if stack != null:
		for shell: Node in stack.get_child(0).get_children():
			var control := shell.get_child(1)
			if control is Label:
				texts.append(control.text)
			elif control is RichTextLabel:
				texts.append(control.get_parsed_text())
	var passed := _expect(texts == PackedStringArray(["badge", "42", "false", "tail"]),
		"Stack displays text, numbers and booleans in order and omits null and pending children")
	view.free()
	return passed


func _check_nullable_lists() -> int:
	var cases := {
		"TagBlock": {"source": 'TagBlock(["A",null,"B"])',
			"prop": "tags", "native_type": "RichTextLabel", "expected": ["A", "B"]},
		"ImageGallery": {"source": 'ImageGallery([{src:"https://example.org/a.jpg",alt:"A"},null,'
			+ '{src:"https://example.org/b.jpg",alt:"B"}])',
			"prop": "images", "native_type": "TextureRect", "expected": ["A", "B"]},
		"Slider": {"source": 'Slider("score","discrete",0,10,1,[1,null,3],"Scores")',
			"prop": "defaultValue", "native_type": "HSlider", "expected": [1.0, 3.0]},
	}
	var passed := 0
	for kind: String in cases:
		var test: Dictionary = cases[kind]
		var view := _mount()
		var frame := view.push('root = Stack([block,TextContent("OK")])\nblock = ' + test.source)
		view.flush_pending_render()
		passed += _check_nullable_frame(view, frame, kind, test, "before end")
		frame = view.end()
		passed += _check_nullable_frame(view, frame, kind, test, "after end")
		if kind == "Slider":
			var block := view.control_for("block")
			var sliders := block.find_children("*", "HSlider", true, false) if block != null else []
			if sliders.size() == 2:
				var second := sliders[1] as HSlider
				second.value = 4
			var caption := block.get_child(0) as Label if block != null and block.get_child_count() > 0 else null
			passed += _expect(_nullable_contents(block, "HSlider") == [1.0, 4.0]
				and caption != null and caption.text == "Scores  1,4"
				and view.runtime.frame.errors.is_empty(), "editing the second slider displays [1,4]")
		view.free()
	return passed


func _check_nullable_frame(view: View, frame: Model.Result, kind: String, test: Dictionary, stage: String) -> int:
	var values: Variant = null
	if frame.root != null and not frame.root.props.children.is_empty():
		var block: Variant = frame.root.props.children[0]
		if block is Model.Element and block.type == kind:
			values = block.props.get(test.prop)
	var stack := view.control_for("root")
	var siblings := stack.find_children("*", "RichTextLabel", true, false) if stack != null else []
	var ok_visible := false
	for label: RichTextLabel in siblings:
		if label.is_visible_in_tree() and label.get_parsed_text() == "OK":
			ok_visible = true
			break
	return _expect(frame.errors.is_empty() and values is Array and values.size() == 3 and values[1] == null
		and ok_visible and _nullable_contents(view.control_for("block"), test.native_type) == test.expected,
		"%s renders two items and the OK sibling with null preserved in the data %s" % [kind, stage])


func _nullable_contents(block: Control, native_type: String) -> Array:
	var contents: Array = []
	if block != null:
		for native: Control in block.find_children("*", native_type, true, false):
			if not native.is_visible_in_tree():
				contents.append(null)
			elif native is RichTextLabel:
				contents.append(native.get_parsed_text())
			elif native is TextureRect:
				var alt := native.get_child(0) as Label
				contents.append(alt.text if alt.is_visible_in_tree() else null)
			elif native is HSlider:
				contents.append(native.value)
	return contents


func _check_missing_operand() -> int:
	var view := _mount()
	view.push('root = TextContent("Total: " + ')
	view.flush_pending_render()
	var label := view.control_for("root") as RichTextLabel
	var passed := _expect(label != null and label.get_parsed_text() == "Total: ",
		"streaming renders the text before a missing right operand")
	view.push(")")
	var final := view.end()
	passed += _expect(label != null and view.control_for("root") == label
		and label.get_parsed_text() == "Total: " and final.errors.size() == 1
		and final.errors[0].code == "missing-operand" and final.errors[0].statementId == "root",
		"final recovery keeps the Control and reports the missing right operand")
	view.free()
	return passed


func _check_reused_text() -> int:
	var view := _mount()
	view.push('root = Stack([title, tail])\n$title = "Waiting"\ntitle = TextContent($title, "large")\n')
	view.flush_pending_render()
	var label := view.control_for("title") as RichTextLabel
	view.push('tail = TextContent("Ready")\n')
	view.end()
	var passed := _expect(label != null and view.control_for("title") == label
		and label.get_parsed_text() == "Waiting" and view.control_for("tail") != null,
		"unchanged text retains its Control while a sibling mounts")
	view.runtime.set_state("$title", "Done")
	passed += _expect(label != null and view.control_for("title") == label and label.get_parsed_text() == "Done",
		"evaluated text changes on the retained Control")
	var theme := Theme.new()
	theme.set_font_size("heading", "OpenUIText", 41)
	theme.set_constant("gap_m", "OpenUILayout", 19)
	view.custom_theme = theme
	var body := view.control_for("root").get_child(0) as VBoxContainer
	passed += _expect(label != null and "[font_size=41]" in label.text and body.get_theme_constant("separation") == 19,
		"theme changes refresh unchanged text and layout props")
	view.free()
	return passed


func _check_equivalent_subtrees() -> int:
	var view := _mount()
	var events: Array[Dictionary] = []
	view.action.connect(func(event: Dictionary) -> void: events.append(event))
	view.push('''
root = Stack($swap ? [other, card, form, tail] : [card, other, form, tail])
card = Card([heading])
other = Card([heading])
heading = TextContent($title, "large")
$title = "Stable"
$swap = false
form = Form("notes", buttons, [FormControl("Note", entry)])
entry = Input("note", null, null, {required: true}, $note)
buttons = Buttons([submit])
submit = Button("Send")
''')
	view.flush_pending_render()
	var heading := view.control_for("heading") as RichTextLabel
	var submit := view.control_for("submit") as Button
	var mounted_heading: Model.Element = view._by_id["heading"].element
	view.push('tail = TextContent("New")')
	view.flush_pending_render()
	var current_heading: Model.Element = view.runtime.frame.root.props.children[0].props.children[0]
	var passed := _expect(current_heading != mounted_heading and view._by_id["heading"].element == mounted_heading
		and view.control_for("heading") == heading,
		"an equivalent subtree skips descendant reconciliation and keeps ID lookups")
	view.end()
	passed += _expect(view._by_id["heading"].element != mounted_heading and not submit.disabled,
		"finalization refreshes retained Controls")
	var entry := view.control_for("entry") as LineEdit
	var mounted_submit: Model.Element = view._by_id["submit"].element
	entry.text_submitted.emit(entry.text)
	passed += _expect(events.is_empty() and not view.runtime.field_errors("notes").is_empty(),
		"a cached submitter still validates registered fields")
	view.runtime.set_state("$note", "Ada")
	entry.text_submitted.emit(entry.text)
	var expected := {"formName": "notes", "formState": {"notes": {"note": {"value": "Ada", "componentType": "input"}}}}
	passed += _expect(view._by_id["submit"].element == mounted_submit and entry.text == "Ada"
		and events.size() == 1 and Suite.subset(expected, events[0]),
		"live fields and cached submitters keep scoped submission working")
	var theme := Theme.new()
	theme.set_font_size("heading", "OpenUIText", 42)
	view.custom_theme = theme
	passed += _expect(view.control_for("heading") == heading and "[font_size=42]" in heading.text,
		"theme changes invalidate cached descendant updates")
	var other := view.control_for("other")
	var card := view.control_for("card")
	view.runtime.set_state("$swap", true)
	passed += _expect(view.control_for("other") == other and card.is_ancestor_of(heading)
		and other.is_ancestor_of(view.control_for("heading")),
		"reordered equivalent subtrees retain Controls and return the first matching descendant")
	view.set_response('root = Stack([tail])\ntail = TextContent("New")')
	passed += _expect(view.control_for("heading") == null and view.control_for("submit") == null,
		"removed subtrees clear descendant lookups")
	view.free()
	return passed


func _check_tab_focus() -> int:
	var view := _mount()
	view.push('root = Tabs([TabItem("one","Summary",[entry]),TabItem("two","Details",[Input("other")])])\n'
		+ 'entry = Input("name")\n')
	view.flush_pending_render()
	await process_frame
	var tabs := view.control_for("root") as TabContainer
	var input := view.control_for("entry") as LineEdit
	var passed := _expect(tabs != null and input != null and tabs.current_tab == 0
		and tabs.get_tab_title(0) == "Summary" and tabs.get_tab_control(0).find_children("*", "Label", true, false)
			.all(func(label: Label) -> bool: return label.text not in ["one", "Summary"]), "only tab content in body")
	if tabs != null and input != null:
		tabs.current_tab = 0
		input.grab_focus()
		for letter: String in ["a", "b"]:
			var event := InputEventKey.new()
			event.pressed = true
			event.keycode = KEY_A if letter == "a" else KEY_B
			event.unicode = letter.unicode_at(0)
			root.push_input(event)
			event.pressed = false
			root.push_input(event)
			await process_frame
		view.push('extra = TextContent("Unrelated")')
		view.flush_pending_render()
		view.end()
		passed += _expect(tabs.current_tab == 0 and input.has_focus() and input.text == "ab"
			and view.control_for("entry") == input, "typing, unrelated chunks and end retain tab focus")
	view.free()
	return passed


func _check_separators() -> int:
	var view := _mount()
	var source := 'root = Separator("vertical")'
	var batch := view.set_response(source)
	var matches := view.control_for("root") is VSeparator
	for split: int in range(1, source.length()):
		view.reset()
		view.push(source.left(split))
		view.flush_pending_render()
		view.push(source.substr(split))
		view.flush_pending_render()
		var final := view.end()
		matches = matches and final.summary() == batch.summary() and view.control_for("root") is VSeparator
	view.free()
	return _expect(matches, "vertical separator matches batch at every split")


func _check_creation_props() -> int:
	var view := _mount()
	view.set_response('root = Stack([rule, save])\nrule = Separator()\nsave = Button("Save")')
	var first_rule := view.control_for("rule")
	var save := view.control_for("save")
	var rule_item: Item = view._by_id["rule"]
	var vertical := Model.Element.new("Separator", {"orientation": "vertical"}, "rule")
	var relabeled := Model.Element.new("Button", {"label": "Store"}, "save")
	var reported := Controls.needs_rebuild(rule_item, vertical) \
		and not Controls.needs_rebuild(view._by_id["save"], relabeled) \
		and not Controls.needs_rebuild(rule_item, Model.Element.new("Separator", {"orientation": "horizontal"}, "rule"))
	view.begin_edit()
	view.push('root = Stack([rule, save])\nrule = Separator("vertical")\nsave = Button("Store")')
	view.end()
	var rebuilt: bool = first_rule is HSeparator and view.control_for("rule") is VSeparator \
		and view.control_for("save") == save and save.text == "Store"
	view.free()
	return _expect(reported and rebuilt, "creation-time props rebuild only the affected control")


func _check_recovered_edits() -> int:
	var passed := 0
	for tail: String in ['"old"', '"old', "'old"]:
		var view := _mount()
		view.push('root = Stack([title])\ntitle = TextContent(' + tail)
		view.end()
		var old := view.control_for("title") as RichTextLabel
		var editing := view.begin_edit()
		view.push('root = Stack([title, more])\nmore = TextContent("new")')
		var buffered := view.control_for("more") == null and old != null and old.get_parsed_text() == "old"
		var final := view.end()
		var more := view.control_for("more") as RichTextLabel
		passed += _expect(editing and buffered and final.errors.is_empty() and final.unresolved.is_empty()
			and view.control_for("title") == old and more != null and more.get_parsed_text() == "new",
			"append after recovered tail " + tail)
		view.free()
	return passed


func _check_sparse_tables() -> int:
	var passed := 0
	for sparse: bool in [false, true]:
		var view := _mount()
		var columns := '[null,{type:"text"}]' if sparse else '[{type:"text"}]'
		var values := '["skip","OK"]' if sparse else '["OK"]'
		view.push('root = Stack([table,sibling])\nsibling = TextContent("Kept")\n'
			+ 'table = EditableTable("test",' + columns + ',[null,{id:"a",values:' + values + '}])')
		view.flush_pending_render()
		var frame := view.end()
		var cells := view.find_children("*", "LineEdit", true, false)
		var valid: bool = cells.size() == 1 and cells[0].text == "OK"
		if valid:
			cells[0].text_changed.emit("Edited")
			var rows: Array = view.runtime.read_field(view._by_id.table.field)
			valid = rows[0] == null and rows[1].values == (["skip", "Edited"] if sparse else ["Edited"])
		passed += _expect(valid and frame.errors.is_empty() and view.control_for("sibling") != null,
			"null entries skipped without shifting editable coordinates")
		view.free()
	return passed


func _check_card_actions() -> int:
	var view := _mount()
	var events: Array = []
	view.action.connect(func(event: Dictionary) -> void: events.append(event))
	view.push('root = ContextCardBlock([a,b],"grid",true,@ToAssistant("Choose","Details"))\n'
		+ 'a = ContextCardItem("x","First")\nb = ContextCardItem("y","Second","Body")')
	view.flush_pending_render()
	var cards := view.find_children("*", "Button", true, false)
	var passed := 0
	if cards.size() == 2:
		var button := cards[1] as Button
		button.pressed.emit()
		passed += _expect(button.disabled and events.is_empty(), "card actions disabled until end")
		view.end()
		await process_frame
		await process_frame
		button.grab_focus()
		for down: bool in [true, false]:
			var key := InputEventKey.new()
			key.keycode = KEY_ENTER
			key.pressed = down
			root.push_input(key)
		var keyboard := events.size() == 1
		for down: bool in [true, false]:
			var click := InputEventMouseButton.new()
			click.button_index = MOUSE_BUTTON_LEFT
			click.position = button.get_global_rect().get_center()
			click.pressed = down
			root.push_input(click, true)
		passed += _expect(keyboard and events.size() == 2 and events[0].params == events[1].params
			and events[0].params.context.begins_with("Details\nSelected item: ")
			and '"itemIndex":1' in events[0].params.context and '"itemId":"y"' in events[0].params.context
			and view.control_for("root").get_child_count() == 2, "one contextual event per activation")
	view.free()
	return passed


const CARD_CONTEXTS := {
	'SnippetCardBlock([a, a],"grid",true,@ToAssistant("Pick"))\na = SnippetCardItem("s1", IconText(Icon("check"), null, null, "Ready", "All set"), Text("text", "42"))':
		'{"itemIndex":0,"itemId":"s1","itemTitle":"Ready","itemSubtitle":"All set","itemValue":"42"}',
	'OverviewCardBlock([a, a],"grid",true,@ToAssistant("Pick"))\na = OverviewCardItem("o1", Text("text", "Stock", "In units"), MetricIndicatorInline("42"))':
		'{"itemIndex":0,"itemId":"o1","itemTitle":"Stock","itemSubtitle":"In units","itemMetricValue":"42"}',
	'CompositeCardBlock([a, a],"grid",true,@ToAssistant("Pick"))\na = CompositeCardItem("c1", ImageText("https://example.org/a.jpg", "Oak photo", "Oak", "North park"), [Text("text", "A"), Text("text", "B")], {price: BoldText("number", "$5"), button: Button("Visit")})':
		'{"itemIndex":0,"itemId":"c1","itemHeaderTitle":"Oak","itemHeaderSubtitle":"North park","itemHeaderAlt":"Oak photo","itemBodyCount":2,"itemFooterPrice":"$5","itemFooterButtonLabel":"Visit"}',
	'VisualCardBlock([a, a],"grid",true,@ToAssistant("Pick"))\na = VisualCardItem(BoldText("text", "Oak", "Tall"), "v1", "https://example.org/oak.jpg", Tag("New"), "Oak tree")':
		'{"itemIndex":0,"itemId":"v1","itemTag":"New","itemBody":"Oak","itemBodySubtext":"Tall","itemBgImageSrc":"https://example.org/oak.jpg","itemBgImageAlt":"Oak tree"}',
	'ContextCardBlock([a, a],"grid",true,@ToAssistant("Pick"))\na = ContextCardItem("x", Tag("Hot"), "Body", "gray")':
		'{"itemIndex":0,"itemId":"x","itemTitle":"Hot","itemBody":"Body","itemBgColor":"gray"}',
}


func _check_card_contexts() -> int:
	var passed := 0
	for source: String in CARD_CONTEXTS:
		var view := _mount()
		var events: Array = []
		view.action.connect(func(event: Dictionary) -> void: events.append(event))
		view.set_response("root = " + source)
		await process_frame
		var cards := view.control_for("root").find_children("*", "Button", true, false) \
			.filter(func(button: Button) -> bool: return button.tooltip_text == "Select card 1")
		if cards.size() == 1:
			cards[0].pressed.emit()
			await process_frame
		var context: String = events[0].params.get("context", "") if events.size() == 1 else ""
		passed += _expect(context == "Selected item: " + CARD_CONTEXTS[source],
			"%s context: %s" % [source.get_slice("(", 0), context])
		view.free()
	return passed


func _check_examples() -> int:
	var passed := 0
	for example: String in _library.document.promptOptions.examples:
		var view := _mount()
		var source := example.substr(example.find("\n\n") + 2)
		for offset: int in range(0, source.length(), 59):
			view.push(source.substr(offset, 59))
			view.flush_pending_render()
		var frame := view.end()
		await process_frame
		var streamed := Summary.text(view.control_for(frame.entry))
		view.free()
		var batch := _mount()
		batch.set_response(source)
		await process_frame
		var direct := Summary.text(batch.control_for(frame.entry))
		batch.free()
		passed += _expect(not streamed.is_empty() and streamed == direct and frame.errors.is_empty(),
			"%s: %s\nstreamed:\n%s\nbatch:\n%s" % [example.get_slice("\n", 0), frame.errors, streamed, direct])
	return passed


# These data components are presented as captions when mounted outside their parent.
const CAPTION_SAMPLES := ["Col", "Series", "Slice", "ScatterSeries", "Point", "SelectItem",
	"CheckBoxItem", "RadioItem", "SwitchItem", "ChipItem", "OptionCard"]


func _sample_control(view: View, kind: String) -> bool:
	var control := view.control_for("root")
	return control != null and _has_fragments(control, kind) and _sample_shape(view, control, kind)


## Requires each expected fragment of the native summary, in order.
func _has_fragments(control: Control, kind: String) -> bool:
	var fragments: Array = Samples.EXPECTED.get(kind, [])
	var summary := Summary.text(control)
	var at := 0
	for fragment: String in fragments:
		var found := summary.find(fragment, at)
		if found < 0:
			printerr("FAIL %s: missing %s in\n%s" % [kind, fragment.c_escape(), summary])
			return false
		at = found + fragment.length()
	return not fragments.is_empty()


func _sample_shape(view: View, control: Control, kind: String) -> bool:
	match kind:
		"Button": return control is Button and control.text == "Save"
		"Input": return control is LineEdit and control.placeholder_text == "Full name"
		"Select": return control is OptionButton and control.item_count >= 2
		"TextContent": return control is RichTextLabel and "Update" in control.get_parsed_text()
		"Tabs": return control is TabContainer and control.current_tab == 0 and control.get_tab_count() == 2
		"TabItem", "AccordionItem":
			return _nullable_contents(control, "RichTextLabel") == (["Summary"] if kind == "TabItem" else [null]) \
				and control.find_children("*", "Label", true, false).is_empty()
		"ContextCardBlock": return control is GridContainer and control.get_child_count() == 2
		"Separator": return control is HSeparator
		"Card": return control is PanelContainer
		"FormControl": return control is VBoxContainer and view._by_id["root"].body == control
	var caption: Label = view._by_id["root"].extra.get("caption")
	if kind in CAPTION_SAMPLES:
		return caption != null and not caption.text.is_empty()
	return caption == null


func _check_signatures() -> int:
	var passed := 0
	var view := _mount()
	for kind: String in _library.components:
		var source: String = Samples.SAMPLES.get(kind, "")
		var frame := view.set_response("root = " + source)
		await process_frame
		passed += _expect(not source.is_empty() and frame.root != null and frame.root.type == kind
			and frame.errors.is_empty() and _sample_control(view, kind), "%s: %s" % [kind, frame.errors])
		view.reset()
	view.free()
	return passed


func _expect(condition: bool, description: String) -> int:
	if not condition:
		printerr("FAIL ", description)
	return int(condition)
