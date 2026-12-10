extends RefCounted
## Arranges collection components and media with stable native containers.

const Item = preload("openui_render_item.gd")
const Model = preload("../lang/openui_model.gd")
const Runtime = preload("../lang/openui_runtime.gd")
const ImageView = preload("openui_image.gd")
const Text = preload("openui_text.gd")
const Markdown = preload("openui_markdown.gd")
const Values = preload("../lang/openui_values.gd")

const BLOCKS := ["SnippetCardBlock", "OverviewCardBlock", "ContextCardBlock",
	"CompositeCardBlock", "VisualCardBlock"]
const CARDS := ["SnippetCardItem", "OverviewCardItem", "ContextCardItem",
	"CompositeCardItem", "VisualCardItem"]
const TYPES := ["Tabs", "TabItem", "Accordion", "AccordionItem", "Carousel", "_CarouselSlide",
	"Steps", "TagBlock", "ListBlock", "ListItem", "Image", "ImageBlock", "ImageGallery",
	"ImageText", "ImageTextLarge", "Modal", "FollowUpBlock"]


static func handles(kind: String) -> bool:
	return kind in TYPES or kind in BLOCKS or kind in CARDS


static func create(item: Item, activate: Callable, edit: Callable, open_link: Callable) -> void:
	var kind := item.element.type
	match kind:
		"Tabs":
			var tabs := TabContainer.new()
			tabs.use_hidden_tabs_for_min_size = true
			item.mount(tabs, tabs)
		"Carousel":
			var scroll := ScrollContainer.new()
			scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
			var strip := HBoxContainer.new()
			scroll.add_child(strip)
			item.mount(scroll, strip)
		"TagBlock", "FollowUpBlock":
			var wrap := HFlowContainer.new()
			item.mount(wrap, wrap)
		"AccordionItem":
			var box := VBoxContainer.new()
			var toggle := Button.new()
			toggle.toggle_mode = true
			toggle.alignment = HORIZONTAL_ALIGNMENT_LEFT
			var content := VBoxContainer.new()
			content.hide()
			toggle.toggled.connect(content.set_visible)
			box.add_child(toggle)
			box.add_child(content)
			item.extra.toggle = toggle
			item.mount(box, content)
		"Image", "ImageBlock":
			item.mount(ImageView.new())
		"ImageGallery":
			var grid := GridContainer.new()
			grid.columns = 3
			item.mount(grid, grid)
		"ImageText", "ImageTextLarge":
			var box := BoxContainer.new()
			var image := ImageView.new()
			box.add_child(image)
			item.extra.image = image
			_caption(item, box, open_link)
			item.mount(box)
		"ListItem":
			var box := HBoxContainer.new()
			var image := ImageView.new()
			image.custom_minimum_size = Vector2(54, 54)
			image.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			item.extra.image = image
			box.add_child(image)
			var button := Button.new()
			button.pressed.connect(activate)
			button.alignment = HORIZONTAL_ALIGNMENT_LEFT
			button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			item.extra.button = button
			box.add_child(button)
			item.mount(box)
		"Modal":
			var panel := PanelContainer.new()
			var column := VBoxContainer.new()
			var header := HBoxContainer.new()
			var title := Label.new()
			title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var close := Button.new()
			close.text = "Close"
			close.pressed.connect(func() -> void: edit.call(false))
			item.extra.title = title
			header.add_child(title)
			header.add_child(close)
			column.add_child(header)
			var box := VBoxContainer.new()
			column.add_child(box)
			panel.add_child(column)
			item.mount(panel, box)
		_:
			if kind in CARDS or kind == "_CarouselSlide":
				var panel := PanelContainer.new()
				var box := VBoxContainer.new()
				if kind == "ContextCardItem" or kind == "VisualCardItem":
					var picture := ImageView.new()
					item.extra.image = picture
					box.add_child(picture)
				if kind == "ContextCardItem":
					_caption(item, box, open_link)
				var body := VBoxContainer.new()
				box.add_child(body)
				panel.add_child(box)
				if kind == "_CarouselSlide":
					panel.custom_minimum_size.x = 280
				item.mount(panel, body)
			elif kind in BLOCKS:
				var grid := GridContainer.new()
				grid.columns = 2
				item.mount(grid, grid)
			else:
				var box := VBoxContainer.new()
				item.mount(box, box)


static func update(item: Item, runtime: Runtime, load_images: bool) -> void:
	var kind := item.element.type
	var props := item.element.props
	match kind:
		"AccordionItem":
			var toggle: Button = item.extra.toggle
			toggle.text = ("▾  " if toggle.button_pressed else "▸  ") + str(props.get("trigger", "Section"))
		"Image", "ImageBlock":
			item.control.configure(str(props.get("src", "")), str(props.get("alt", "")), load_images)
		"ImageText", "ImageTextLarge":
			var box := item.control as BoxContainer
			var thumb: TextureRect = item.extra.image
			var large := kind == "ImageTextLarge"
			box.vertical = large or props.get("layout") == "vertical"
			var edge := clampf(float(props.get("imageSize", 56)), 24, 192)
			thumb.custom_minimum_size = Vector2(edge, 132 if large else edge)
			thumb.size_flags_horizontal = Control.SIZE_EXPAND_FILL if large else Control.SIZE_SHRINK_CENTER
			thumb.configure(str(props.get("src", "")), str(props.get("alt", "")), load_images)
			_set_caption(item, Values.string(props.get("title")), Values.string(props.get("subtitle")), props.get("bold", false))
		"ListItem":
			var content: Dictionary = props.get("image", {})
			var image: TextureRect = item.extra.image
			image.visible = content.has("src")
			image.configure(str(content.get("src", "")), str(content.get("alt", "")), load_images)
			var button: Button = item.extra.button
			var subtitle := Values.string(props.get("subtitle"))
			var hint := Values.string(props.get("actionLabel"))
			button.text = Values.string(props.get("title")) + (("\n" + subtitle) if not subtitle.is_empty() else "")
			if not hint.is_empty():
				button.text += "   › " + hint
			button.flat = not props.has("action")
			button.disabled = not runtime.frame.final or not props.has("action")
		"Modal":
			item.extra.title.text = str(props.get("title", ""))
		"ContextCardItem", "VisualCardItem":
			var image: TextureRect = item.extra.image
			image.visible = props.has("bgImageSrc")
			image.configure(str(props.get("bgImageSrc", "")), str(props.get("bgImageAlt", "")), load_images)
			if kind == "ContextCardItem":
				var title: Variant = props.get("title")
				_set_caption(item, title if title is String else "", Values.string(props.get("body")), true)
				if props.get("bgColor") == "gray":
					item.control.theme_type_variation = &"OpenUIInset"
		_:
			if kind in BLOCKS:
				var grid := item.control as GridContainer
				grid.columns = 1 if props.get("layout") == "carousel" else 2


static func slots(item: Item) -> Dictionary:
	var props := item.element.props
	match item.element.type:
		"Carousel":
			var slides: Array = []
			for index: int in props.get("children", []).size():
				slides.append(Model.Element.new("_CarouselSlide", {"children": props.children[index]},
					"%s.slide%d" % [item.element.statement_id, index]))
			return {"children": slides}
		"TagBlock":
			var tags: Array = []
			for text: String in props.get("tags", []):
				tags.append(Model.Element.new("Tag", {"text": text, "size": props.get("size", "md")},
					"%s.tag%d" % [item.element.statement_id, tags.size()]))
			return {"tags": tags}
		"ImageGallery":
			var images: Array = []
			for image: Dictionary in props.get("images", []):
				images.append(Model.Element.new("ImageBlock", {"src": image.get("src", ""), "alt": image.get("alt", image.get("details", ""))},
					"%s.image%d" % [item.element.statement_id, images.size()]))
			return {"images": images}
		"ContextCardItem":
			return {"title": props.get("title")}
		"CompositeCardItem":
			var footer: Dictionary = props.get("footer", {})
			return {"header": props.get("header"), "body": props.get("body"), "footer": [footer.get("price"), footer.get("button")]}
		_:
			return props


static func _caption(item: Item, box: Control, open_link: Callable) -> void:
	var label := Text.label()
	label.meta_clicked.connect(open_link)
	item.extra.text = label
	box.add_child(label)


static func _set_caption(item: Item, title: String, subtitle: String, bold: bool) -> void:
	var label: RichTextLabel = item.extra.text
	var text := Markdown.escape(title)
	if bold:
		text = "[b]%s[/b]" % text
	if not subtitle.is_empty():
		text += ("\n" if not title.is_empty() else "") + Markdown.convert(subtitle)
	if label.text != text:
		label.text = text
	label.visible = not (title.is_empty() and subtitle.is_empty())
