extends VBoxContainer
## Replays pasted source through the same OpenUIView used by the game.

const View = preload("../render/openui_view.gd")
const Model = preload("../lang/openui_model.gd")

@onready var _source: TextEdit = %Source
@onready var _preview: View = %Preview
@onready var _statements: ItemList = %Statements
@onready var _diagnostics: Tree = %Diagnostics
@onready var _detail: Label = %DiagnosticDetail
@onready var _chunk_size: SpinBox = %ChunkSize
@onready var _step_button: Button = %Step
@onready var _finish_button: Button = %Finish
@onready var _progress: Label = %Progress

var _offset := 0
var _complete := false


func _ready() -> void:
	_preview.load_remote_images = false
	_diagnostics.set_column_title(0, "Code")
	_diagnostics.set_column_title(1, "Statement")
	_diagnostics.set_column_title(2, "Message")
	_diagnostics.set_column_expand(0, false)
	_diagnostics.set_column_expand(1, false)
	_diagnostics.set_column_custom_minimum_width(0, 125)
	_diagnostics.set_column_custom_minimum_width(1, 105)
	_diagnostics.item_selected.connect(_show_diagnostic)
	_preview.errors_changed.connect(_show_diagnostics)
	_source.text_changed.connect(reset_replay)
	_step_button.pressed.connect(step_replay)
	_finish_button.pressed.connect(finish_replay)
	var reset_button: Button = %Reset
	reset_button.pressed.connect(reset_replay)
	reset_replay()


func reset_replay() -> void:
	_preview.reset()
	_offset = 0
	_complete = false
	_statements.clear()
	_show_diagnostics([])
	_update_progress()


func step_replay() -> void:
	if _complete or _source.text.strip_edges().is_empty():
		return
	if _offset >= _source.text.length():
		finish_replay()
	else:
		var chunk := _source.text.substr(_offset, int(_chunk_size.value))
		_offset += chunk.length()
		_show_frame(_preview.push(chunk))


func finish_replay() -> void:
	if _complete or _source.text.strip_edges().is_empty():
		return
	var remaining := _source.text.substr(_offset)
	if not remaining.is_empty():
		_preview.push(remaining)
		_offset += remaining.length()
	_complete = true
	_show_frame(_preview.end())


func _show_frame(frame: Model.Result) -> void:
	_preview.flush_pending_render()
	_statements.clear()
	for id: String in frame.statements:
		var statement: Dictionary = frame.statements[id]
		var marker := " · entry" if id == frame.entry else ""
		if id == frame.provisional:
			marker += " · provisional"
		var row := _statements.add_item("%s · %s%s" % [id, statement.kind, marker])
		_statements.set_item_tooltip(row, statement.get("source", ""))
	_show_diagnostics(frame.errors)
	_update_progress()


func _show_diagnostics(errors: Array[Dictionary]) -> void:
	_diagnostics.clear()
	_detail.text = ""
	var diagnostics_root := _diagnostics.create_item()
	for diagnostic: Dictionary in errors:
		var row := _diagnostics.create_item(diagnostics_root)
		row.set_text(0, diagnostic.get("code", ""))
		row.set_text(1, diagnostic.get("statementId", ""))
		row.set_text(2, diagnostic.get("message", ""))
		row.set_tooltip_text(2, diagnostic.get("message", ""))
		row.set_metadata(0, diagnostic)


func _show_diagnostic() -> void:
	var selected := _diagnostics.get_selected()
	if selected != null:
		_detail.text = JSON.stringify(selected.get_metadata(0), "  ")


func _update_progress() -> void:
	var length := _source.text.length()
	var empty := _source.text.strip_edges().is_empty()
	_step_button.disabled = _complete or empty
	_finish_button.disabled = _step_button.disabled
	_step_button.text = "Finalize" if not empty and _offset == length and not _complete else "Step"
	_progress.text = "%d / %d characters · %s" % [_offset, length,
		"Complete" if _complete else ("Ready" if _offset == 0 else "Streaming")]
