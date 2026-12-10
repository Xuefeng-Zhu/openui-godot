extends SceneTree
## Loads the editor preview scene and drives its replay and inspection Controls.

const Scene = preload("../addons/openui/editor/openui_preview.tscn")
const View = preload("../addons/openui/render/openui_view.gd")
const PROGRAM := 'root = Stack([title, bad])\ntitle = TextContent("Preview")\nbad = UnknownComponent()'

var _failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var preview := Scene.instantiate()
	root.add_child(preview)
	var source: TextEdit = preview.get_node("%Source")
	var view: View = preview.get_node("%Preview")
	var step: Button = preview.get_node("%Step")
	var finish: Button = preview.get_node("%Finish")
	var reset: Button = preview.get_node("%Reset")
	var chunk_size: SpinBox = preview.get_node("%ChunkSize")
	var progress: Label = preview.get_node("%Progress")
	var statements: ItemList = preview.get_node("%Statements")
	var diagnostics: Tree = preview.get_node("%Diagnostics")
	var detail: Label = preview.get_node("%DiagnosticDetail")
	_check(step.disabled and finish.disabled and statements.item_count == 0, "empty preview")

	source.text = PROGRAM
	source.text_changed.emit()
	chunk_size.value = PROGRAM.find("\n") + 1
	step.pressed.emit()
	_check(view.runtime != null and view.runtime.frame != null and not view.runtime.frame.final
		and statements.item_count == 1 and statements.get_item_text(0).begins_with("root · value · entry")
		and "Streaming" in progress.text, "step the first statement through the normal view")
	var shell := view.control_for("root")

	finish.pressed.emit()
	var row := diagnostics.get_root().get_first_child()
	_check(view.runtime.frame.final and view.control_for("root") == shell
		and view.control_for("title") is RichTextLabel and statements.item_count == 3
		and step.disabled and finish.disabled and "Complete" in progress.text, "finish on the retained preview")
	_check(row != null and row.get_text(1) == "bad"
		and row.get_metadata(0) == view.runtime.frame.errors[0], "display structured frame diagnostics")
	if row != null:
		row.select(0)
		diagnostics.item_selected.emit()
		_check('"component": "UnknownComponent"' in detail.text, "inspect diagnostic payload")
	else:
		_check(false, "inspect diagnostic payload")

	reset.pressed.emit()
	_check(view.runtime == null and statements.item_count == 0 and diagnostics.get_root().get_first_child() == null
		and not step.disabled and source.text == PROGRAM, "reset preserves pasted source")
	chunk_size.value = PROGRAM.length()
	step.pressed.emit()
	_check(step.text == "Finalize" and not view.runtime.frame.final, "last chunk and finalization are separate steps")
	step.pressed.emit()
	_check(view.runtime.frame.final, "finalize after stepping the last chunk")

	preview.free()
	print("OpenUI editor preview: %d/8 passed" % (8 - _failures))
	quit(0 if _failures == 0 else 1)


func _check(condition: bool, label: String) -> void:
	if not condition:
		_failures += 1
		push_error("Failed: " + label)
