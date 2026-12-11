extends SceneTree
## Exercises the real HTTPClient connection with a loopback SSE server.

const Client = preload("../addons/openui/llm/openui_client.gd")
const View = preload("../addons/openui/render/openui_view.gd")
const Suite = preload("fixture_suite.gd")
const DELTAS := [
	'root = Stack([title])\n',
	'title = TextContent("Online',
	' now")',
]


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var passed := 0
	for framing: String in ["chunked", "explicit close", "implicit close", "truncated"]:
		if await _replay(framing):
			passed += 1
	quit(Suite.report("OpenUI loopback SSE", passed, 4, 4))


func _replay(framing: String) -> bool:
	var server := TCPServer.new()
	if server.listen(0, "127.0.0.1") != OK:
		printerr("Could not listen on loopback")
		return false
	var view := View.new()
	view.animate = false
	root.add_child(view)
	var client := Client.new()
	root.add_child(client)
	client.base_url = "http://127.0.0.1:%d/v1" % server.get_local_port()
	client.model = "loopback"
	client.timeout = 5.0
	var deltas := PackedStringArray()
	var partial_text := PackedStringArray()
	var completed := PackedStringArray()
	var failures := PackedStringArray()
	client.delta.connect(func(delta: String) -> void:
		deltas.append(delta)
		view.flush_pending_render()
		var title := view.control_for("title") as RichTextLabel
		if not view.runtime.frame.final and view.control_for("root") != null:
			partial_text.append(title.get_parsed_text() if title != null else ""))
	client.completed.connect(func(source: String) -> void: completed.append(source))
	client.failed.connect(func(message: String, status: int) -> void: failures.append("%d %s" % [status, message]))
	var started := client.start([{"role": "user", "content": "Show status"}], view)
	var chunked := framing == "chunked"
	var truncated := framing == "truncated"
	var peer: StreamPeerTCP
	var request := ""
	var sent := 0
	var deadline := get_frame() + 1800
	while client.is_streaming() and get_frame() < deadline:
		if peer == null and server.is_connection_available():
			peer = server.take_connection()
		if peer != null and sent == 0:
			request += peer.get_partial_data(4096)[1].get_string_from_utf8()
			if "\r\n\r\n" in request and request.ends_with("}"):
				var headers := "HTTP/1.1" if chunked else "HTTP/1.0"
				headers += " 200 OK\r\nContent-Type: text/event-stream; charset=utf-8\r\n"
				if chunked:
					headers += "Transfer-Encoding: chunked\r\n"
				elif framing != "implicit close":
					headers += "Connection: close\r\n"
				peer.put_data((headers + "\r\n" + _body(_event(DELTAS[0]), chunked)).to_utf8_buffer())
				sent = 1
		elif peer != null and sent == deltas.size():
			if sent < DELTAS.size():
				peer.put_data(_body(_event(DELTAS[sent]), chunked).to_utf8_buffer())
				sent += 1
			elif not truncated:
				var ending := _body("data: [DONE]\n\n", true) + "0\r\n\r\n" if chunked else _event("", "stop")
				peer.put_data(ending.to_utf8_buffer())
				peer.disconnect_from_host()
				peer = null
			else:
				peer.disconnect_from_host()
				peer = null
		await process_frame
	var source := "".join(DELTAS)
	var passed := started == OK and deltas == PackedStringArray(DELTAS) \
		and partial_text == PackedStringArray(["", "Online", "Online now"])
	if truncated:
		passed = passed and not view.runtime.frame.final and completed.is_empty() \
			and failures == PackedStringArray(["200 Stream ended before completion."])
	else:
		passed = passed and view.runtime.frame.final and completed == PackedStringArray([source]) and failures.is_empty()
	if not passed:
		printerr("FAIL ", framing, " SSE: ", deltas, " partial UI ", partial_text, " completion ", completed, " errors ", failures)
	client.free()
	view.free()
	server.stop()
	return passed


func _event(text: String, reason: Variant = null) -> String:
	return "data: %s\n\n" % JSON.stringify({"choices": [{"delta": {"content": text}, "finish_reason": reason}]})


func _body(event: String, chunked: bool) -> String:
	return "%x\r\n%s\r\n" % [event.to_utf8_buffer().size(), event] if chunked else event
