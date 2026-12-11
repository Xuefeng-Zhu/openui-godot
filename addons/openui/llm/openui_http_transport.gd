extends RefCounted
## Pollable HTTP transport. Each poll may return an HTTP status, bytes, EOF, or an error.

var _http := HTTPClient.new()
var _path := ""
var _headers := PackedStringArray()
var _body := ""
var _sent := false
var _response_code := 0
var _body_peer: StreamPeer


func start(host: String, port: int, tls: TLSOptions, path: String, headers: PackedStringArray,
		body: String, proxy_host: String, proxy_port: int) -> Error:
	_path = path
	_headers = headers
	_body = body
	if not proxy_host.is_empty():
		if tls == null:
			_http.set_http_proxy(proxy_host, proxy_port)
		else:
			_http.set_https_proxy(proxy_host, proxy_port)
	return _http.connect_to_host(host, port, tls)


func poll() -> Dictionary:
	if _body_peer != null:
		return _poll_close_delimited_body()
	# A body read can drain the last bytes and report EOF even after the peer closes.
	var result := OK if _http.get_status() == HTTPClient.STATUS_BODY else _http.poll()
	if result != OK:
		return {"error": "HTTP connection failed (%s)" % error_string(result)}

	var current := _http.get_status()
	if current == HTTPClient.STATUS_CONNECTED and not _sent:
		result = _http.request(HTTPClient.METHOD_POST, _path, _headers, _body)
		_sent = result == OK
		_body = ""
		_headers.clear()
		return {} if _sent else {"error": "HTTP request failed (%s)" % error_string(result)}

	var packet := {}
	if _sent and _response_code == 0 and current in [HTTPClient.STATUS_BODY, HTTPClient.STATUS_CONNECTED]:
		_response_code = _http.get_response_code()
		packet.status = _response_code
		if current == HTTPClient.STATUS_CONNECTED and _response_code == 200 \
				and _http.get_response_body_length() < 0 and _http.has_response():
			var headers := _http.get_response_headers_as_dictionary()
			if _is_unframed_event_stream(headers):
				# Godot 4.3 treats implicit HTTP/1.0 close framing as an empty body.
				# The connection is already positioned immediately after the headers.
				_body_peer = _http.get_connection()
				if _body_peer != null:
					packet.merge(_poll_close_delimited_body())
					return packet

	if current == HTTPClient.STATUS_BODY:
		var bytes := _http.read_response_body_chunk()
		if not bytes.is_empty():
			packet.bytes = bytes
		current = _http.get_status()
	if current == HTTPClient.STATUS_CONNECTED or (current == HTTPClient.STATUS_DISCONNECTED and _response_code > 0):
		packet.ended = true
	elif current in [HTTPClient.STATUS_DISCONNECTED, HTTPClient.STATUS_CONNECTION_ERROR,
			HTTPClient.STATUS_CANT_RESOLVE, HTTPClient.STATUS_CANT_CONNECT, HTTPClient.STATUS_TLS_HANDSHAKE_ERROR]:
		packet.error = "HTTP connection closed (status %d)" % current
	return packet


static func _is_unframed_event_stream(headers: Dictionary) -> bool:
	var content_type := ""
	for header: String in headers:
		match header.to_lower():
			"transfer-encoding", "content-length":
				return false
			"content-type":
				content_type = str(headers[header]).get_slice(";", 0).strip_edges().to_lower()
	return content_type == "text/event-stream"


func _poll_close_delimited_body() -> Dictionary:
	var read := _body_peer.get_partial_data(_http.read_chunk_size)
	var packet := {}
	if not read[1].is_empty():
		packet.bytes = read[1]
	if read[0] == ERR_FILE_EOF:
		packet.ended = true
	elif read[0] != OK:
		packet.error = "HTTP connection failed (%s)" % error_string(read[0])
	return packet


func close() -> void:
	_body_peer = null
	_http.close()
	_headers.clear()
	_body = ""
