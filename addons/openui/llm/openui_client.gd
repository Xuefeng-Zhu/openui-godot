class_name OpenUIClient
extends RefCounted
## Phase 3 entry point for HTTPClient and SSE on OpenAI-compatible endpoints.
## The transport will forward chunks to OpenUIRuntime.push() and call end()
## when the response completes.
