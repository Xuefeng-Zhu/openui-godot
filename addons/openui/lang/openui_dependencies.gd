class_name OpenUIDependencies
extends RefCounted
## Tracks references, statement reachability, and query dependency cycles.

class StreamIndex:
	var kinds := {}
	var refs := {}
	var values := {}
	var reads := {}
	var _dependents := {}
	var _acyclic := {}
	var _reach := {}
	var _entry := ""

	func change(name: String, kind: String, targets: Array[String]) -> void:
		var had_name := kinds.has(name)
		var previous: Array = refs.get(name, [])
		if not had_name or kinds[name] != kind or previous != targets:
			if not had_name and kind == "value" and not name.begins_with("$") \
					and targets.is_empty() and not _reach.is_empty():
				if _reach.unresolved.erase(name):
					_reach.reached[name] = true
			else:
				_reach = {}
			for target: String in previous:
				if _dependents.has(target):
					_dependents[target].erase(name)
					if _dependents[target].is_empty():
						_dependents.erase(target)
			for target: String in targets:
				if not _dependents.has(target):
					_dependents[target] = {}
				_dependents[target][name] = true
		if kind.is_empty():
			kinds.erase(name)
			refs.erase(name)
		else:
			kinds[name] = kind
			refs[name] = targets

	func invalidate(changes: Array[String]) -> void:
		var pending := changes.duplicate()
		var seen := {}
		while not pending.is_empty():
			var target: String = pending.pop_back()
			if seen.has(target):
				continue
			seen[target] = true
			values.erase(target)
			reads.erase(target)
			_acyclic.erase(target)
			if _dependents.has(target):
				pending.append_array(_dependents[target].keys())

	func can_cache(name: String, active: Dictionary = {}) -> bool:
		if _acyclic.has(name):
			return _acyclic[name]
		if active.has(name) or active.size() >= 128:
			return false
		active[name] = true
		var safe := true
		for target: String in refs.get(name, []):
			if target.begins_with("$") or not can_cache(target, active):
				safe = false
				break
		active.erase(name)
		_acyclic[name] = safe
		return safe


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
				var locals := scope.duplicate()
				locals["$value"] = true
				pending.append([current.value, locals])
			"call":
				var args: Array = current.args
				for index: int in range(args.size() - 1, -1, -1):
					var locals := scope
					if current.function and current.name == "Each" and index == 2 \
							and args[1].kind == "literal" and args[1].value is String:
						locals = scope.duplicate()
						locals[args[1].value] = true
					pending.append([args[index], locals])
			"component":
				children = current.props.values()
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
		for_merge: bool = false, index: StreamIndex = null) -> Dictionary:
	if index != null and not index._reach.is_empty() and entry == index._entry:
		return index._reach
	var roots: Array[String] = []
	if not entry.is_empty():
		roots.append(entry)
	for name: String in statements:
		var kind: String = statements[name].kind
		if name != entry and kind != "value":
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
	var result := {"reached": reached, "unresolved": unresolved}
	if index != null:
		index._reach = result
		index._entry = entry
	return result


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
static func query_cycles(graph: Dictionary, finished: Array[String] = []) -> Array:
	var reverse := {}
	for name: String in graph:
		reverse[name] = []
	for name: String in graph:
		for dependency: String in graph[name]:
			reverse[dependency].append(name)
	var seen := {}
	# DFS finishes dependencies before their readers. Keep this order for refresh.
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
	var cycles: Array = []
	for index: int in range(finished.size() - 1, -1, -1):
		var name := finished[index]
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
