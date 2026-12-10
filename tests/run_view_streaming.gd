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
	var streaming := _check_streaming()
	var examples: int = await _check_examples()
	var signatures: int = await _check_signatures()
	var status := Suite.report("OpenUI native streaming and links", streaming, 5, 5)
	var example_count: int = _library.document.promptOptions.examples.size()
	status |= Suite.report("OpenUI bundled examples", examples, example_count, 6)
	status |= Suite.report("OpenUI bundled native signatures", signatures, _library.components.size(), 84)
	quit(status)


func _mount() -> View:
	var view := View.new()
	view.library = _library
	view.load_remote_images = false
	view.size = Vector2(1100, 700)
	root.add_child(view)
	return view


func _check_streaming() -> int:
	var passed := 0
	var view := _mount()
	view.push("root = Stack([missing, header, field])\nheader = CardHeader(\"Status\")\n")
	var missing := view.control_for("missing") as Label
	var shell := missing.get_parent() if missing != null else null
	passed += _expect(missing != null and missing.text == "...", "forward reference placeholder")
	var header := view.control_for("header")
	view.push("missing = TextContent(\"Ready\")\nfield = Input(")
	var partial := view.control_for("field") as Label
	passed += _expect(partial != null and partial.text == "...", "incomplete component placeholder")
	passed += _expect(view.control_for("missing") is RichTextLabel and view.control_for("missing").get_parent() == shell,
		"resolved component uses its placeholder's layout node")
	view.push("\"search\")")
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
