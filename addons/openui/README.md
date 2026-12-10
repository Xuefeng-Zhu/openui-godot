# OpenUI Godot

Render OpenUI Lang as native Godot 4.3+ Controls. Copy this folder into your
project as `addons/openui`. Enable **OpenUI Godot** under **Project > Project
Settings > Plugins**, then add an **OpenUIView** node.

- Call `set_response(program)` for a complete program, or `push(chunk)` followed by `end()` for a stream.
- Add an `OpenUIClient` node to stream from a Chat Completions endpoint. Configure `base_url`, `model`, and `api_key` on the host, or call `configure_from_environment()` to read `OPENUI_BASE_URL`, `OPENUI_MODEL`, and `OPENUI_API_KEY`.
- Generate model instructions with `OpenUIPrompt.generate()`. Register Callables with `view.tools.register(name, callable, descriptor)` and pass `view.tools.descriptions()` as the prompt's `tools` option.
- Connect `view.action` to handle conversation, URL, and custom actions in your game.
- Save generated UI with `view.save_message()` and `view.snapshot_state()`, then reopen both with `view.restore_message(message, snapshot)`.
- Choose **Project > Tools > OpenUI Lang Preview** to paste source, step through streaming chunks, and inspect structured diagnostics.

Include `addons/openui/library/openui-library.json` in the non-resource export filter when packaging a game that uses the bundled library.

MIT-licensed. The bundled OpenUI component definitions are from Thesys's OpenUI project. [Addon license](LICENSE) · [Upstream notice](library/LICENSE)
