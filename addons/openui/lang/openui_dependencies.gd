class_name OpenUIDependencies
extends RefCounted
## Tracks references, statement reachability, and query dependency cycles.

static func references(expression: Dictionary) -> Array[String]:
	var names: Array[String] = []
	var pending: Array = [[expression, {}]]
	while not pending.is_empty():
		var work: Array = pending.pop_back()
		var current: Dictionary = work[0]
		var scope: Dictionary = work[1]
		var children: Array = []
		match current.kind:
			"ref":
				if not scope.has(current.name):
					names.append(current.name)
			"assign":
				names.append(current.name)
				children = [current.value]
			"call":
				var args: Array = current.args
				for index: int in range(args.size() - 1, -1, -1):
					var locals := scope
					if current.function and current.name == "Each" and index == 2 							and args[1].kind == "literal" and args[1].value is String:
						locals = scope.duplicate()
						locals[args[1].value] = true
					pending.append([args[index], locals])
			"array":
				children = current.items
			"object":
				for entry: Dictionary in current.entries:
					children.append(entry.value)
			"binary":
				children = [current.left, current.right]
			"ternary":
				children = [current.test, current.yes, current.no]
			"member", "index":
				children = [current.value, current.key]
			"unary":
				children = [current.value]
		for index: int in range(children.size() - 1, -1, -1):
			pending.append([children[index], scope])
	return names


static func reachable(statements: Dictionary, entry: String, refs: Dictionary,
		for_merge: bool = false) -> Dictionary:
	var roots: Array[String] = []
	if not entry.is_empty():
		roots.append(entry)
	for name: String in statements:
		var kind: String = statements[name].kind
		if name != entry and (kind == "state" or (not for_merge and kind != "value")):
			roots.append(name)
	var reached := {}
	var active := {}
	var unresolved := {}
	var pending: Array = []
	_enqueue(pending, roots)
	while not pending.is_empty():
		var item: Array = pending.pop_back()
		var name: String = item[0]
		if item[1]:
			active.erase(name)
		elif active.has(name) or not statements.has(name):
			unresolved[name] = true
		elif not reached.has(name):
			reached[name] = true
			active[name] = true
			pending.append([name, true])
			var children: Array[String] = []
			for target: String in refs[name]:
				if for_merge and statements.has(target):
					children.append(target)
				elif not for_merge and not target.begins_with("$") \
						and (not statements.has(target) or statements[target].kind == "value"):
					children.append(target)
			_enqueue(pending, children)
	return {"reached": reached, "unresolved": unresolved}


static func _enqueue(pending: Array, names: Array) -> void:
	for index: int in range(names.size() - 1, -1, -1):
		pending.append([names[index], false])


static func query_reads(call: Dictionary, statements: Dictionary, refs: Dictionary) -> Dictionary:
	var pending: Array[String] = []
	for argument: Dictionary in call.args.slice(0, 2):
		pending.append_array(references(argument))
	var seen := {}
	var queries := {}
	var state := {}
	while not pending.is_empty():
		var name: String = pending.pop_back()
		if seen.has(name):
			continue
		seen[name] = true
		if name.begins_with("$"):
			state[name] = true
		elif statements.has(name):
			match statements[name].kind:
				"query": queries[name] = true
				"value": pending.append_array(refs[name])
	return {"queries": queries.keys(), "state": state.keys()}


## Iterative Kosaraju traversal keeps long chains off the GDScript stack.
static func query_cycles(graph: Dictionary) -> Array:
	var reverse := {}
	for name: String in graph:
		reverse[name] = []
	for name: String in graph:
		for dependency: String in graph[name]:
			reverse[dependency].append(name)
	var seen := {}
	var finished: Array[String] = []
	for name: String in graph:
		var pending: Array = [[name, false]]
		while not pending.is_empty():
			var item: Array = pending.pop_back()
			var target: String = item[0]
			if item[1]:
				finished.append(target)
			elif not seen.has(target):
				seen[target] = true
				pending.append([target, true])
				_enqueue(pending, graph[target])
	seen.clear()
	finished.reverse()
	var cycles: Array = []
	for name: String in finished:
		var group: Array[String] = []
		var neighbors: Array = [name]
		while not neighbors.is_empty():
			var target: String = neighbors.pop_back()
			if seen.has(target):
				continue
			seen[target] = true
			group.append(target)
			neighbors.append_array(reverse[target])
		if group.size() > 1 or (not group.is_empty() and name in graph[name]):
			group.sort()
			cycles.append(group)
	return cycles
