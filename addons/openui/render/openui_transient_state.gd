extends RefCounted
## Keeps Callout auto-dismiss timers and Modal dismissal across reconciliation.

const Item = preload("openui_render_item.gd")
const Model = preload("../lang/openui_model.gd")
const Runtime = preload("../lang/openui_runtime.gd")

const CALLOUT_SECONDS := 3.0


## Shows a Callout from its visible prop. A bound Callout starts a timer that
## calls dismiss when it becomes visible or its binding changes.
static func update_callout(item: Item, runtime: Runtime, dismiss: Callable) -> void:
	var binding: Variant = item.element.props.get("visible", true)
	var value: Variant = runtime.read(binding)
	var timer: Timer = item.extra.get("dismiss_timer")
	if binding is Model.Binding:
		item.shell.visible = value if value is bool else (value is String and value == "true")
		if item.shell.visible:
			if timer == null:
				timer = Timer.new()
				timer.one_shot = true
				item.control.add_child(timer)
				timer.timeout.connect(dismiss)
				item.extra.dismiss_timer = timer
			if timer.is_stopped() or item.extra.get("dismiss_binding") != binding.name:
				item.extra.dismiss_binding = binding.name
				timer.start(CALLOUT_SECONDS)
			return
	else:
		item.shell.visible = bool(value)
	if timer != null:
		timer.stop()


## Writes false to the binding that showed the Callout.
static func dismiss_callout(item: Item, runtime: Runtime) -> void:
	if item.extra.has("dismiss_binding"):
		runtime.set_state(item.extra.dismiss_binding, false)


## Opens the Modal when its open prop is true and the user has not closed it.
static func update_modal(item: Item, runtime: Runtime) -> void:
	var props := item.element.props
	var open: Variant = runtime.read(props.get("open"))
	var requested: bool = open if open is bool else (open is String and open == "true")
	if not requested:
		item.extra.erase("dismissed")
	item.control.configure(str(props.get("title", "")), str(props.get("size", "md")),
		requested and not item.extra.get("dismissed", false))


## Handles a Modal close. A bound open prop receives the value; a literal one
## stays closed until the prop turns false and true again.
static func close_modal(item: Item, runtime: Runtime, value: Variant) -> void:
	var binding: Variant = item.element.props.get("open")
	if binding is Model.Binding:
		if not binding.pending:
			runtime.set_state(binding.name, value)
	else:
		item.extra.dismissed = true
		item.control.set_open(false)


## Clears dismissals and stops timers when a new response or edit begins.
static func reset(items: Array) -> void:
	for item: Item in items:
		item.extra.erase("dismissed")
		var timer: Timer = item.extra.get("dismiss_timer")
		if timer != null:
			timer.stop()
