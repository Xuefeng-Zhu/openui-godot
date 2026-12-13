class_name OpenUISyntax
extends RefCounted
## Finds stable statement boundaries and parses expressions by precedence.

const Lexer = preload("openui_lexer.gd")
const Values = preload("openui_values.gd")
const Diagnostic = preload("openui_error.gd")
const CLOSING := {"(": ")", "[": "]", "{": "}"}
const PRECEDENCE := {
	"||": 1, "&&": 2, "==": 3, "!=": 3, ">": 4, "<": 4, ">=": 4, "<=": 4,
	"+": 5, "-": 5, "*": 6, "/": 6, "%": 6,
}
const MAX_DEPTH := 96

class Scan:
	var completed: Array[Dictionary] = []
	var tail: Dictionary = {}
	var consumed := 0
	var incomplete := false
	var completed_errors: Array[Dictionary] = []
	var tail_errors: Array[Dictionary] = []


var _lexer := Lexer.new()
var _tokens: Array[Lexer.Token] = []
var _source := ""
var _unprefixed: Dictionary
var _index := 0
var _failed := false
var _depth_exceeded := false
var _missing_operand := ""
var _partial_state := false
var _non_space := RegEx.create_from_string("\\S")


func _init(unprefixed: Dictionary = {}) -> void:
	_unprefixed = unprefixed


func scan(source: String, stream_source: String = "") -> Scan:
	var result := Scan.new()
	var lexed := _lexer.scan(source, stream_source)
	var line: Array[Lexer.Token] = []
	var brackets: Array[String] = []
	var branches: Array[bool] = []
	_source = source
	for token: Lexer.Token in lexed.tokens:
		var kind := token.kind
		if kind == "\n":
			if not brackets.is_empty() or not branches.is_empty():
				continue
			var next := _non_space.search(source, token.end)
			if next == null:
				break
			if next.get_string() == "?":
				continue
			var complete := _statement(line, token.start, result.completed_errors)
			if not complete.is_empty():
				result.completed.append(complete)
			line = []
			result.consumed = token.end
			continue
		if kind in [")", "]", "}"]:
			if brackets.is_empty() or brackets.back() != kind:
				continue
			brackets.pop_back()
		elif CLOSING.has(kind):
			brackets.append(CLOSING[kind])
		if brackets.is_empty():
			if kind == "?":
				branches.append(false)
			elif kind == ":" and not branches.is_empty():
				branches[-1] = true
			elif kind in Lexer.VALUE_TOKENS or kind == "}":
				while not branches.is_empty() and branches.back():
					branches.pop_back()
		line.append(token)
	result.incomplete = lexed.open_string or not brackets.is_empty()
	# Keep a reparsable statement for merge without changing the stream offsets.
	if lexed.open_string and stream_source.is_empty():
		var last: Lexer.Token = line.back()
		_source = source.left(last.start) + JSON.stringify(last.value)
	brackets.reverse()
	for closing: String in brackets:
		line.append(Lexer.Token.new(closing, closing, source.length(), source.length()))
	if stream_source.is_empty() and not brackets.is_empty():
		_source += "".join(brackets)
	result.tail = _statement(line, _source.length(), result.tail_errors, stream_source.is_empty())
	_tokens = []
	_source = ""
	return result


func _statement(line: Array[Lexer.Token], end: int, errors: Array[Dictionary], stable: bool = true) -> Dictionary:
	if line.size() < 3 or line[0].kind not in ["name", "state"] or line[1].kind != "=":
		return {}
	_tokens = line
	_index = 2
	_failed = false
	_depth_exceeded = false
	_missing_operand = ""
	_partial_state = false
	var id: String = line[0].value
	var expression := _expression(0, 0)
	if _depth_exceeded or (not _failed and not _within_tree_limit(expression)):
		errors.append(Diagnostic.make("parser", Diagnostic.PARSE_EXCEPTION,
			"Statement exceeds the expression nesting limit", id))
		return {}
	if _failed:
		if stable:
			errors.append(Diagnostic.make("parser", Diagnostic.PARSE_EXCEPTION, "Invalid expression in " + id, id))
		return {}
	if not _missing_operand.is_empty():
		errors.append(Diagnostic.make("parser", "missing-operand",
			"Missing right operand for '%s'. Using null." % _missing_operand, id, "", "", "", "warning"))
	var kind := "state" if id.begins_with("$") else "value"
	if expression.kind == "call" and not expression.function and expression.name in ["Query", "Mutation"]:
		kind = expression.name.to_lower()
	return {"id": id, "kind": kind, "expression": expression, "partial_state": _partial_state,
		"source": _source.substr(line[0].start, end - line[0].start).strip_edges()}


func _within_tree_limit(expression: Dictionary) -> bool:
	# Validate the resulting tree as well as recursive grammar calls. A long
	# chain of left-associative operators is parsed iteratively.
	var pending: Array = [[expression, 0]]
	while not pending.is_empty():
		var item: Array = pending.pop_back()
		var tree: Variant = item[0]
		var depth: int = item[1]
		if depth >= MAX_DEPTH * 2:
			return false
		var children: Array = tree.values() if tree is Dictionary else tree
		for child: Variant in children:
			if child is Dictionary or child is Array:
				pending.append([child, depth + 1])
	return true


func _peek() -> String:
	return _tokens[_index].kind if _index < _tokens.size() else ""


func _take() -> Lexer.Token:
	if _index >= _tokens.size():
		_failed = true
		return Lexer.Token.new("", null, 0, 0)
	var token := _tokens[_index]
	_index += 1
	return token


func _accept(kind: String) -> bool:
	if _peek() != kind:
		return false
	_index += 1
	return true


func _expect(kind: String) -> void:
	if not _accept(kind):
		_failed = true


func _expression(minimum: int, depth: int) -> Dictionary:
	if depth >= MAX_DEPTH:
		_depth_exceeded = true
		_failed = true
	if _failed:
		return {"kind": "literal", "value": null}
	var left: Dictionary
	if _peek() in ["!", "-"]:
		var operator := _take().kind
		left = {"kind": "unary", "operator": operator, "value": _expression(7, depth + 1)}
	else:
		left = _primary(depth)
		var chain := 0
		while not _failed and _peek() in [".", "["]:
			chain += 1
			if chain >= MAX_DEPTH:
				_depth_exceeded = true
				_failed = true
				break
			if _accept("."):
				left = {"kind": "member", "value": left, "key": {"kind": "literal", "value": _key(_take())}}
			else:
				_take()
				left = {"kind": "index", "value": left, "key": _expression(0, depth + 1)}
				_expect("]")
	var operators := 0
	while not _failed and int(PRECEDENCE.get(_peek(), -1)) >= minimum:
		operators += 1
		if operators >= MAX_DEPTH:
			_depth_exceeded = true
			_failed = true
			break
		var operator := _take().kind
		var right: Dictionary
		if _peek() in ["", ")", "]", "}", ",", ":"]:
			_missing_operand = operator
			right = {"kind": "literal", "value": null}
		else:
			right = _expression(int(PRECEDENCE[operator]) + 1, depth + 1)
		left = {"kind": "binary", "operator": operator, "left": left, "right": right}
	if not _failed and minimum == 0 and _accept("?"):
		var yes := _expression(0, depth + 1)
		_expect(":")
		left = {"kind": "ternary", "test": left, "yes": yes, "no": _expression(0, depth + 1)}
	return left


func _primary(depth: int) -> Dictionary:
	var token := _take()
	match token.kind:
		"literal", "number", "string":
			return {"kind": "literal", "value": token.value}
		"partial-state":
			_partial_state = true
			return {"kind": "partial-state", "name": token.value}
		"(":
			var value := _expression(0, depth + 1)
			_expect(")")
			return value
		"[":
			return {"kind": "array", "items": _sequence("]", depth)}
		"{":
			var entries: Array[Dictionary] = []
			while not _failed and not _accept("}"):
				if _accept(","):
					continue
				var key := _key(_take())
				_expect(":")
				entries.append({"key": key, "value": _expression(0, depth + 1)})
			return {"kind": "object", "entries": entries}
		"name", "state", "function":
			var name: String = token.value
			if token.kind == "state" and _accept("="):
				return {"kind": "assign", "name": name, "value": _expression(0, depth + 1)}
			if _accept("("):
				var args := _sequence(")", depth)
				if token.kind == "function" or (Lexer.is_component_start(name.unicode_at(0)) and not _unprefixed.has(name)):
					return {"kind": "call", "name": name, "function": token.kind == "function", "args": args}
			if token.kind != "function":
				return {"kind": "ref", "name": name}
	_failed = true
	return {"kind": "literal", "value": null}


func _sequence(closing: String, depth: int) -> Array[Dictionary]:
	var items: Array[Dictionary] = []
	while not _failed and not _accept(closing):
		if not _accept(","):
			items.append(_expression(0, depth + 1))
	return items


func _key(token: Lexer.Token) -> String:
	match token.kind:
		"name", "string":
			return token.value
		"state":
			return str(token.value).substr(1)
		"number":
			return Values.string(token.value) if token.value != null else "?"
		"literal":
			return _source.substr(token.start, token.end - token.start)
	return "?"
