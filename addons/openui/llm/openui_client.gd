class_name OpenUIClient
extends Node
## Streams an OpenAI-compatible Chat Completion on the main thread.

const Transport = preload("openui_http_transport.gd")
const SSE = preload("openui_sse.gd")
const Source = preload("../lang/openui_source.gd")
const View = preload("../render/openui_view.gd")

const NEBIUS := "https://api.tokenfactory.nebius.com/v1"
const OPENUI_GATEWAY := "https://api.thesys.dev/v1"
const OPENAI := "https://api.openai.com/v1"
const OLLAMA := "http://localhost:11434/v1"
const MAX_ERROR_BYTES := 8192

signal delta(text: String)
## Receives program text with OpenUI storage markers removed.
signal completed(text: String)
## A transport failure has status 0. HTTP and stream failures include the response status.
signal failed(message: String, status: int)
## A failed stream can be retried by calling start() again with the same request.
signal retry_available
signal cancelled

var base_url := OPENAI
var api_key := ""
var model := ""
var extra_headers: Dictionary = {}
## Optional HTTP CONNECT proxy and private CA bundle, supplied by the host.
var proxy_host := ""
var proxy_port := 8080
var trusted_ca: X509Certificate
## Maximum seconds without response data, including the initial connect.
var timeout := 60.0
## Override before start() to supply a pollable transport for tests.
var transport_factory: Callable = func() -> Transport: return Transport.new()

var _address := RegEx.create_from_string("^(https?)://(\\[[0-9A-Fa-f:.]+\\]|[^:/?#@\\s]+)(?::([0-9]+))?(/[^?#\\s]*)?$")
var _source := Source.new()
var _transport: Transport
var _sse: SSE
var _view: View
var _status := 0
var _text := ""
var _view_chunks := PackedStringArray()
var _finish_reason := ""
var _error_body := PackedByteArray()
var _last_activity := 0


func _ready() -> void:
	set_process(is_streaming())


## Loads only the environment values the host has supplied.
func configure_from_environment() -> void:
	if OS.has_environment("OPENUI_BASE_URL"):
		base_url = OS.get_environment("OPENUI_BASE_URL")
	if OS.has_environment("OPENUI_API_KEY"):
		api_key = OS.get_environment("OPENUI_API_KEY")
	if OS.has_environment("OPENUI_MODEL"):
		model = OS.get_environment("OPENUI_MODEL")


func is_streaming() -> bool:
	return _transport != null


## Optionally mount the response in a view. The caller owns and mounts the view.
## Pass extra request fields such as max_tokens through options.
## Set edit to buffer the response as a patch to the view's completed program.
func start(messages: Array[Dictionary], view: View = null, options: Dictionary = {},
		edit: bool = false) -> Error:
	if is_streaming():
		return ERR_BUSY
	var address := _address.search(base_url.strip_edges())
	if address == null or model.strip_edges().is_empty() or messages.is_empty():
		return ERR_INVALID_PARAMETER
	var tls_enabled := address.get_string(1) == "https"
	var host := address.get_string(2).trim_prefix("[").trim_suffix("]")
	var port := int(address.get_string(3)) if not address.get_string(3).is_empty() else (443 if tls_enabled else 80)
	if port < 1 or port > 65535:
		return ERR_INVALID_PARAMETER
	var path := address.get_string(4).rstrip("/")
	if not path.ends_with("/chat/completions"):
		path += "/chat/completions"
	var headers := _request_headers()
	if headers.is_empty():
		return ERR_INVALID_PARAMETER

	var payload := options.duplicate()
	payload.model = model
	payload.stream = true
	payload.n = 1
	payload.messages = _request_messages(messages)
	var tls := TLSOptions.client(trusted_ca) if tls_enabled else null
	var transport: Transport = transport_factory.call()
	var result := transport.start(host, port, tls, path, headers, JSON.stringify(payload), proxy_host, proxy_port)
	if result != OK:
		transport.close()
		return result
	if edit and (not is_instance_valid(view) or not view.begin_edit()):
		transport.close()
		return ERR_INVALID_PARAMETER

	_transport = transport
	_view = view
	_sse = SSE.new()
	_status = 0
	_text = ""
	_finish_reason = ""
	_error_body.clear()
	_last_activity = Time.get_ticks_msec()
	set_process(true)
	if is_instance_valid(view) and not edit:
		view.begin_response()
	return OK


## Stops the request and leaves any partial UI visible.
func cancel() -> void:
	if is_streaming():
		_keep_partial()
		cancelled.emit()


func _exit_tree() -> void:
	if is_streaming():
		if is_instance_valid(_view):
			_view.cancel_edit()
		_close()


func _process(_elapsed: float) -> void:
	if not is_streaming():
		return
	var transport := _transport
	var packet := transport.poll()
	if packet.has("status"):
		_status = packet.status
		_last_activity = Time.get_ticks_msec()
	var bytes: PackedByteArray = packet.get("bytes", PackedByteArray())
	if not bytes.is_empty():
		_last_activity = Time.get_ticks_msec()
		if _status >= 200 and _status < 300:
			for event: String in _sse.push(bytes):
				_receive(event)
				if _transport != transport:
					return
			_flush_view_chunks()
			if _transport != transport:
				return
		else:
			_error_body.append_array(bytes.slice(0, MAX_ERROR_BYTES - _error_body.size()))

	if packet.get("ended", false) or packet.has("error"):
		if _status > 0 and (_status < 200 or _status >= 300):
			var error := ""
			if _error_body.size() < MAX_ERROR_BYTES:
				error = _provider_error(JSON.parse_string(_error_body.get_string_from_utf8()))
			_fail("HTTP %d%s" % [_status, " — " + error if not error.is_empty() else ""])
		elif packet.has("error"):
			_fail(packet.error)
		elif _finish_reason == "stop":
			_complete()
		else:
			_fail("Stream ended before completion.")
	elif timeout > 0 and Time.get_ticks_msec() - _last_activity >= timeout * 1000.0:
		_fail("Timed out waiting for the model response.")


func _receive(event: String) -> void:
	if event.strip_edges() == "[DONE]":
		_complete()
		return
	var response: Variant = JSON.parse_string(event)
	if not response is Dictionary:
		_fail("Invalid Chat Completions event.")
		return
	if response.has("error"):
		_fail(_provider_error(response))
		return
	var choices: Variant = response.get("choices", [])
	if not choices is Array or choices.is_empty() or not choices[0] is Dictionary:
		return
	var choice: Dictionary = choices[0]
	var reason: Variant = choice.get("finish_reason")
	if reason is String and not reason.is_empty():
		_finish_reason = reason
	var transport := _transport
	var change: Variant = choice.get("delta")
	if change is Dictionary:
		var content: Variant = change.get("content")
		if content is String and not content.is_empty():
			_text += content
			if is_instance_valid(_view):
				# A delta listener may inspect the view inside its callback.
				if delta.get_connections().is_empty():
					_view_chunks.append(content)
				else:
					_view.push(content)
			if _transport == transport:
				delta.emit(content)
	if _transport == transport and reason is String and not reason.is_empty() and reason != "stop":
		_fail("Model stopped with finish reason %s." % reason)


func _complete() -> void:
	var transport := _transport
	_flush_view_chunks()
	if _transport != transport:
		return
	var view := _view
	var program := _source.message_content(_text)
	_close()
	if is_instance_valid(view):
		view.end()
	completed.emit(program)


func _fail(message: String) -> void:
	var transport := _transport
	_flush_view_chunks()
	if _transport != transport:
		return
	var status := _status
	_keep_partial()
	failed.emit(message, status)
	if not is_streaming():
		retry_available.emit()


func _keep_partial() -> void:
	var view := _view
	_close()
	if is_instance_valid(view):
		view.cancel_edit()
		view.flush_pending_render()


func _flush_view_chunks() -> void:
	if _view_chunks.is_empty():
		return
	var chunk := "".join(_view_chunks)
	_view_chunks.clear()
	if is_instance_valid(_view):
		_view.push(chunk)


func _close() -> void:
	_transport.close()
	_transport = null
	_view = null
	_view_chunks.clear()
	set_process(false)


func _request_headers() -> PackedStringArray:
	var fields := {"content-type": "Content-Type: application/json", "accept": "Accept: text/event-stream"}
	if not api_key.is_empty():
		if "\r" in api_key or "\n" in api_key:
			return PackedStringArray()
		fields.authorization = "Authorization: Bearer " + api_key
	for header: Variant in extra_headers:
		var key := str(header).strip_edges()
		var value := str(extra_headers[header])
		if key.is_empty() or ":" in key or "\r" in key or "\n" in key or "\r" in value or "\n" in value:
			return PackedStringArray()
		fields[key.to_lower()] = "%s: %s" % [key, value]
	return PackedStringArray(fields.values())


func _request_messages(messages: Array[Dictionary]) -> Array[Dictionary]:
	var request: Array[Dictionary] = []
	for message: Dictionary in messages:
		var copy := message.duplicate()
		if copy.get("role") in ["assistant", "user"] and copy.get("content") is String:
			copy.content = _source.message_content(copy.content)
		request.append(copy)
	return request


func _provider_error(body: Variant) -> String:
	if body is Dictionary and body.has("error"):
		var error: Variant = body.error
		if error is Dictionary:
			return str(error.get("message", "Provider error.")).left(300)
		if error is String:
			return error.left(300)
	return "" if body == null else "Provider error."
