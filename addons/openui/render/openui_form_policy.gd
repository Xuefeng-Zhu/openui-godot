extends RefCounted
## Decides whether an activated control validates its form before its action runs.

const Item = preload("openui_render_item.gd")
const Model = preload("../lang/openui_model.gd")

## Steps that never submit a form.
const LOCAL_STEPS := ["Set", "Reset", "OpenUrl"]


## Only primary buttons submit their form, as in the reference Button. Their
## ToAssistant, mutation, and custom steps validate. Statements listed in
## exempt_ids skip validation for a single ToAssistant step.
## statements maps statement IDs to the frame's statement records.
static func validates(item: Item, plan: Variant, statements: Dictionary, exempt_ids: Array) -> bool:
	if item.element.type == "Button":
		if item.element.props.get("variant", "primary") != "primary":
			return false
		if plan is Model.Action and plan.steps.size() == 1 and plan.steps[0].name == "ToAssistant" \
				and item.element.statement_id in exempt_ids:
			return false
	if plan is Model.Action:
		for step: Model.Step in plan.steps:
			if step.name == "Run":
				var target: Dictionary = statements.get(step.args[0], {})
				if target.get("kind") == "mutation":
					return true
			elif step.name not in LOCAL_STEPS:
				return true
		return false
	return not plan is Dictionary or plan.get("type") not in ["open_url", "cancel"]
