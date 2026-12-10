extends SceneTree
## Manual live check (not part of CI): streams one answer from OPENUI_BASE_URL/OPENUI_MODEL
## into an OpenUIView and prints diagnostics. Example on a sandboxed VM:
##   python3 tools/dev_relay.py &  OPENUI_BASE_URL=http://127.0.0.1:8787/v1 OPENUI_API_KEY=x \
##   OPENUI_MODEL=Qwen/Qwen3-30B-A3B-Instruct-2507 godot --headless --path . --script res://tests/live_smoke.gd
const Client = preload("res://addons/openui/llm/openui_client.gd")
const View = preload("res://addons/openui/render/openui_view.gd")
const Prompt = preload("res://addons/openui/llm/openui_prompt.gd")

func _initialize() -> void:
	var view: View = View.new()
	root.add_child(view)
	var client: Client = Client.new()
	root.add_child(client)
	client.configure_from_environment()
	var chunks := [0]
	client.delta.connect(func(_t: String) -> void: chunks[0] += 1)
	client.completed.connect(func(text: String) -> void:
		print("completed: %d deltas, %d chars" % [chunks[0], text.length()])
		print(text)
		print("view children: ", view.get_child_count())
		quit(0))
	client.failed.connect(func(m: String, s: int) -> void:
		print("failed %d: %s" % [s, m]); quit(1))
	var messages: Array[Dictionary] = [{"role": "system", "content": Prompt.generate()}, {"role": "user", "content": "Show a small dashboard of three metrics for a space station and a button to refresh."}]
	var err := client.start(messages, view, {"max_tokens": 4000})
	if err != OK:
		print("start error ", err); quit(2)
