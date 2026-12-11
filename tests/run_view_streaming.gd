extends SceneTree
## Exercises retained controls, bundled examples, and every default signature.

const Suite = preload("fixture_suite.gd")
const View = preload("../addons/openui/render/openui_view.gd")
const Library = preload("../addons/openui/lang/openui_library_spec.gd")
const Samples = preload("view_samples.gd")

var _library: Library


func _initialize() -> void:
	call_deferred("_run")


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
	streaming += _check_missing_operand()
	streaming += _check_reused_text()
	var examples: int = await _check_examples()
	var signatures: int = await _check_signatures()
	var status := Suite.report("OpenUI native streaming and links", streaming, 20, 20)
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


func _check_examples() -> int:
	var passed := 0
	for example: String in _library.document.promptOptions.examples:
		var view := _mount()
		var source := example.substr(example.find("\n\n") + 2)
		for offset: int in range(0, source.length(), 59):
			view.push(source.substr(offset, 59))
		var frame := view.end()
		await process_frame
		passed += _expect(view.control_for(frame.entry) != null and frame.errors.is_empty(),
			"%s: %s" % [example.get_slice("\n", 0), frame.errors])
		view.free()
	return passed


func _check_signatures() -> int:
	var passed := 0
	var view := _mount()
	for kind: String in _library.components:
		var source: String = Samples.SAMPLES.get(kind, "")
		var frame := view.set_response("root = " + source)
		await process_frame
		passed += _expect(not source.is_empty() and frame.root != null and frame.root.type == kind
			and frame.errors.is_empty() and view.control_for("root") != null, "%s: %s" % [kind, frame.errors])
		view.reset()
	view.free()
	return passed


func _expect(condition: bool, description: String) -> int:
	if not condition:
		printerr("FAIL ", description)
	return int(condition)
