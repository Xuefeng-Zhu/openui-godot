extends SceneTree
## Exercises Chat Completions and rendering without opening a socket.

const Client = preload("../addons/openui/llm/openui_client.gd")
const Transport = preload("../addons/openui/llm/openui_http_transport.gd")
const View = preload("../addons/openui/render/openui_view.gd")

class FakeTransport extends Transport:
	var packets: Array[Dictionary] = []
	var request: Dictionary
	var closed := false

	func start(host: String, port: int, tls: TLSOptions, path: String, headers: PackedStringArray,
			body: String, _proxy_host: String, _proxy_port: int) -> Error:
		request = {"host": host, "port": port, "tls": tls, "path": path, "headers": headers,
			"body": JSON.parse_string(body)}
		return OK

	func poll() -> Dictionary:
		return packets.pop_front() if not packets.is_empty() else {}

	func close() -> void:
		closed = true

var _client := Client.new()
var _view := View.new()
var _fake: FakeTransport
var _deltas := PackedStringArray()
var _completed := PackedStringArray()
var _errors: Array[Dictionary] = []
var _cancelled := 0
var _retries := 0
var _passed := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	root.add_child(_client)
	_view.animate = false
	root.add_child(_view)
	_client.set_process(false)
	var record_delta := func(text: String) -> void: _deltas.append(text)
	_client.delta.connect(record_delta)
	_client.completed.connect(func(text: String) -> void: _completed.append(text))
	_client.failed.connect(func(message: String, status: int) -> void: _errors.append({"message": message, "status": status}))
	_client.cancelled.connect(func() -> void: _cancelled += 1)
	_client.retry_available.connect(func() -> void: _retries += 1)
	_client.base_url = "https://example.invalid:8443/v1/"
	_client.api_key = "placeholder"
	_client.model = "test-model"
	_client.extra_headers = {"X-Project": "Godot"}

	var first := "root = TextContent(\"Old version\")"
	var program := "root = TextContent(\"Café ✨\")"
	var retry := "]]>openui:content?library=test\r\n" + first
	var replacement := "]]>openui:content\n" + program
	var context := "\n]]>openui:context\n{\"internal\":true}\n]]>openui:end\n"
	var stream := "\uFEFF: heartbeat\r\n\r\n" + _chunk(retry) + _chunk(replacement) + _chunk(context)
	stream += "data: {\"choices\":\r\ndata: []}\r\n\r\ndata: [DONE]\r\n\r\n"
	var packets: Array[Dictionary] = [{"status": 200}]
	for byte: int in stream.to_utf8_buffer():
		packets.append({"bytes": PackedByteArray([byte])})
	_begin(packets, _view)
	_check(_fake.request.host == "example.invalid" and _fake.request.port == 8443
		and _fake.request.tls != null and _fake.request.path == "/v1/chat/completions"
		and "Authorization: Bearer placeholder" in _fake.request.headers
		and "X-Project: Godot" in _fake.request.headers
		and _fake.request.body.model == "test-model" and _fake.request.body.stream
		and _fake.request.body.max_tokens == 120 and _fake.request.body.messages[0].content == "Earlier",
		"request URL, TLS, options, headers, and history without storage markers")
	_drain()
	_check("".join(_deltas) == retry + replacement + context and _completed == PackedStringArray([program])
		and _view.runtime.frame.final and _view.runtime.frame.root.props.text == "Café ✨"
		and _view.runtime.frame.errors.is_empty(), "split UTF-8, CRLF, multiline SSE and framed retry")

	_begin([{"status": 200, "bytes": _chunk(first).to_utf8_buffer()}], _view)
	_client._process(0)
	_client.cancel()
	_check(_fake.closed and _cancelled == 1 and _completed.size() == 1
		and not _view.runtime.frame.final and _view.control_for("root").text.contains("Old version"),
		"cancellation leaves a partial view and closes transport")

	_begin([{"status": 200, "bytes": (_chunk(program, "stop")).to_utf8_buffer(), "ended": true}], _view)
	_drain()
	_check(_completed.size() == 2 and _view.runtime.frame.final
		and _view.runtime.frame.root.props.text == "Café ✨",
		"consecutive request after cancellation and clean EOF after stop")

	_begin([{"status": 429, "bytes": '{"error":{"message":"Rate limit"}}'.to_utf8_buffer(), "ended": true}])
	_drain()
	_check(_fake.closed and _errors.back() == {"status": 429, "message": "HTTP 429 — Rate limit"},
		"HTTP errors retain status and provider detail")

	_begin([{"status": 200, "bytes": (_chunk(first) + "data: {").to_utf8_buffer(), "ended": true}], _view)
	_drain()
	_check(_errors.back().message == "Stream ended before completion." and _completed.size() == 2
		and not _view.runtime.frame.final and _view.control_for("root").text.contains("Old version")
		and _retries == 2, "truncated stream preserves the rendered partial view and signals retry")

	_begin([{"status": 200, "bytes": _chunk(program, "length").to_utf8_buffer()}], _view)
	_drain()
	_check(_errors.back().message.contains("finish reason length") and _completed.size() == 2
		and not _view.runtime.frame.final and _view.control_for("root").text.contains("Café"),
		"provider truncation retains the last content delta")

	_begin([{"status": 200, "bytes": "data: {\"error\":{\"message\":\"Provider unavailable\"}}\n\n".to_utf8_buffer()}])
	_drain()
	_check(_errors.back().message == "Provider unavailable" and _errors.back().status == 200,
		"in-stream provider errors are reported")

	_begin([{"status": 200, "bytes": _chunk(first).to_utf8_buffer(), "error": "Connection lost"}], _view)
	_drain()
	_check(not _client.is_streaming() and _fake.closed and _errors.back().message == "Connection lost"
		and not _view.runtime.frame.final and _view.control_for("root").text.contains("Old version")
		and _retries == 5, "network failure preserves partial UI and signals retry")

	_view.set_response('root = Stack([title, input])\ntitle = TextContent("Before")\ninput = Input("note")')
	var before := _view.runtime.frame
	var input := _view.control_for("input")
	var patch := 'title = TextContent("After")'
	_begin([{"status": 200, "bytes": _chunk(patch).to_utf8_buffer()}], _view, true)
	_drain()
	_check(_view.runtime.frame == before and _view.control_for("title").text.contains("Before"),
		"edit events stay buffered until completion")
	_client.cancel()
	_check(_view.runtime.frame == before, "cancelled edit retains the completed frame")
	_begin([{"status": 200, "bytes": _chunk(patch).to_utf8_buffer(), "error": "Edit connection lost"}], _view, true)
	_drain()
	_check(_view.runtime.frame == before and _errors.back().message == "Edit connection lost",
		"failed edit retains the completed frame")
	_begin([{"status": 200, "bytes": (_chunk(patch) + "data: [DONE]\n\n").to_utf8_buffer()}],
		_view, true)
	_drain()
	_check(_completed[-1] == patch and _view.runtime.frame.final
		and _view.control_for("title").text.contains("After") and _view.control_for("input") == input,
		"completed edit merges once into the mounted view")

	var frames: Array[String] = []
	_view.runtime.frame_changed.connect(func(frame: View.Model.Result) -> void:
		frames.append(frame.source))
	var split := 'root = TextContent('
	var tail := '"SSE burst")'
	var packet := {"status": 200, "bytes": (_chunk(split) + _chunk(tail)).to_utf8_buffer()}
	_begin([packet], _view)
	frames.clear()
	_drain()
	_check(frames == [split, split + tail] and _deltas[-2] == split and _deltas[-1] == tail,
		"delta observers still receive individual chunks with up-to-date view frames")
	_client.cancel()
	_client.delta.disconnect(record_delta)
	_begin([packet], _view)
	frames.clear()
	_drain()
	_check(frames == [split + tail], "one packet without delta observers evaluates once")
	_client.cancel()

	print("OpenUI Chat Completions client: %d/15 passed" % _passed)
	quit(0 if _passed == 15 else 1)


func _begin(packets: Array[Dictionary], view: View = null, edit: bool = false) -> void:
	_fake = FakeTransport.new()
	_fake.packets = packets
	_client.transport_factory = func() -> FakeTransport: return _fake
	var messages: Array[Dictionary] = [{"role": "assistant", "content":
		"]]>openui:content\nEarlier\n]]>openui:context\n{}\n]]>openui:end"}]
	var code := _client.start(messages, view, {"max_tokens": 120}, edit)
	if code != OK:
		push_error("Could not start fake request (%s)" % error_string(code))
	_client.set_process(false)


func _drain() -> void:
	while _client.is_streaming() and not _fake.packets.is_empty():
		_client._process(0)


func _chunk(text: String, reason: Variant = null) -> String:
	var payload := {"choices": [{"delta": {"content": text}, "finish_reason": reason}]}
	return "data: %s\r\n\r\n" % JSON.stringify(payload)


func _check(condition: bool, label: String) -> void:
	if condition:
		_passed += 1
	else:
		push_error("Failed: " + label)
