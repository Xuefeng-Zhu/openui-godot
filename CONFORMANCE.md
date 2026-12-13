# OpenUI Lang conformance

Renderer `0.2.0` (`6543402`) · Host Godot `4.3.stable.official.77dcf97d8` (Linux ARM64) · [Workflow import and offline suites](.github/workflows/test.yml)

Each row records the result of a specific behavior check. Unverified means there is no recorded result. The latest run included a clean project import, every offline suite, and the CI log guard self-test. Focused runs at `1e15f64` also checked the documented signup example, final stream parity against the reference implementation, and installation into a blank project.

| ID | Behavior | Test file | Status |
|---|---|---|---|
| C1 | OpenUI 1.0 program and mounted interaction fixtures | [Programs](tests/run_conformance.gd), [runtime](tests/run_interactions.gd), [native controls](tests/run_view_interactions.gd) | Unverified |
| C2 | Primary and secondary submissions validate required fields while Cancel, Reset and query refresh remain available | [Native interactions](tests/run_view_interactions.gd) | Unverified |
| C6 | Rejected actions do nothing and omitted actions use the button default | [Native interactions](tests/run_view_interactions.gd) | Unverified |
| C7 | Component properties are opaque to member access, indexing and pluck | [Language tests](tests/run_language_tests.gd) | Unverified |
| C9 | Patches deduplicate names, apply deletions and preserve independent tools and their dependencies | [Language tests](tests/run_language_tests.gd) | Unverified |
| C10 | Serializing a deferred action preserves nested Each bindings | [Language tests](tests/run_language_tests.gd) | Unverified |
| C11 | A fresh stream shows query defaults until completion and then fetches fresh data across chunk boundaries | [Native interactions](tests/run_view_interactions.gd) | Unverified |
| C15 | Completed streams match batch across chunk boundaries including multiline conditionals | [Program conformance](tests/run_conformance.gd), [language tests](tests/run_language_tests.gd) | Unverified |
| C17 | Form controls appear during streaming and wait for stable names and bindings before accepting text | [Native streaming](tests/run_view_streaming.gd), [native interactions](tests/run_view_interactions.gd) | Unverified |
| C24 | Ordered deltas complete once and interruption reports failure | [Loopback SSE](tests/run_llm_socket.gd) | Pass |
| C26 | Mixed children render in order and nullable lists preserve siblings | [Native streaming](tests/run_view_streaming.gd) | Pass |
| H1 | Native widgets use the expected controls, values, styling and layout | [Widgets](tests/run_view_widgets.gd), [native streaming](tests/run_view_streaming.gd) | Unverified |
| H2 | Library extensions reject malformed nested schemas before registration and recover from factory failures | [Custom components and extensions](tests/run_custom_components.gd) | Unverified |
| H3 | CI rejects nonzero exits and engine or script errors during import and offline tests | [Test workflow](.github/workflows/test.yml), [log guard self-test](.github/scripts/test-godot-log-guard.sh) | Pass |
| H4 | A clean addon install renders the quickstart and the offline demo supports native interactions without credentials | [Offline chat demo](tests/run_chat_demo.gd) | Pass |
| H5 | The host bridge handles split UTF-8, ordered deltas, replacement, retry, and complete or truncated SSE responses | [SSE client](tests/run_llm_client.gd), [loopback SSE](tests/run_llm_socket.gd), [offline retry](tests/run_chat_demo.gd) | Pass |
| H6 | An unrelated edit preserves a pending action, replacing the plan cancels its follow-up, and buffering pauses polling | [Native interactions](tests/run_view_interactions.gd) | Unverified |
| H7 | Reset and explicit stream start clear prior diagnostics once | [Language tests](tests/run_language_tests.gd), [custom components](tests/run_custom_components.gd) | Unverified |
| H8 | Page events include typed bound fields and current variable values after Set | [Native interactions](tests/run_view_interactions.gd) | Unverified |
| H9 | Sorting groups Greek letter pairs before comparing case | [Language tests](tests/run_language_tests.gd) | Unverified |

- **H3** The guard rejected zero-exit engine and script errors on stdout and stderr and rejected nonzero exits. Warning-only output passed. The workflow's offline commands completed on Linux ARM64.

## Known upstream limitations

These limitations were observed in the reference language implementation and runtime at `1d57534`. OpenUI Godot uses its own GDScript parser and runtime. The Godot results apply to the cases exercised in this run.

- **C13** A missing operand can be accepted as null without a final diagnostic. Godot reported a final `missing-operand` diagnostic and preserved the rendered content. [Native streaming](tests/run_view_streaming.gd)
- **C16** An unfinished redefinition can leave the previous value visible after stream completion. Godot finalized the newer value across the tested chunk boundaries. [Language tests](tests/run_language_tests.gd)
- **C25** Omitted optional function and action arguments can lose their schema defaults. Godot supplied the schema defaults for the tested custom function and action. [Custom component and extension tests](tests/run_custom_components.gd)
- **C28** An omitted optional component property can reach the widget without its schema default. Godot supplied the declared quantity default to the custom `InventorySlot` widget. [Custom component and extension tests](tests/run_custom_components.gd)
