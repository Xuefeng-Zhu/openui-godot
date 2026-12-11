extends SceneTree
## Profiles the main-thread path through push() and Chat Completions SSE bursts.

const Gallery = preload("../examples/gallery/gallery.gd")
const Client = preload("../addons/openui/llm/openui_client.gd")
const Transport = preload("../addons/openui/llm/openui_http_transport.gd")
const View = preload("../addons/openui/render/openui_view.gd")

const WARMUP := 2
const RUNS := 7
const BURST_SIZE := 8
const LABEL_COUNT := 160
const LABEL_WINDOW := 40

class ReplayTransport extends Transport:
	var packet: Dictionary = {}

	func start(_host: String, _port: int, _tls: TLSOptions, _path: String, _headers: PackedStringArray,
			_body: String, _proxy_host: String, _proxy_port: int) -> Error:
		return OK

	func poll() -> Dictionary:
		var received := packet
		packet = {}
		return received

	func close() -> void:
		packet = {}


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var source := FileAccess.get_file_as_string(Gallery.RESPONSE)
	if source.is_empty():
		printerr("Gallery benchmark input is empty")
		quit(1)
		return
	var chunks := PackedStringArray()
	for offset: int in range(0, source.length(), Gallery.CHUNK_SIZE):
		chunks.append(source.substr(offset, Gallery.CHUNK_SIZE))
	print("Gallery: %d deltas per run (%d measured runs, up to %d characters per delta)" % [
		chunks.size(), RUNS, Gallery.CHUNK_SIZE])
	var normal := await _measure(chunks, false)
	var burst := await _measure(chunks, true)
	print("Large tree: %d streamed labels (%d measured runs)" % [LABEL_COUNT, RUNS])
	var large := await _measure(_label_chunks(), false, true)
	quit(0 if normal and burst and large else 1)


func _label_chunks() -> PackedStringArray:
	var ids := PackedStringArray()
	var definitions := PackedStringArray()
	for index: int in LABEL_COUNT:
		var id := "label%d" % index
		ids.append(id)
		definitions.append('%s = TextContent("Label %d")\n' % [id, index])
	return PackedStringArray(["root = Stack([%s])\n" % ", ".join(ids)]) + definitions


func _measure(chunks: PackedStringArray, use_sse: bool, large_tree := false) -> bool:
	var ingest_times: Array[float] = []
	var render_times: Array[float] = []
	var frame_times: Array[float] = []
	var delta_times: Array[float] = []
	var first_controls: Array[float] = []
	var group_size := BURST_SIZE if use_sse else 1
	var packets: Array[PackedByteArray] = []
	if use_sse:
		for offset: int in range(0, chunks.size(), group_size):
			var events := PackedStringArray()
			for chunk: String in chunks.slice(offset, offset + group_size):
				var payload := {"choices": [{"delta": {"content": chunk}}]}
				events.append("data: %s\n\n" % JSON.stringify(payload))
			packets.append("".join(events).to_utf8_buffer())
	for run: int in WARMUP + RUNS:
		var view := View.new()
		view.animate = false
		view.load_remote_images = false
		root.add_child(view)
		view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var client: Client
		var transport: ReplayTransport
		if use_sse:
			client = Client.new()
			transport = ReplayTransport.new()
			client.model = "gallery-replay"
			client.transport_factory = func() -> Transport: return transport
			root.add_child(client)
			if client.start([{"role": "user", "content": "Replay the gallery"}], view) != OK:
				printerr("Could not start benchmark transport")
				return false
			client.set_process(false)
		var time_to_first := 0
		var found_control := false
		for offset: int in range(0, chunks.size(), group_size):
			var start := Time.get_ticks_usec()
			if use_sse:
				@warning_ignore("integer_division")
				transport.packet = {"status": 200, "bytes": packets[offset / group_size]}
				client._process(0.0)
			else:
				view.push(chunks[offset])
			var ingested := Time.get_ticks_usec()
			view.flush_pending_render()
			var rendered := Time.get_ticks_usec()
			var elapsed := rendered - start
			if not found_control:
				time_to_first += elapsed
				found_control = view.control_for("root") != null
			if run >= WARMUP:
				ingest_times.append(ingested - start)
				render_times.append(rendered - ingested)
				frame_times.append(elapsed)
				var count := mini(group_size, chunks.size() - offset)
				for _delta: int in count:
					delta_times.append(float(elapsed) / count)
			await process_frame
		if use_sse:
			transport.packet = {"bytes": "data: [DONE]\n\n".to_utf8_buffer()}
			client._process(0.0)
			client.free()
		else:
			view.end()
		var frame := view.runtime.frame
		if not found_control or not frame.final or frame.root == null or not frame.errors.is_empty():
			printerr("Benchmark failed to render: ", frame.errors)
			view.free()
			return false
		if large_tree:
			var last := view.control_for("label%d" % (LABEL_COUNT - 1)) as RichTextLabel
			if frame.root.props.children.size() != LABEL_COUNT or last == null:
				printerr("Large tree benchmark did not mount the complete response")
				view.free()
				return false
		if run >= WARMUP:
			first_controls.append(time_to_first)
		view.free()
	print("%s (%d frames, %d deltas)" % [
		"SSE bursts of up to %d deltas" % BURST_SIZE if use_sse else "Direct push",
		frame_times.size(), delta_times.size()])
	_report("Time to first Control", first_controls)
	_report("Ingest per frame", ingest_times)
	_report("Reconcile per frame", render_times)
	_report("Total per frame", frame_times)
	_report("Total per delta (amortized within a burst)" if use_sse else "Total per delta", delta_times)
	if large_tree:
		_report_label_windows(frame_times, "Total")
		_report_label_windows(render_times, "Reconcile")
	return true


func _report_label_windows(samples: Array[float], label: String) -> void:
	var early: Array[float] = []
	var late: Array[float] = []
	for run: int in RUNS:
		var start := run * (LABEL_COUNT + 1)
		early.append_array(samples.slice(start + 1, start + 1 + LABEL_WINDOW))
		late.append_array(samples.slice(start + 1 + LABEL_COUNT - LABEL_WINDOW, start + 1 + LABEL_COUNT))
	_report("%s first %d labels" % [label, LABEL_WINDOW], early)
	_report("%s last %d labels" % [label, LABEL_WINDOW], late)


func _report(label: String, samples: Array[float]) -> void:
	samples.sort()
	var median := (samples[floori((samples.size() - 1) * 0.5)] + samples[floori(samples.size() * 0.5)]) * 0.5
	var p95 := samples[ceili(samples.size() * 0.95) - 1]
	print("  %s p50 %.3f ms, p95 %.3f ms" % [label, median / 1000.0, p95 / 1000.0])
