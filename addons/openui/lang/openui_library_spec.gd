class_name OpenUILibrarySpec
extends RefCounted
## Loads a LibrarySpec and preserves JSON property order for positional arguments.
## The original document remains available for prompt generation.

const Lexer = preload("openui_lexer.gd")
const DEFAULT_PATH := "res://addons/openui/library/openui-library.json"
const BUILTINS := ["Count", "First", "Last", "Sum", "Avg", "Min", "Max",
	"Filter", "Sort", "Round", "Abs", "Floor", "Ceil", "Each"]
const ACTIONS := ["Set", "Reset", "Run", "ToAssistant", "OpenUrl"]
const IDENTIFIER_PATTERN := "^[A-Za-z_][A-Za-z0-9_]*$"

class Signature:
	var properties: Dictionary
	var required: Array
	var bindable: Dictionary
	var returns: Dictionary

	func _init(schema: Dictionary = {}, bindings: Dictionary = {}, return_schema: Dictionary = {}) -> void:
		properties = schema.get("properties", {})
		required = schema.get("required", [])
		bindable = bindings
		returns = return_schema

	func hint(name: String) -> String:
		var labels := PackedStringArray()
		for key: String in properties:
			labels.append(key + ("*" if key in required else ""))
		return "Signature: %s(%s). * marks required" % [name, ", ".join(labels)]


var document: Dictionary
var components: Dictionary = {}
var functions: Dictionary = {}
var actions: Dictionary = {}
var definitions: Dictionary = {}
var root := ""
var id := ""
var version := ""
var load_error := ""
var custom_builders: Dictionary = {}
var contextual_builders: Dictionary = {}


static func _valid_component_name(name: String, identifier: RegEx) -> bool:
	return not name.is_empty() and Lexer.is_component_start(name.unicode_at(0)) and identifier.search(name) != null


func _init(spec: Dictionary = {}) -> void:
	document = spec.duplicate(true)
	var schema: Dictionary = document.get("schema", {})
	definitions = schema.get("$defs", {})
	root = str(document.get("root", "")) if document.get("root") != null else ""
	id = str(document.get("id", ""))
	version = str(document.get("version", ""))
	var props: Dictionary = schema.get("properties", {})
	var identifier := RegEx.create_from_string(IDENTIFIER_PATTERN)
	for name: String in props:
		if not _valid_component_name(name, identifier):
			load_error = "Invalid component name '%s': expected an identifier starting with A-Z" % name
			return
	var metadata: Dictionary = document.get("components", {})
	var binding_pattern := RegEx.create_from_string("([A-Za-z_][A-Za-z0-9_]*)\\??\\s*:\\s*\\$binding\\s*<")
	for name: String in props:
		var rule: Dictionary = props[name]
		var definition: Dictionary = definitions.get(ref_name(rule), definitions.get(name, rule))
		var component_meta: Dictionary = metadata.get(name, {})
		var bindings := {}
		for binding: RegExMatch in binding_pattern.search_all(component_meta.get("signature", "")):
			bindings[binding.get_string(1)] = true
		components[name] = Signature.new(definition, bindings)
	for name: String in schema.get("functions", {}):
		var entry: Dictionary = schema.functions[name]
		functions[name] = Signature.new(entry.get("params", {}), {}, entry.get("returns", {}))
	for name: String in schema.get("actions", {}):
		var entry: Dictionary = schema.actions[name]
		actions[name] = Signature.new(entry.get("params", {}))
	var names := unprefixed()
	for name: String in ["Query", "Mutation", "Action", "true", "false", "null"]:
		names[name] = true
	var occupied := {}
	for group: Dictionary in [components, functions, actions]:
		for name: String in group:
			if occupied.has(name) or identifier.search(name) == null or name in BUILTINS or name in ACTIONS 					or (group == components and names.has(name)) or name in ["Query", "Mutation", "Action", "true", "false", "null"]:
				load_error = "Invalid, duplicate, or reserved library name: %s" % name
				return
			occupied[name] = true
	if not root.is_empty() and not components.has(root):
		load_error = "The library root %s is not a component" % root


## Register a native Control factory before mounting a response. The object
## schema's property order defines the component's positional arguments.
## With with_context, the builder also receives an OpenUIComponentContext.
## Set x-openui-binding on a property to preserve a two-way $variable reference.
func register_component(name: String, props_schema: Dictionary, builder: Callable,
		with_context: bool = false) -> Error:
	var identifier := RegEx.create_from_string(IDENTIFIER_PATTERN)
	if not _valid_component_name(name, identifier):
		push_warning("Invalid component name '%s': expected an identifier starting with A-Z" % name)
		return ERR_INVALID_PARAMETER
	if not builder.is_valid():
		return ERR_INVALID_PARAMETER
	if components.has(name) or definitions.has(name) or unprefixed().has(name) \
			or name in ["Query", "Mutation", "Action", "true", "false", "null"]:
		return ERR_ALREADY_EXISTS
	var properties: Variant = props_schema.get("properties", {})
	var required: Variant = props_schema.get("required", [])
	if props_schema.get("type", "object") != "object" or not properties is Dictionary or not required is Array:
		return ERR_INVALID_PARAMETER
	var bindings := {}
	for key: Variant in properties:
		if not key is String or identifier.search(key) == null or not properties[key] is Dictionary:
			return ERR_INVALID_PARAMETER
		if properties[key].get("x-openui-binding") == true:
			bindings[key] = true
	for key: Variant in required:
		if not properties.has(key):
			return ERR_INVALID_PARAMETER
	var schema := props_schema.duplicate(true)
	components[name] = Signature.new(schema, bindings)
	definitions[name] = schema
	custom_builders[name] = builder
	if with_context:
		contextual_builders[name] = true
	return OK


## Load the bundled component library, or a host-provided LibrarySpec.
## load_error describes a failed read, JSON parse, or invalid name.
static func load_file(path: String = DEFAULT_PATH) -> RefCounted:
	var script: Script = load("res://addons/openui/lang/openui_library_spec.gd")
	var file := FileAccess.open(path, FileAccess.READ)
	var cause: String
	if file == null:
		cause = error_string(FileAccess.get_open_error())
	else:
		var length := file.get_length()
		var bytes := file.get_buffer(length)
		if bytes.size() == length:
			var spec := from_json(bytes.get_string_from_utf8())
			if not spec.load_error.is_empty():
				spec.load_error = "%s: %s" % [path, spec.load_error]
			return spec
		cause = "Read %d of %d bytes" % [bytes.size(), length]
	var fallback: RefCounted = script.new()
	fallback.load_error = "Cannot read LibrarySpec %s: %s" % [path, cause]
	return fallback


static func from_json(source: String) -> RefCounted:
	var script: Script = load("res://addons/openui/lang/openui_library_spec.gd")
	var decoder := JSON.new()
	var status := decoder.parse(source)
	if status == OK and decoder.data is Dictionary and decoder.data.get("schema") is Dictionary:
		return script.new(decoder.data)
	var fallback: RefCounted = script.new()
	if status != OK:
		fallback.load_error = "Invalid LibrarySpec JSON at line %d: %s" % [decoder.get_error_line(), decoder.get_error_message()]
	else:
		fallback.load_error = "LibrarySpec must contain a schema object"
	return fallback


func unprefixed() -> Dictionary:
	var names := {}
	for name: String in BUILTINS + ACTIONS + functions.keys() + actions.keys():
		names[name] = true
	return names


func slot(schema: Dictionary, depth: int = 0) -> String:
	if depth >= 48:
		return ""
	var options := alternatives(schema)
	if not options.is_empty():
		var kind := slot(options[0], depth + 1)
		for option: Dictionary in options:
			if slot(option, depth + 1) != kind:
				return ""
		return kind
	var name := ref_name(schema)
	if components.has(name):
		return "component"
	if actions.has(name) or name in ["ActionExpression", "OpenUrl", "ToAssistant"]:
		return "action"
	return ""


func data_schema(schema: Dictionary) -> Dictionary:
	var seen := {}
	var name := ref_name(schema)
	while not name.is_empty() and slot(schema).is_empty() and not seen.has(name):
		seen[name] = true
		schema = definitions.get(name, {})
		name = ref_name(schema)
	return schema


static func ref_name(schema: Dictionary) -> String:
	var pointer: String = schema.get("$ref", "")
	return pointer.substr(8).replace("~1", "/").replace("~0", "~") if pointer.begins_with("#/$defs/") else ""


static func alternatives(schema: Dictionary) -> Array:
	return schema.get("anyOf", schema.get("oneOf", []))
