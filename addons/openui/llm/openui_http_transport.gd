extends RefCounted
## Pollable HTTP transport. Each poll may return an HTTP status, bytes, EOF, or an error.

var _http := HTTPClient.new()
var _path := ""
var _headers := PackedStringArray()
var _body := ""
var _sent := false
var _response_code := 0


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
	var result := _http.poll()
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
	if _sent and _response_code == 0 and _http.has_response():
		_response_code = _http.get_response_code()
		packet.status = _response_code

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


func close() -> void:
	_http.close()
	_headers.clear()
	_body = ""
