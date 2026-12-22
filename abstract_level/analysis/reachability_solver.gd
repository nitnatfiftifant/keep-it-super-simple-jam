extends RefCounted
class_name ReachabilitySolver

static func solve(model: QuestModel, max_states: int = 10000, cancellation_token: Variant = null) -> Dictionary:
	if _is_cancelled(cancellation_token):
		return _cancelled_result(0)
	if model.goal_entity_ids.is_empty():
		return {"status": "NO_GOAL", "explored_states": 0, "reason": "Не заданы цели в goal_entity_ids."}
	if max_states <= 0:
		return {"status": "INCONCLUSIVE", "explored_states": 0, "reason": "Лимит перебора состояний должен быть положительным."}

	var initial_state := QuestState.new()
	initial_state.initialize_for_level(model)
	var states: Array = [initial_state]
	var parents: Array[int] = [-1]
	var via: Array[String] = [""]
	var edges: Array = [[]]
	var visited: Dictionary = {_state_fingerprint(states[0]): 0}
	var queue: Array[int] = [0]
	var queue_head := 0
	var explored_states := 0
	var goal_indices: Array[int] = []
	var max_parallel_actions := 0

	while queue_head < queue.size():
		if _is_cancelled(cancellation_token):
			return _cancelled_result(explored_states)
		if explored_states >= max_states:
			return {"status": "INCONCLUSIVE", "explored_states": explored_states, "reason": "Достигнут лимит полного перебора достижимых состояний; отсутствие софтлоков не доказано."}
		var state_index: int = queue[queue_head]
		queue_head += 1
		explored_states += 1
		var state: QuestState = states[state_index]
		if _goal_reached(model, state):
			goal_indices.append(state_index)
			continue

		var successors := _get_successors(model, state, cancellation_token)
		if _is_cancelled(cancellation_token):
			return _cancelled_result(explored_states)
		var available_action_ids: Dictionary = {}
		for successor: Dictionary in successors:
			if _is_cancelled(cancellation_token):
				return _cancelled_result(explored_states)
			if str(successor.get("kind", "")) == "action":
				available_action_ids[str(successor.get("action_id", ""))] = true
		max_parallel_actions = maxi(max_parallel_actions, available_action_ids.size())
		for successor: Dictionary in successors:
			if _is_cancelled(cancellation_token):
				return _cancelled_result(explored_states)
			var next_state: QuestState = successor["state"]
			var fingerprint := _state_fingerprint(next_state)
			var next_index: int
			if visited.has(fingerprint):
				next_index = int(visited[fingerprint])
			else:
				next_index = states.size()
				visited[fingerprint] = next_index
				states.append(next_state)
				parents.append(state_index)
				via.append(str(successor.get("label", "переход")))
				edges.append([])
				queue.append(next_index)
			edges[state_index].append({"to": next_index, "action_id": str(successor.get("action_id", "")), "kind": str(successor.get("kind", "")), "label": str(successor.get("label", "переход"))})

	if goal_indices.is_empty():
		return {"status": "UNREACHABLE", "explored_states": states.size(), "reason": "Не найдено допустимое состояние, в котором выполнены все заданные условия цели.", "_states": states, "_edges": edges, "_goal_indices": goal_indices}

	var reverse_edges: Array = []
	for state_init_index in range(states.size()):
		if (state_init_index % 128) == 0 and _is_cancelled(cancellation_token):
			return _cancelled_result(explored_states)
		reverse_edges.append([])
	for from_index in range(edges.size()):
		if _is_cancelled(cancellation_token):
			return _cancelled_result(explored_states)
		for edge: Dictionary in edges[from_index]:
			if _is_cancelled(cancellation_token):
				return _cancelled_result(explored_states)
			reverse_edges[int(edge["to"])].append(from_index)
	var can_reach_goal: Array[bool] = []
	can_reach_goal.resize(states.size())
	can_reach_goal.fill(false)
	var reverse_queue: Array[int] = []
	for goal_index: int in goal_indices:
		can_reach_goal[goal_index] = true
		reverse_queue.append(goal_index)
	var reverse_head := 0
	while reverse_head < reverse_queue.size():
		if _is_cancelled(cancellation_token):
			return _cancelled_result(explored_states)
		var current: int = reverse_queue[reverse_head]
		reverse_head += 1
		for predecessor: int in reverse_edges[current]:
			if _is_cancelled(cancellation_token):
				return _cancelled_result(explored_states)
			if not can_reach_goal[predecessor]:
				can_reach_goal[predecessor] = true
				reverse_queue.append(predecessor)

	var softlocks: Array = []
	for index in range(states.size()):
		if _is_cancelled(cancellation_token):
			return _cancelled_result(explored_states)
		if can_reach_goal[index] or _goal_reached(model, states[index]):
			continue
		var parent_index: int = parents[index]
		if parent_index == -1 or can_reach_goal[parent_index]:
			softlocks.append({"state_index": index, "state": states[index].to_dictionary(), "action_chain": _build_path(index, parents, via, cancellation_token)})
			if _is_cancelled(cancellation_token):
				return _cancelled_result(explored_states)

	var status := "SOFTLOCKS_FOUND" if not softlocks.is_empty() else "REACHABLE"
	var goal_path := _build_path(goal_indices[0], parents, via, cancellation_token)
	if _is_cancelled(cancellation_token):
		return _cancelled_result(explored_states)
	var metrics := _calculate_metrics(states, parents, edges, goal_indices, max_parallel_actions, cancellation_token)
	if _is_cancelled(cancellation_token):
		return _cancelled_result(explored_states)
	return {
		"status": status,
		"explored_states": states.size(),
		"goal_state": states[goal_indices[0]].to_dictionary(),
		"goal_path": goal_path,
		"softlocks": softlocks,
		"metrics": metrics,
		"reason": "Все достижимые состояния сохраняют путь к цели." if softlocks.is_empty() else "Найдены достижимые состояния, из которых цель уже недостижима.",
		"_states": states,
		"_edges": edges,
		"_goal_indices": goal_indices
	}

static func estimate_key_order_probability(model: QuestModel, key_id: String, gate_id: String, seed_value: int, trials: int = 1000, max_states: int = 10000, cancellation_token: Variant = null) -> Dictionary:
	var graph := solve(model, max_states, cancellation_token)
	return estimate_key_order_probability_from_graph(graph, key_id, gate_id, seed_value, trials, cancellation_token)

## Estimates D01 order probability from an already enumerated reachability graph.
## This lets LevelValidator reuse one graph for all probable key/gate pairs.
static func estimate_key_order_probability_from_graph(graph: Dictionary, key_id: String, gate_id: String, seed_value: int, trials: int = 1000, cancellation_token: Variant = null) -> Dictionary:
	if str(graph.get("status", "")) == "CANCELLED" or _is_cancelled(cancellation_token):
		return {"status": "CANCELLED", "probability": 0.0, "samples": 0}
	if str(graph.get("status", "")) == "INCONCLUSIVE" or not graph.has("_states"):
		return {"status": "INCONCLUSIVE", "probability": 0.0, "samples": 0}
	var states: Array = graph["_states"]
	var edges: Array = graph["_edges"]
	var goal_indices: Array = graph["_goal_indices"]
	var goal_lookup: Dictionary = {}
	for goal_index: int in goal_indices:
		goal_lookup[goal_index] = true
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var eligible := 0
	var compliant := 0
	for trial_index in range(maxi(1, trials)):
		if (trial_index % 8) == 0 and _is_cancelled(cancellation_token):
			return {"status": "CANCELLED", "probability": 0.0, "samples": eligible}
		var current := 0
		var seen: Dictionary = {}
		var key_obtained := false
		var reached_goal := false
		var order_ok := true
		for step_index in range(maxi(1, states.size() * 2)):
			if (step_index % 32) == 0 and _is_cancelled(cancellation_token):
				return {"status": "CANCELLED", "probability": 0.0, "samples": eligible}
			var state: QuestState = states[current]
			if state.has_item(key_id):
				if not key_obtained:
					key_obtained = true
					if not state.is_entity_revealed(gate_id):
						order_ok = false
			if goal_lookup.has(current):
				reached_goal = true
				break
			if seen.has(current):
				break
			seen[current] = true
			var outgoing: Array = edges[current]
			if outgoing.is_empty():
				break
			var edge: Dictionary = outgoing[rng.randi_range(0, outgoing.size() - 1)]
			current = int(edge["to"])
		if reached_goal and key_obtained:
			eligible += 1
			if order_ok:
				compliant += 1
	if eligible == 0:
		return {"status": "NO_KEY_PATH_SAMPLED", "probability": 0.0, "samples": 0}
	return {"status": "SAMPLED", "probability": float(compliant) / float(eligible), "samples": eligible, "seed": seed_value}

static func _is_cancelled(cancellation_token: Variant) -> bool:
	if cancellation_token == null:
		return false
	return bool(cancellation_token.call("is_cancelled"))

static func _cancelled_result(explored_states: int) -> Dictionary:
	return {
		"status": "CANCELLED",
		"explored_states": explored_states,
		"reason": "Перебор состояний отменён пользователем."
	}

static func _calculate_metrics(states: Array, parents: Array, edges: Array, goal_indices: Array, max_parallel_actions: int, cancellation_token: Variant = null) -> Dictionary:
	var action_ids: Dictionary = {}
	var max_depth := 0
	for index in range(states.size()):
		if _is_cancelled(cancellation_token):
			return {}
		var depth := 0
		var cursor := index
		while parents[cursor] != -1:
			if (depth % 64) == 0 and _is_cancelled(cancellation_token):
				return {}
			depth += 1
			cursor = parents[cursor]
		max_depth = maxi(max_depth, depth)
		for edge: Dictionary in edges[index]:
			if str(edge.get("action_id", "")) != "":
				action_ids[str(edge["action_id"])] = true
	var mandatory: Array[String] = []
	var optional: Array[String] = []
	for action_id: String in action_ids:
		if _is_cancelled(cancellation_token):
			return {}
		if not _goal_reachable_without_action(edges, goal_indices, action_id, cancellation_token):
			mandatory.append(action_id)
		else:
			optional.append(action_id)
	mandatory.sort()
	optional.sort()
	return {
		"dependency_depth_estimate": max_depth,
		"mandatory_actions": mandatory,
		"optional_actions": optional,
		"parallel_available_actions_peak": max_parallel_actions,
		"reachable_state_count": states.size(),
		"goal_state_count": goal_indices.size()
	}

static func _goal_reachable_without_action(edges: Array, goal_indices: Array, excluded_action_id: String, cancellation_token: Variant = null) -> bool:
	var reached: Dictionary = {0: true}
	var queue: Array[int] = [0]
	var head := 0
	var goals: Dictionary = {}
	for goal_index: int in goal_indices:
		goals[goal_index] = true
	while head < queue.size():
		if _is_cancelled(cancellation_token):
			return false
		var current: int = queue[head]
		head += 1
		if goals.has(current):
			return true
		for edge: Dictionary in edges[current]:
			if str(edge.get("action_id", "")) == excluded_action_id:
				continue
			var target := int(edge["to"])
			if not reached.has(target):
				reached[target] = true
				queue.append(target)
	return false

static func _get_successors(model: QuestModel, state: QuestState, cancellation_token: Variant = null) -> Array:
	var result: Array = []
	for entity: Dictionary in model.entities.values():
		if _is_cancelled(cancellation_token):
			return result
		var entity_id := str(entity.get("id", ""))
		if state.is_entity_revealed(entity_id):
			continue
		var entity_location := str(entity.get("location_id", ""))
		var globally_inspectable := bool(entity.get("globally_inspectable", false))
		if entity_location.is_empty():
			if not globally_inspectable:
				continue
		elif model.is_spatialized() and entity_location != state.current_location:
			continue
		if not bool(entity.get("visible", true)) and not globally_inspectable:
			continue
		var next_state := _copy_state(state)
		next_state.reveal_entity(entity_id)
		for revealed_id: String in entity.get("reveals", []):
			if _is_cancelled(cancellation_token):
				return result
			next_state.reveal_entity(revealed_id)
		next_state.event_log.append({"type": "ENTITY_INSPECTED", "entity_id": entity_id})
		result.append({"state": next_state, "kind": "inspect", "label": "осмотреть %s" % entity_id})

	if model.is_spatialized():
		var location: Dictionary = model.get_location(state.current_location)
		for raw_connection: Variant in location.get("connections", []):
			if _is_cancelled(cancellation_token):
				return result
			var connection: Dictionary = {}
			if typeof(raw_connection) == TYPE_STRING:
				connection = {"to": str(raw_connection)}
			elif typeof(raw_connection) == TYPE_DICTIONARY:
				connection = raw_connection
			else:
				continue
			var target_location := str(connection.get("to", ""))
			if not model.locations.has(target_location):
				continue
			var gate_id := str(connection.get("gate_id", ""))
			if not gate_id.is_empty() and not state.is_gate_open(gate_id):
				continue
			var next_state := _copy_state(state)
			next_state.enter_location(target_location, model)
			result.append({"state": next_state, "kind": "move", "label": "перейти %s" % target_location})

	for action_id: String in model.actions.keys():
		if _is_cancelled(cancellation_token):
			return result
		var action: Dictionary = model.get_action(action_id)
		var options: Array = action.get("allowed_options", [])
		if str(action.get("verb", "")) == "solve" and not options.is_empty():
			for option: Variant in options:
				if _is_cancelled(cancellation_token):
					return result
				var option_state := _copy_state(state)
				var option_result := ActionExecutor.execute(action_id, model, option_state, {"option": str(option)})
				if bool(option_result.get("ok", false)):
					result.append({"state": option_state, "kind": "action", "action_id": action_id, "label": "действие %s (%s)" % [action_id, option]})
		else:
			var next_state := _copy_state(state)
			var action_result := ActionExecutor.execute(action_id, model, next_state)
			if bool(action_result.get("ok", false)):
				result.append({"state": next_state, "kind": "action", "action_id": action_id, "label": "действие %s" % action_id})
	return result

static func _goal_reached(model: QuestModel, state: QuestState) -> bool:
	var completed_count := 0
	for goal_id: String in model.goal_entity_ids:
		if bool(state.completed_tasks.get(goal_id, false)):
			completed_count += 1
	if model.goal_mode == "ANY":
		return completed_count > 0
	return completed_count == model.goal_entity_ids.size()

static func _copy_state(source: QuestState) -> QuestState:
	var copy := QuestState.new()
	copy.restore(source.to_dictionary())
	return copy

static func _build_path(index: int, parents: Array, via: Array, cancellation_token: Variant = null) -> Array[String]:
	var path: Array[String] = []
	var cursor := index
	while parents[cursor] != -1:
		if _is_cancelled(cancellation_token):
			return []
		path.push_front(str(via[cursor]))
		cursor = parents[cursor]
	return path

static func _state_fingerprint(state: QuestState) -> String:
	var parts: Array[String] = [state.current_location]
	for dictionary: Dictionary in [state.visited_locations, state.known_entities, state.inventory, state.resources, state.flags, state.completed_tasks, state.completed_actions, state.opened_gates, state.choices, state.entity_states, state.triggered_events]:
		parts.append(_dictionary_fingerprint(dictionary))
	return "|".join(PackedStringArray(parts))

static func _dictionary_fingerprint(values: Dictionary) -> String:
	var keys: Array = values.keys()
	keys.sort()
	var parts: Array[String] = []
	for key: Variant in keys:
		parts.append("%s=%s" % [str(key), str(values[key])])
	return ";".join(PackedStringArray(parts))
