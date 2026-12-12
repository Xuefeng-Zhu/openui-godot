# OpenUI Lang conformance

Renderer `0.2.0` (`6543402`) · Host Godot `4.3.stable.official.77dcf97d8` (Linux ARM64) · [Workflow import and offline suites](.github/workflows/test.yml)

Each row records the result of a specific behavior check. Unverified means there is no recorded result. The latest run included a clean project import, every offline suite, and the CI log guard self-test. Focused runs at `1e15f64` also checked the documented signup example, final stream parity against the reference implementation, and installation into a blank project.

| ID | Behavior | Test file | Status |
|---|---|---|---|
| C1 | OpenUI 1.0 program and mounted interaction fixtures | [Programs](tests/run_conformance.gd), [runtime](tests/run_interactions.gd), [native controls](tests/run_view_interactions.gd) | Pass |
| C2 | Signup validates both fields and submits only that form | [Native interactions](tests/run_view_interactions.gd) | Pass |
| C6 | Rejected actions do nothing and omitted actions use the button default | [Native interactions](tests/run_view_interactions.gd) | Pass |
| C15 | Completed streams match batch across chunk boundaries | [Program conformance](tests/run_conformance.gd) | Pass |
| C17 | Text and resolved form controls appear before completion | [Native streaming](tests/run_view_streaming.gd) | Pass |
| C24 | Ordered deltas complete once and interruption reports failure | [Loopback SSE](tests/run_llm_socket.gd) | Pass |
| C26 | Mixed children render in order and nullable lists preserve siblings | [Native streaming](tests/run_view_streaming.gd) | Pass |
| H1 | Native widgets honor size and styling, layout, focus, dismissal, and paging | [Widgets](tests/run_view_widgets.gd), [native streaming](tests/run_view_streaming.gd) | Pass |
| H2 | Library extensions honor their schemas, recover from factory failures, and report setup errors | [Custom components and extensions](tests/run_custom_components.gd) | Pass |
| H3 | CI rejects nonzero exits and engine or script errors during import and offline tests | [Test workflow](.github/workflows/test.yml), [log guard self-test](.github/scripts/test-godot-log-guard.sh) | Pass |
| H4 | A clean addon install renders the quickstart and the offline demo supports native interactions without credentials | [Offline chat demo](tests/run_chat_demo.gd) | Pass |
| H5 | The host bridge handles split UTF-8, ordered deltas, replacement, retry, and complete or truncated SSE responses | [SSE client](tests/run_llm_client.gd), [loopback SSE](tests/run_llm_socket.gd), [offline retry](tests/run_chat_demo.gd) | Pass |

- **H1** Measured minimum button widths and heights increased from extra-small through large. Destructive fills differed from the corresponding normal button fills in both palettes. A retained sized button applied the host theme override.
- **H2** Missing, unreadable, and malformed LibrarySpec resources produced diagnostics with the path and cause in the frame and the host signal. The default setup rendered `Hello` with no diagnostics.
- **H3** The guard rejected zero-exit engine and script errors on stdout and stderr and rejected nonzero exits. Warning-only output passed. The workflow's offline commands completed on Linux ARM64.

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
