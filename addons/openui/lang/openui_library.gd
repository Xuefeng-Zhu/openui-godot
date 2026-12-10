class_name OpenUILibrary
extends "openui_library_spec.gd"
## A component library seeded with the bundled LibrarySpec by default.


func _init(spec: Variant = null) -> void:
	var bundled: RefCounted = null
	if spec == null:
		bundled = load_file()
		spec = bundled.document
	super(spec)
	if bundled != null and not bundled.load_error.is_empty():
		load_error = bundled.load_error
