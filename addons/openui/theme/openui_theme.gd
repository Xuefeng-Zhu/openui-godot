class_name OpenUITheme
extends RefCounted
## Provides editable copies of the bundled light and dark themes.

const DARK = preload("../themes/openui_dark.tres")
const LIGHT = preload("../themes/openui_light.tres")


static func create(light: bool = false) -> Theme:
	var source := LIGHT if light else DARK
	return source.duplicate(true)


static func background(light: bool = false) -> Color:
	var source := LIGHT if light else DARK
	return source.get_color("page", "OpenUI")


static func color(control: Control, name: StringName, type: StringName) -> Color:
	if control.has_theme_color(name, type):
		return control.get_theme_color(name, type)
	return DARK.get_color(name, type)


static func metric(control: Control, name: StringName, type: StringName) -> int:
	if control.has_theme_constant(name, type):
		return control.get_theme_constant(name, type)
	return DARK.get_constant(name, type)


static func font_size(control: Control, name: StringName, type: StringName) -> int:
	if control.has_theme_font_size(name, type):
		return control.get_theme_font_size(name, type)
	return DARK.get_font_size(name, type)
