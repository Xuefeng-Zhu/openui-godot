# OpenUI Godot

[![Godot tests](https://github.com/Xuefeng-Zhu/openui-godot/actions/workflows/test.yml/badge.svg)](.github/workflows/test.yml)

Stream an LLM response into native Godot Controls. OpenUI Godot turns [OpenUI Lang](https://github.com/thesysdev/openui/blob/main/spec/language.md) into in-game menus, forms, charts, and tools as the model writes them. A generated button can invoke a GDScript Callable, update the game, or continue the conversation.

![Signal Ridge chat showing a generated inventory table and field kit reservation controls](docs/screenshots/chat-dark.png)

[Mission briefing in light theme](docs/screenshots/chat-light.png) · [Gallery in dark theme](docs/screenshots/gallery-dark.png) · [Gallery in light theme](docs/screenshots/gallery-light.png) · [Modal with a paginated table and date picker](docs/screenshots/native-widgets-dark.png)

**Public demo video URL** — Pending Frank's approval to upload.

## Run the demo

Clone the project with Git, or download and unzip the repository's source ZIP.

```sh
git clone https://github.com/Xuefeng-Zhu/openui-godot.git
cd openui-godot
godot --editor --path .
```

With Godot 4.3 or later, open `project.godot` in the extracted folder if you
downloaded the ZIP. Press F5 in the editor. Signal Ridge starts in offline replay
mode without a key. Reserve a field kit to change the game inventory, open the
mission briefing to submit a field note, or choose a suggested follow-up.
**Gallery** opens the Ridgeline Observatory dashboard.

## Install

Copy `addons/openui/` into a Godot 4.3+ project. Enable **OpenUI Godot**
under **Project > Project Settings > Plugins** to register **OpenUIView**
in the Create New Node dialog. The addon is pure GDScript and requires no
autoloads.

### Install from Asset Library

Once a listing is published, search for **OpenUI Godot** in the editor's
**AssetLib** tab. Download the package, install `addons/openui/`, then enable
the plugin in Project Settings. [Asset Library listing draft](docs/asset-library.md)

## Quickstart

Attach this script to a root Control. Use `set_response(source)` to mount a complete response in one call.

```gdscript
extends Control

func _ready() -> void:
	var view := OpenUIView.new()
	add_child(view)
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	view.action.connect(func(event: Dictionary) -> void: print(event))
	view.push('root = Stack([greeting])\n')
	view.push('greeting = TextContent("Hello from Godot!")\n')
	view.end()
```

Use `light_theme` to switch palettes, `control_for(statement_id)` to find a native Control, and `reset()` to clear the response and its state. Set a custom `library` before the first response when using a host-specific LibrarySpec.

While streaming, `pending_placeholder` defaults to `OpenUIView.PendingPlaceholder.OMIT` and omits unresolved component slots as specified by OpenUI Lang 1.0 §4.5. Set it to `OpenUIView.PendingPlaceholder.SHIMMER` to reserve space as the chat demo does. With `animate = false`, those placeholders are static and new Controls appear immediately.

## Stream from an LLM

Set `OPENUI_BASE_URL`, `OPENUI_MODEL`, and, for authenticated endpoints, `OPENUI_API_KEY` in the host environment. Launch the chat scene with `-- --live` to use those settings.

For a self-hosted relay, use chunked SSE over HTTP/1.1 or send
`Connection: close` on a close-delimited response. Godot 4.3 needs the
explicit header for its built-in close framing. OpenUI Godot can also read
an implicitly closed response when the server identifies it as
`Content-Type: text/event-stream`.

```sh
godot --path . res://examples/chat/chat.tscn -- --live
```

In your own scene, call this from a node that is already in the tree and pass it a mounted `OpenUIView`.

```gdscript
func ask(view: OpenUIView, request: String) -> Error:
	var client := OpenUIClient.new()
	add_child(client)
	client.configure_from_environment()
	client.completed.connect(func(_program: String) -> void: client.queue_free())
	client.failed.connect(func(message: String, _status: int) -> void:
		push_warning(message)
		client.queue_free()
	)
	client.cancelled.connect(client.queue_free)
	var system := OpenUIPrompt.generate(view.library, {"tools": view.tools.descriptions()})
	var messages: Array[Dictionary] = [
		{"role": "system", "content": system},
		{"role": "user", "content": request},
	]
	var result := client.start(messages, view)
	if result != OK:
		client.queue_free()
	return result
```

`OpenUIClient` adds `/chat/completions` to the base URL and uses HTTPS certificate verification for TLS endpoints. You can set `base_url`, `api_key`, `model`, and `extra_headers` directly. Keep production credentials in the host or behind a server you control. For multi-turn chat, keep user messages and the program returned by `completed`, and pass the history on the next request.

Use `cancel()` to stop a request. Cancellation and stream failures leave the
latest partial Controls mounted. On failure, `failed(message, status)` reports
the error and `retry_available` lets the host offer a retry. When the user
retries, call `start()` with the same messages, view, and request options.
The chat demo exposes **Stop** during a request and **Retry** after a stop or failure.

## Edit a mounted response

Call `view.begin_edit()` on a completed response, send the patch through
`view.push()`, and commit it with `view.end()`. The completed UI remains
interactive while the patch streams, with automatic polling paused. An edit
merges statements by name and keeps state declarations, queries, mutations,
and the statements reachable from them or from `root`. Matching
native Controls, entered field values, and unchanged query results carry over.
Call `view.cancel_edit()` to discard a buffered patch.

For Chat Completions, generate a prompt with `{"editMode": true}`, include the
current program in the request, and pass `true` as the fourth argument to
`client.start(messages, view, options, true)`. Failure and cancellation discard
the patch. In the offline chat demo, type in **Add a filter note** on the
inventory panel, then choose **Summarize panel** to see the edit in place.

| Preset | Base URL |
| --- | --- |
| `OpenUIClient.NEBIUS` | `https://api.tokenfactory.nebius.com/v1` |
| `OpenUIClient.OPENUI_GATEWAY` | `https://api.thesys.dev/v1` |
| `OpenUIClient.OPENAI` | `https://api.openai.com/v1` |
| `OpenUIClient.OLLAMA` | `http://localhost:11434/v1` |

## Connect GDScript tools

Register a Callable that takes one Dictionary. An optional descriptor advertises its purpose and JSON Schema in the generated system prompt.

```gdscript
func register_tools(view: OpenUIView) -> void:
	view.tools.register("relay_inventory", read_inventory, {
		"description": "Read the number of field kits available at the relay.",
		"outputSchema": {"type": "object", "properties": {"available": {"type": "integer"}}},
	})

func read_inventory(_args: Dictionary) -> Dictionary:
	return {"available": 6}
```

A generated response can display the result with a Query.

```text
root = Stack([summary])
stock = Query("relay_inventory", {}, {available: 0})
summary = TextContent("Field kits available: " + stock.available)
```

Use `Mutation("tool_name", {...})` for writes and `@Run(mutation)` in an action to execute one. If the same action also calls `@Run(query)`, that query refreshes after the write. Return `OpenUIToolProvider.failure(message)` to report a tool failure. `@ToAssistant` and follow-up controls emit `continue_conversation` with the user-facing message, context, and scoped form state. The Signal Ridge [game data](examples/chat/relay_data.gd) and [chat script](examples/chat/chat.gd) show both paths.

The view displays query loading, refresh progress, and failures below the
mounted Controls. **Retry** invokes the failed query again. The existing
Controls keep showing query defaults or the last successful data while the
query runs. Hosts can inspect `view.runtime.query_status(name)` and call
`view.runtime.retry_query(name)` from their own controls.

## Form actions and binding expressions

Primary buttons, the default variant, validate the fields in their form before
an action that sends `@ToAssistant`, runs a mutation, or calls a custom action.
Secondary and tertiary buttons never validate, so a `Back` or `Cancel` button
fires with empty required fields. To exempt a primary button, add its
statement ID to `view.cancel_button_ids`. This exemption applies only to a
single `@ToAssistant` step.

A field can bind directly to a variable or use an assignment expression.
For example, `Input("q", null, null, null, $q = "prefix-" + $value)` reads
from `$q` and evaluates the expression with the edited text as `$value`
on each write.

## Register custom Controls

Create an `OpenUILibrary` for your game and register components before mounting
a response. Pass the same library to the view and to `OpenUIPrompt.generate()`.

```gdscript
func configure_view(view: OpenUIView) -> String:
	var library := OpenUILibrary.new()
	library.register_component("InventorySlot", {
		"type": "object",
		"description": "Show an item and its current inventory count.",
		"properties": {
			"item": {"type": "string"},
			"quantity": {"type": "integer", "minimum": 0},
		},
		"required": ["item", "quantity"],
	}, build_inventory_slot)
	view.library = library
	return OpenUIPrompt.generate(library)

func build_inventory_slot(props: Dictionary) -> Control:
	var label := Label.new()
	label.text = "%s × %d" % [props.item, props.quantity]
	return label
```

The order of `properties` defines the positional arguments in
`InventorySlot("Field kit", 6)`. The builder receives evaluated props and
returns a new, unparented Control. A Control can keep its identity and local
state by implementing `update_openui_props(props: Dictionary, context: OpenUIComponentContext)`.
The factory initializes the Control, and the view calls the update method
when evaluated props change. For factories that rebuild, an invalid return
keeps the last good Control and produces a `render-error` in the frame and
through `errors_changed` on completed responses.

Pass `true` as the fourth argument to `register_component()` to give the
factory a second argument of type `OpenUIComponentContext`.

- `context.mount_children("children", container)` mounts a component-valued
  prop in a Control owned by the factory. An optional index leaves room for
  the factory's native children.
- `await context.dispatch(props.action)` runs an evaluated action with the
  nearest form's values and validation.
- `context.bind_field(name, component_type, value, apply_value, rules)`
  registers a field in the current scope. Connect the returned Callable to
  the Control's change signal. The view calls `apply_value(value, error)`
  while rendering. Set `"x-openui-binding": true` on the value property's
  schema to pass a Lang `$variable` binding through to the field.

Registration returns a Godot `Error` and rejects invalid or occupied names.
[Signal Ridge InventorySlot](examples/chat/inventory_slot.gd)

## Add custom functions and actions

Define argument validation in `spec.schema.functions` and
`spec.schema.actions`. List each function or action's signature and
description in `spec.functions` or `spec.actions` so the model can use it.
Call `configure_extensions(view)` before mounting the first response and use
the returned text as your system prompt.

```gdscript
extends Node

func configure_extensions(view: OpenUIView) -> String:
	var spec := OpenUILibrary.new().document
	spec.schema.functions = {
		"Percent": {
			"params": {
				"type": "object",
				"properties": {
					"value": {"type": "number"},
					"digits": {"type": "integer", "minimum": 0, "maximum": 3, "default": 1},
				},
				"required": ["value"],
			},
			"returns": {"type": "string"},
		},
	}
	spec.schema.actions = {
		"CopyToClipboard": {"params": {
			"type": "object",
			"properties": {
				"text": {"type": "string"},
				"format": {"type": "string", "enum": ["plain", "markdown"], "default": "plain"},
			},
			"required": ["text"],
		}},
	}
	spec.functions = {"Percent": {
		"signature": "Percent(value: number, digits?: number) -> string",
		"description": "Format a ratio as a percentage.",
	}}
	spec.actions = {"CopyToClipboard": {
		"signature": 'CopyToClipboard(text: string, format?: "plain" | "markdown")',
		"description": "Copy text in the given format to the clipboard.",
	}}
	view.library = OpenUILibrary.new(spec)
	view.functions["Percent"] = _percent
	view.action.connect(_on_openui_action)
	return OpenUIPrompt.generate(view.library)

func _percent(params: Dictionary) -> String:
	return "%.*f%%" % [int(params.digits), float(params.value) * 100.0]

func _on_openui_action(event: Dictionary) -> void:
	if event.type == "CopyToClipboard":
		DisplayServer.clipboard_set(event.params.text)
```

```openui-lang
root = Stack([result, copy])
result = TextContent(@Percent(0.35))
copy = Button("Copy", @CopyToClipboard("35.0%"))
```

`@Percent(0.35)` renders `35.0%` with the default precision. Clicking
**Copy** emits `CopyToClipboard` with `params.text` set to `"35.0%"` and
`params.format` set to `"plain"`. The handler copies the text as supplied,
which can also contain Markdown when `format` is `"markdown"`.
Invalid arguments such as `@Percent("35")` produce a diagnostic.
Clicking a button whose action is `@CopyToClipboard(35)` emits no event.

## Save and reopen a response

Use `view.snapshot_state()` to copy mutable variables and scoped field values.
The `state_changed(snapshot)` signal supplies an updated copy after the store
changes. Call `view.restore_state(snapshot)` to update a mounted response in
place.

Save the source and the user state together using any host storage:

```gdscript
var saved := {
	"message": view.save_message({
		"attributes": {"library": "mission-ui"},
		"context": {"mission": "Signal Ridge"},
	}),
	"state": view.snapshot_state(),
}
# Configure the new view with the same library, functions, and tools first.
reopened_view.restore_message(saved.message, saved.state)
```

The message retains source content, context, attributes, and the completion
marker. Reopened partial responses can accept more `push()` calls and finish
with `end()`. Tool results and native Control state are transient. Use
`OpenUISource.parse_message()` and `OpenUISource.build_message()` for the
same framing outside a view.

## Generate a system prompt

`OpenUIPrompt.generate(library, options)` follows the local lang-core generator
at `1d575349`. It includes registered components and accepts upstream options
such as `tools`, `bindings`, `editMode`, and `inlineMode`. Explicit options
override the library's `promptOptions` by key. The headless prompt suite compares
UTF-8 bytes with outputs generated using Node from the pinned TypeScript source.

## Preview Lang from the Godot editor

With the plugin enabled, choose **Project > Tools > OpenUI Lang Preview**.
You can also open [the preview scene](addons/openui/editor/openui_preview.tscn)
and run it with **F6**. Paste a Lang program, set the number of characters per
chunk, and use **Step** to replay it. **Finalize** ends the stream after the
last chunk. **Finish** sends the rest of the source and finalizes in one click.
**Reset** clears the replay and keeps your source.

The scene uses the bundled library and the regular `OpenUIView`. The statement
list updates as source arrives. Select a diagnostic to see the full structured
payload. The preview runs without remote images or registered host tools.

## Customize the theme

Open `addons/openui/themes/openui_dark.tres` or `openui_light.tres` in Godot's
Theme editor to see the native control styles and the OpenUI theme properties.
Set **Custom Theme** on an `OpenUIView` in the Inspector, or assign your
resource before or after mounting a response.

```gdscript
view.custom_theme = preload("res://ui/my_openui_theme.tres")
```

OpenUIView merges your resource over its dark or light palette. You can
override a single entry, such as the `OpenUIChart` color `series_0` or the
`OpenUIModal` constant `width_md`. The view keeps your overrides when
`light_theme` changes. Assign `null` to restore the active bundled palette.

## Conformance

See [OpenUI Lang conformance](CONFORMANCE.md) for the recorded renderer and host checks.

Import the project once with `godot --headless --path . --editor --import`,
then run a suite with `godot --headless --path . --script res://tests/run_conformance.gd`.
The workflow runs all twelve `tests/run_*.gd` scripts. They use local fixtures,
fake transports, and loopback sockets. [Godot tests workflow](.github/workflows/test.yml)

| Suite | Godot 4.3 at `515bf01` |
| --- | ---: |
| OpenUI Lang 1.0 level 1 | 59/59 |
| Final batch equality across chunk partitions | 24/24 |
| Level 2 runtime interactions | 12/12 |
| Language regression tests | 32/32 |
| Level 2 native Control interactions | 12/12 |
| Native field submission, selection, and rejected actions | Passed |
| Growing state names and event payloads | Passed |
| Native query loading, errors, retry, and edits | Passed |
| Native mutation during an unrelated edit | Passed |
| Published ticket tracker mutation failure | Passed |
| View state and stored-message round trip | Passed |
| Native streaming, discarded defaults, and Markdown links | 30/30 |
| Retained native controls, creation-time props, and card context | 16/16 |
| Nullable native lists | 7/7 |
| Streamed bundled examples match batch output | 6/6 |
| Standalone native component signatures and rendered props | 84/84 |
| SSE client with fake transport | 15/15 |
| SSE client over loopback sockets | 4/4 |
| LibrarySpec prompt generation and upstream byte parity | 6/6 |
| Editor preview replay and structured diagnostics | 8/8 |
| Offline chat interactions, edits, scroll following, and retry | 19/19 |
| Native modal overlay | 8/8 |
| Native Callout auto-dismiss | 3/3 |
| Native table | 6/6 |
| Native date picker | 7/7 |
| Native buttons | 6/6 |
| Custom components, functions, and actions | 44/44 |
| Bundled themes and custom overrides | 5/5 |
| Native Stack layout | 4/4 |

### Streaming benchmark

`push()` compiles the new source and evaluates it once with the runtime's state
and tool data. The view reconciles the latest frame at most once per process
frame, and `end()` mounts the final result immediately. `OpenUIClient` combines
SSE deltas from one transport poll when there are no `delta` signal listeners.
Listeners receive each original delta after its view frame is evaluated.

Run `godot --headless --path . --script res://tests/bench_stream.gd` to time
the recorded gallery response and a 160-label stream. The latter reports total
and reconciliation p50 and p95 for the first and last 40 label updates.
In the gallery run below on Godot 4.3 headless (Linux ARM64), seven
measured runs yielded 294 deltas of up to 38 characters in each mode. The SSE
transport fed up to eight deltas per poll.

| Main-thread work | Before p50 / p95 | After p50 / p95 |
| --- | ---: | ---: |
| Direct time to first Control | 7.607 / 7.866 ms | 7.942 / 12.225 ms |
| Direct push and reconciliation per delta | 6.080 / 10.561 ms | 4.105 / 7.466 ms |
| SSE time to first Control | 13.216 / 15.482 ms | 5.363 / 6.833 ms |
| SSE ingest and reconciliation per burst | 35.248 / 74.910 ms | 7.102 / 9.776 ms |
| SSE total per delta, amortized within a burst | 4.972 / 9.748 ms | 0.965 / 1.432 ms |

Time to first Control counts the measured work through the first mount. The
benchmark excludes frame waits, layout, network I/O, and GPU drawing.

## Component coverage

| Family | Native rendering | Current gaps |
| --- | --- | --- |
| Layout and navigation | Stacks, cards, tabs, accordion, steps, horizontal carousels, and modal overlays with Escape dismissal and trapped focus | Some alignment and justification values use the default Godot layout. |
| Text and actions | Markdown, code, headings, callouts, tags, icons, metrics, buttons, and follow-ups | Markdown covers headings, emphasis, lists, code, and links. Icons use a small glyph map. |
| Forms | Native inputs and selections, scoped validation, and keyboard-operated calendars for single dates and ranges | Option cards render as text choices. |
| Tables and lists | Tabular grids with ten rows per page and embedded Controls, editable grid cells, and key/value rows | Read-only table columns share a grid and use basic text and number alignment. |
| Images and cards | HTTP(S) PNG, JPEG, and WebP, image grids, and bundled card variants | Image gallery modal previews are pending. |
| Charts | Bar, horizontal and stacked bar, line, area, pie, radial, radar, and scatter | Natural interpolation uses straight segments. Scatter uses x and y only. |
| Custom components | Registered factories build native Controls from evaluated LibrarySpec props. The generated prompt includes their signatures. | An optional update method retains the Control across prop changes. |

## Architecture and exports

- [Language core](addons/openui/lang/) incrementally parses and evaluates programs against the LibrarySpec. The shared runtime owns bindings, form data, validation, actions, and tool lifecycles.
- [Renderer](addons/openui/render/) retains native Control nodes across frames by statement ID and position. Placeholders fill in as their definitions arrive.
- [LLM integration](addons/openui/llm/) generates the system prompt, decodes SSE content deltas, and finalizes a view after a complete response.

If you export a game using the bundled library, add `addons/openui/library/openui-library.json` to Godot's non-resource export filter. When exporting this demo project, also include `examples/chat/replays.json` and `examples/gallery/gallery_response.oui`. [Godot export filters](https://docs.godotengine.org/en/4.3/tutorials/export/exporting_projects.html#resource-options)

## License and credits

OpenUI Godot is MIT-licensed. The bundled LibrarySpec and conformance fixtures come from Thesys's [OpenUI](https://github.com/thesysdev/openui) project under the MIT license. The prompt generator follows the OpenUI Lang specification and draws on the upstream TypeScript generator and the sibling OpenUI Jupyter port. [Addon license](LICENSE) · [Upstream library notice](addons/openui/library/LICENSE) · [Fixture notice](tests/fixtures/LICENSE)
