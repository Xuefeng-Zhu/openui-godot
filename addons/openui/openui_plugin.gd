@tool
extends EditorPlugin

const View = preload("render/openui_view.gd")
const ICON_PATH := "res://addons/openui/openui_view.svg"


func _enter_tree() -> void:
	# A plugin can be enabled before the editor imports its textures.
	var image := Image.new()
	var icon: Texture2D
	if image.load_svg_from_buffer(FileAccess.get_file_as_bytes(ICON_PATH), 0.125) == OK:
		icon = ImageTexture.create_from_image(image)
	add_custom_type("OpenUIView", "VBoxContainer", View, icon)


func _exit_tree() -> void:
	remove_custom_type("OpenUIView")
