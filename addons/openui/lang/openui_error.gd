class_name OpenUIError
extends RefCounted
## Builds the structural diagnostic objects defined in OpenUI Lang §8.3.

const PARSE_EXCEPTION := "parse-exception"
const RENDER_ERROR := "render-error"
const TOOL_NOT_FOUND := "tool-not-found"
const TOOL_ERROR := "tool-error"
const MCP_ERROR := "mcp-error"


static func make(source: String, code: String, message: String,
		statement_id: String = "", component: String = "", path: String = "",
		hint: String = "", severity: String = "") -> Dictionary:
	var error := {"source": source, "code": code, "message": message}
	var optional := {"statementId": statement_id, "component": component, "path": path,
		"hint": hint, "severity": severity}
	for key: String in optional:
		if not str(optional[key]).is_empty():
			error[key] = optional[key]
	return error


static func path_at(path: String, key: Variant) -> String:
	return path + "/" + str(key).replace("~", "~0").replace("/", "~1")
