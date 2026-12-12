# OpenUI Lang conformance

Renderer `0.2.0` (`1e15f64`) · Host Godot `4.3.stable.official.77dcf97d8` (Linux ARM64) · Test command `godot --headless --path . --editor --import`, then `timeout 90s godot --headless --path . --script "res://$suite"` for each `suite` in `tests/run_*.gd`.

Each row records the result of a specific behavior check. Unverified means there is no recorded result for this version. The linked suites provide checked-in coverage. Focused runs also checked the documented signup example, final stream parity against the reference implementation, native button styling, library setup, CI log handling, and installation into a blank project.

| ID | Behavior | Test file | Status |
|---|---|---|---|
| C1 | OpenUI 1.0 program and mounted interaction fixtures | [Programs](tests/run_conformance.gd), [runtime](tests/run_interactions.gd), [native controls](tests/run_view_interactions.gd) | Pass |
| C2 | Signup validates both fields and submits only that form | [Native interactions](tests/run_view_interactions.gd) | Pass |
| C6 | Rejected actions do nothing and omitted actions use the button default | [Native interactions](tests/run_view_interactions.gd) | Pass |
| C15 | Completed streams match batch across chunk boundaries | [Program conformance](tests/run_conformance.gd) | Pass |
| C17 | Text and resolved form controls appear before completion | [Native streaming](tests/run_view_streaming.gd) | Pass |
| C24 | Ordered deltas complete once and interruption reports failure | [Loopback SSE](tests/run_llm_socket.gd) | Pass |
| C26 | Mixed children render in order and nullable lists preserve siblings | [Native streaming](tests/run_view_streaming.gd) | Pass |
| H1 | Native widgets honor size and styling, layout, focus, dismissal, and paging | [Widgets](tests/run_view_widgets.gd), [native streaming](tests/run_view_streaming.gd) | Fail |
| H2 | Library extensions honor their schemas, recover from factory failures, and report setup errors | [Custom components and extensions](tests/run_custom_components.gd) | Fail |
| H3 | CI rejects nonzero exits and engine or script errors during import and offline tests | [Test workflow](.github/workflows/test.yml), [native streaming](tests/run_view_streaming.gd) | Fail |
| H4 | A clean addon install renders the quickstart and the offline demo supports native interactions without credentials | [Offline chat demo](tests/run_chat_demo.gd) | Pass |
| H5 | The host bridge handles split UTF-8, ordered deltas, replacement, retry, and complete or truncated SSE responses | [SSE client](tests/run_llm_client.gd), [loopback SSE](tests/run_llm_socket.gd), [offline retry](tests/run_chat_demo.gd) | Pass |

- **H1** The tested extra-small and large buttons had the same minimum height. The normal and destructive buttons used the same normal-state colors.
- **H2** A missing LibrarySpec produces a load error. The frame and the host error signal omit the resource path and read failure.
- **H3** A suite that exits zero can log an engine or script error and still pass the workflow. The native streaming suite catches these errors in its own run.

## Known upstream limitations

These limitations were observed in the reference language implementation and runtime at `1d57534`. OpenUI Godot uses its own GDScript parser and runtime. The Godot results apply to the cases exercised in this run.

- **C7** Component member access can expose internal properties. Godot exposes the component type through `typeName` in member access and list pluck. [Language tests](tests/run_language_tests.gd)
- **C9** Merging can drop tool dependencies or retain duplicate and deleted names on the first patch. Godot exhibited both behaviors. [Language tests](tests/run_language_tests.gd)
- **C10** Nested loops that reuse a binding can capture the outer value in a deferred action. Godot preserved the inner binding in the original actions and captured the outer value after serializing and reparsing the tree. [Language tests](tests/run_language_tests.gd)
- **C11** A query can show null in place of its declared default while streaming. Godot showed the declared default. [Language tests](tests/run_language_tests.gd)
- **C13** A missing operand can be accepted as null without a final diagnostic. Godot reported a final `missing-operand` diagnostic and preserved the rendered content. [Native streaming](tests/run_view_streaming.gd)
- **C16** An unfinished redefinition can leave the previous value visible after stream completion. Godot finalized the newer value across the tested chunk boundaries. [Language tests](tests/run_language_tests.gd)
- **C25** Omitted optional function and action arguments can lose their schema defaults. Godot supplied the schema defaults for the tested custom function and action. [Custom component and extension tests](tests/run_custom_components.gd)
- **C28** An omitted optional component property can reach the widget without its schema default. Godot supplied the declared quantity default to the custom `InventorySlot` widget. [Custom component and extension tests](tests/run_custom_components.gd)
