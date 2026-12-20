# OpenUI Lang conformance

Renderer `0.2.0` (`fe4d422`) · Host Godot `4.3.stable.official.77dcf97d8` (Linux x86_64) · [Workflow import and offline suites](.github/workflows/test.yml)

Each row records the result of a specific behavior check. The recorded run at `fe4d422` included a clean project import, every offline suite, and the CI log guard self-test. Focused runs at `1e15f64` also checked the documented signup example, final stream parity against the reference implementation, and installation into a blank project.

IDs are stable labels, so later checks never renumber earlier ones. Missing numbers, such as C3 and C5, have never had a row or a recorded result in this file, so no check was dropped. C16, C25 and C28 appear only under [Known upstream limitations](#known-upstream-limitations).

| ID | Behavior | Test file | Status |
|---|---|---|---|
| C1 | OpenUI 1.0 program and mounted interaction fixtures | [Programs](tests/run_conformance.gd), [runtime](tests/run_interactions.gd), [native controls](tests/run_view_interactions.gd) | Pass |
| C2 | Primary submissions validate required fields while secondary buttons, Reset and query refresh remain available | [Native interactions](tests/run_view_interactions.gd) | Pass |
| C4 | Assignment bindings read the target variable and transform field edits using `$value` | [Native interactions](tests/run_view_interactions.gd) | Pass |
| C6 | Rejected actions do nothing and omitted actions use the button default | [Native interactions](tests/run_view_interactions.gd) | Pass |
| C7 | Component properties are opaque to member access, indexing and pluck | [Language tests](tests/run_language_tests.gd) | Pass |
| C8 | Decimal formatting rounds the original fraction for `1 / 7` | [Language tests](tests/run_language_tests.gd) | Pass |
| C9 | Patches deduplicate names, apply deletions and preserve independent tools and their dependencies after implicit closure | [Native streaming](tests/run_view_streaming.gd), [Language tests](tests/run_language_tests.gd) | Pass |
| C10 | Serialization preserves nested Each bindings and field assignment expressions | [Language tests](tests/run_language_tests.gd) | Pass |
| C11 | Fresh streams show defaults until completion. Refreshes wait for upstream queries in either declaration order | [Native interactions](tests/run_view_interactions.gd), [language tests](tests/run_language_tests.gd) | Pass |
| C13 | Malformed statements report diagnostics, unsupported filters return no matches and computed nulls retain array positions | [Language tests](tests/run_language_tests.gd) | Pass |
| C15 | Completed streams match batch across chunk boundaries including multiline conditionals | [Program conformance](tests/run_conformance.gd), [language tests](tests/run_language_tests.gd) | Pass |
| C17 | Form controls appear during streaming and wait for stable names and bindings before accepting text | [Native streaming](tests/run_view_streaming.gd), [native interactions](tests/run_view_interactions.gd) | Pass |
| C24 | Ordered deltas complete once and interruption reports failure | [Loopback SSE](tests/run_llm_socket.gd) | Pass |
| C26 | Mixed children and nullable lists preserve siblings. Sparse tables retain edit coordinates | [Language tests](tests/run_language_tests.gd), [native streaming](tests/run_view_streaming.gd) | Pass |
| H1 | Native widgets use the expected controls, values, styling and layout, retain tab focus, update separator orientation and dispatch contextual card actions | [Widgets](tests/run_view_widgets.gd), [native streaming](tests/run_view_streaming.gd) | Pass |
| H2 | Library extensions reject malformed nested schemas before registration and recover from factory failures | [Custom components and extensions](tests/run_custom_components.gd) | Pass |
| H3 | CI rejects silent nonzero exits and engine or script errors during import and offline tests | [Test workflow](.github/workflows/test.yml), [log guard self-test](.github/scripts/test-godot-log-guard.sh) | Pass |
| H4 | A clean addon install renders the quickstart and the offline demo supports native interactions without credentials | [Offline chat demo](tests/run_chat_demo.gd) | Pass |
| H5 | The host bridge handles split UTF-8, ordered deltas, replacement, retry, and complete or truncated SSE responses | [SSE client](tests/run_llm_client.gd), [loopback SSE](tests/run_llm_socket.gd), [offline retry](tests/run_chat_demo.gd) | Pass |
| H6 | An unrelated edit preserves a pending action, replacing the plan cancels its follow-up, and buffering pauses polling | [Native interactions](tests/run_view_interactions.gd) | Pass |
| H7 | Reset and explicit stream start clear prior diagnostics once | [Language tests](tests/run_language_tests.gd), [custom components](tests/run_custom_components.gd) | Pass |
| H8 | Page events include typed bound fields and current variable values after Set | [Native interactions](tests/run_view_interactions.gd) | Pass |
| H9 | Sorting groups Greek letter pairs before comparing case | [Language tests](tests/run_language_tests.gd) | Pass |

## Known upstream limitations

These limitations were observed in the reference language implementation and runtime at `1d57534`. OpenUI Godot uses its own GDScript parser and runtime. The Godot results apply to the cases exercised in this run.

- **C13** A missing operand can be accepted as null without a final diagnostic. Godot reported a final `missing-operand` diagnostic and preserved the rendered content. [Native streaming](tests/run_view_streaming.gd)
- **C16** An unfinished redefinition can leave the previous value visible after stream completion. Godot finalized the newer value across the tested chunk boundaries. [Language tests](tests/run_language_tests.gd)
- **C25** Omitted optional function and action arguments can lose their schema defaults. Godot supplied the schema defaults for the tested custom function and action. [Custom component and extension tests](tests/run_custom_components.gd)
- **C28** An omitted optional component property can reach the widget without its schema default. Godot supplied the declared quantity default to the custom `InventorySlot` widget. [Custom component and extension tests](tests/run_custom_components.gd)
