extends SceneTree
## Times parsing/evaluation and native reconciliation of one recorded gallery delta.

const Gallery = preload("../examples/gallery/gallery.gd")
const View = preload("../addons/openui/render/openui_view.gd")

const WARMUP := 2
const RUNS := 7


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var source := FileAccess.get_file_as_string(Gallery.RESPONSE)
	if source.is_empty():
		printerr("Gallery benchmark input is empty")
		quit(1)
		return
	var push_times: Array[int] = []
	var render_times: Array[int] = []
	var total_times: Array[int] = []
	for run: int in WARMUP + RUNS:
		var view := View.new()
		view.animate = false
		view.load_remote_images = false
		root.add_child(view)
		view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		for offset: int in range(0, source.length(), Gallery.CHUNK_SIZE):
			var start := Time.get_ticks_usec()
			view.push(source.substr(offset, Gallery.CHUNK_SIZE))
			var pushed := Time.get_ticks_usec()
			# Flush the scheduled render here to time it without including frame waits.
			view.flush_pending_render()
			var rendered := Time.get_ticks_usec()
			if run >= WARMUP:
				push_times.append(pushed - start)
				render_times.append(rendered - pushed)
				total_times.append(rendered - start)
			await process_frame
		var frame := view.end()
		if frame.root == null or not frame.errors.is_empty():
			printerr("Gallery benchmark failed to render: ", frame.errors)
			quit(1)
			return
		view.free()
	print("Gallery: %d deltas (%d runs, %d-character chunks)" % [render_times.size(), RUNS, Gallery.CHUNK_SIZE])
	_report("Parse/evaluate", push_times)
	_report("Native reconciliation", render_times)
	_report("Total", total_times)
	quit()


func _report(label: String, samples: Array[int]) -> void:
	samples.sort()
	var median := (samples[floori((samples.size() - 1) * 0.5)] + samples[floori(samples.size() * 0.5)]) * 0.5
	var p95 := samples[ceili(samples.size() * 0.95) - 1]
	print("%s median %.3f ms, p95 %.3f ms" % [label, median / 1000.0, p95 / 1000.0])
