class_name OpenUIToolProvider
extends RefCounted
## A case-sensitive map of host Callables accepting one Dictionary argument.
## Callables can return a value, await a Godot signal, or return failure().

const Diagnostic = preload("openui_error.gd")

class Reply:
	var data: Variant
	var code := ""
	var message := ""
	var hint := ""

	func _init(value: Variant = null) -> void:
		data = value


var _tools: Dictionary


func _init(tools: Dictionary = {}) -> void:
	_tools = tools.duplicate()


func register(tool: String, handler: Callable) -> void:
	_tools[tool] = handler


func unregister(tool: String) -> void:
	_tools.erase(tool)


func names() -> PackedStringArray:
	var available := PackedStringArray(_tools.keys())
	available.sort()
	return available


## Adapter for tool and MCP failures. Arbitrary tool data, including Dictionaries
## with an "error" key, is still treated as a successful value.
static func failure(message: String, code: String = Diagnostic.TOOL_ERROR, hint: String = "") -> Reply:
	var reply := Reply.new()
	reply.code = code if code in [Diagnostic.TOOL_ERROR, Diagnostic.MCP_ERROR, Diagnostic.TOOL_NOT_FOUND] 		else Diagnostic.TOOL_ERROR
	reply.message = message
	reply.hint = hint
	return reply


func invoke(tool: String, args: Dictionary) -> Reply:
	var handler: Variant = _tools.get(tool)
	if not handler is Callable or not handler.is_valid():
		var available := names()
		var hint := "Available tools: %s" % ", ".join(available) if not available.is_empty() else "No tools are registered"
		return failure("Unknown tool %s" % tool, Diagnostic.TOOL_NOT_FOUND, hint)
	var value: Variant = await handler.call(args.duplicate(true))
	return value if value is Reply else Reply.new(value)
