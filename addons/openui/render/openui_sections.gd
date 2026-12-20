extends RefCounted
## Arranges collection components and media with stable native containers.

const Item = preload("openui_render_item.gd")
const Model = preload("../lang/openui_model.gd")
const Runtime = preload("../lang/openui_runtime.gd")
const ImageView = preload("openui_image.gd")
const Text = preload("openui_text.gd")
const Markdown = preload("openui_markdown.gd")
const Modal = preload("openui_modal.gd")
const Values = preload("../lang/openui_values.gd")
const Palette = preload("../theme/openui_theme.gd")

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
			var modal := Modal.new()
			modal.dismissed.connect(func() -> void: edit.call(false))
			item.mount(modal, modal.body)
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
			var edge := clampf(float(props.get("imageSize", Palette.metric(thumb, "thumbnail_size", "OpenUIImage"))), 24, 192)
			var height := float(Palette.metric(thumb, "hero_height", "OpenUIImage")) if large else edge
			thumb.size_flags_horizontal = Control.SIZE_EXPAND_FILL if large else Control.SIZE_SHRINK_CENTER
			thumb.configure(str(props.get("src", "")), str(props.get("alt", "")), load_images, Vector2(edge, height))
			_set_caption(item, Values.string(props.get("title")), Values.string(props.get("subtitle")), props.get("bold", false))
		"ListItem":
			var content: Dictionary = props.get("image", {})
			var image: TextureRect = item.extra.image
			image.visible = content.has("src")
			var edge := Palette.metric(image, "icon_size", "OpenUIImage")
			image.configure(str(content.get("src", "")), str(content.get("alt", "")), load_images, Vector2(edge, edge))
			var button: Button = item.extra.button
			var subtitle := Values.string(props.get("subtitle"))
			var hint := Values.string(props.get("actionLabel"))
			button.text = Values.string(props.get("title")) + (("\n" + subtitle) if not subtitle.is_empty() else "")
			if not hint.is_empty():
				button.text += "   › " + hint
			button.flat = not props.has("action")
			button.disabled = not runtime.frame.final or not props.has("action")
		"ContextCardItem", "VisualCardItem":
			var image: TextureRect = item.extra.image
			image.visible = props.has("bgImageSrc")
			image.configure(str(props.get("bgImageSrc", "")), str(props.get("bgImageAlt", "")), load_images)
			if kind == "ContextCardItem":
				var title: Variant = props.get("title")
				_set_caption(item, title if title is String else "", Values.string(props.get("body")), true)
				item.control.theme_type_variation = &"OpenUIInset" if props.get("bgColor") == "gray" else &""
		"_CarouselSlide":
			item.control.custom_minimum_size.x = Palette.metric(item.control, "slide_width", "OpenUICarousel")
		_:
			if kind in BLOCKS:
				var grid := item.control as GridContainer
				grid.columns = 1 if props.get("layout") == "carousel" else 2


static func configure_card(item: Item, index: int, clickable: bool, final: bool, activate: Callable) -> void:
	var button: Button = item.extra.get("activate")
	if button == null and clickable and item.control is PanelContainer:
		button = Button.new()
		button.pressed.connect(activate)
		item.extra.activate = button
	if button != null:
		# A link can arrive after the first chunk. Keep links and embedded buttons accessible.
		var overlay := item.element.type == "ContextCardItem" and "](" not in str(item.element.props.get("body", ""))
		var parent := item.control if overlay else item.control.get_child(0)
		if button.get_parent() == null:
			parent.add_child(button)
		elif button.get_parent() != parent:
			button.reparent(parent, false)
		button.flat = overlay
		button.text = "" if overlay else "Select"
		item.extra.card_index = index
		button.visible = clickable
		button.disabled = not final
		button.tooltip_text = "Select card %d" % (index + 1)


## Builds the selected card's context with the keys each reference block sends.
static func card_context(item: Item) -> Dictionary:
	var props := item.element.props
	var context := {"itemIndex": item.extra.card_index, "itemId": props.get("id")}
	match item.element.type:
		"SnippetCardItem":
			context.itemTitle = _string_prop(props.get("lhs"), ["title"])
			context.itemSubtitle = _string_prop(props.get("lhs"), ["subtitle"])
			context.itemValue = _string_prop(props.get("rhs"), ["value"])
		"OverviewCardItem":
			var bottom: Variant = props.get("bottom")
			context.itemTitle = _string_prop(props.get("top"), ["title", "value"])
			context.itemSubtitle = _string_prop(props.get("top"), ["subtitle", "subtext"])
			context.itemMetricValue = bottom.props.get("value") if bottom is Model.Element else null
		"CompositeCardItem":
			var header: Variant = props.get("header")
			var body: Variant = props.get("body")
			var footer: Dictionary = props.get("footer") if props.get("footer") is Dictionary else {}
			var price: Variant = footer.get("price")
			var button: Variant = footer.get("button")
			context.itemHeaderTitle = _string_prop(header, ["title", "value"])
			context.itemHeaderSubtitle = _string_prop(header, ["subtitle", "subtext"])
			context.itemHeaderAlt = _string_prop(header, ["alt"])
			context.itemBodyCount = body.size() if body is Array else 0
			context.itemFooterPrice = price.props.get("value") if price is Model.Element else null
			context.itemFooterButtonLabel = button.props.get("label") if button is Model.Element else null
		"VisualCardItem":
			var body: Variant = props.get("body")
			var tag: Variant = props.get("tag")
			context.itemTag = tag.props.get("text") if tag is Model.Element else null
			context.itemBody = body.props.get("value") if body is Model.Element else null
			context.itemBodySubtext = body.props.get("subtext") if body is Model.Element else null
			context.itemBgImageSrc = props.get("bgImageSrc")
			context.itemBgImageAlt = props.get("bgImageAlt")
		"ContextCardItem":
			var title: Variant = props.get("title")
			context.itemTitle = title.props.get("text", "") if title is Model.Element else (title if title is String else "")
			context.itemBody = props.get("body")
			context.itemBgColor = props.get("bgColor")
			context.itemBgImageSrc = props.get("bgImageSrc")
			context.itemBgImageAlt = props.get("bgImageAlt")
	for key: String in context.keys():
		if context[key] == null:
			context.erase(key)
	return context


static func _string_prop(node: Variant, keys: Array) -> Variant:
	if node is Model.Element:
		for key: String in keys:
			if node.props.get(key) is String:
				return node.props[key]
	return null


static func card_action(item: Item, plan: Variant) -> Variant:
	var context := card_context(item)
	if plan is Dictionary:
		var legacy: Dictionary = plan.duplicate(true)
		legacy.params = legacy.params.merged(context, true) if legacy.get("params") is Dictionary else context
		return legacy
	if not plan is Model.Action:
		return null
	var suffix := "Selected item: " + JSON.stringify(context, "", false)
	var steps: Array = []
	for step: Model.Step in plan.steps:
		if step.name != "ToAssistant":
			steps.append(step)
			continue
		var prefix := ""
		if step.args.size() > 1 and step.args[1] != null:
			prefix = (step.args[1] if step.args[1] is String else JSON.stringify(step.args[1])) + "\n"
		steps.append(Model.Step.new(step.name, [step.args[0], prefix + suffix]))
	return Model.Action.new(steps)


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
			for text: Variant in props.get("tags", []):
				if not text is String:
					continue
				tags.append(Model.Element.new("Tag", {"text": text, "size": props.get("size", "md")},
					"%s.tag%d" % [item.element.statement_id, tags.size()]))
			return {"tags": tags}
		"ImageGallery":
			var images: Array = []
			for image: Variant in props.get("images", []):
				if not image is Dictionary:
					continue
				images.append(Model.Element.new("ImageBlock", {"src": image.get("src", ""), "alt": image.get("alt", image.get("details", ""))},
					"%s.image%d" % [item.element.statement_id, images.size()]))
			return {"images": images}
		"Tabs", "Accordion", "Steps", "ListBlock":
			return {"items": props.get("items")}
		"TabItem", "AccordionItem":
			return {"content": props.get("content")}
		"Modal", "_CarouselSlide":
			return {"children": props.get("children")}
		"SnippetCardItem":
			return {"lhs": props.get("lhs"), "rhs": props.get("rhs")}
		"OverviewCardItem":
			return {"top": props.get("top"), "bottom": props.get("bottom")}
		"VisualCardItem":
			return {"body": props.get("body"), "tag": props.get("tag")}
		"ContextCardItem":
			var title: Variant = props.get("title")
			return {"title": title} if title is Model.Element else {}
		"CompositeCardItem":
			var footer: Dictionary = props.get("footer", {})
			return {"header": props.get("header"), "body": props.get("body"), "footer": [footer.get("price"), footer.get("button")]}
		_:
			return {"items": props.get("items")} if item.element.type in BLOCKS else {}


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
		text += ("\n" if not title.is_empty() else "") + Markdown.convert(subtitle, label)
	if label.text != text:
		label.text = text
	label.visible = not (title.is_empty() and subtitle.is_empty())
