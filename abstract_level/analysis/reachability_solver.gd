extends RefCounted
class_name ReachabilitySolver

static func solve(model: LevelModel, max_states: int = 10000) -> Dictionary:
	if model.goal_entity_ids.is_empty():
		return {"status": "NO_GOAL", "explored_states": 0, "reason": "Не заданы цели в goal_entity_ids."}

	var queue: Array = [WorldState.create_for_level(model)]
	var visited: Dictionary = {}
	var explored_states := 0

	while not queue.is_empty():
		if explored_states >= max_states:
			return {"status": "INCONCLUSIVE", "explored_states": explored_states, "reason": "Достигнут лимит перебора состояний."}

		var state: WorldState = queue.pop_front()
		var fingerprint := _state_fingerprint(state)
		if visited.has(fingerprint):
			continue
		visited[fingerprint] = true
		explored_states += 1

		if _goal_reached(model, state):
			return {"status": "REACHABLE", "explored_states": explored_states, "goal_state": state.to_dictionary(), "reason": "Все заданные условия достижения цели выполнены."}

		_add_inspection_successors(model, state, queue)
		_add_movement_successors(model, state, queue)
		_add_action_successors(model, state, queue)

	return {"status": "UNREACHABLE", "explored_states": explored_states, "reason": "Не найдено допустимое состояние, в котором цель достигнута."}

static func _goal_reached(model: LevelModel, state: WorldState) -> bool:
	var completed_count := 0
	for goal_id: String in model.goal_entity_ids:
		if bool(state.completed_tasks.get(goal_id, false)):
			completed_count += 1
	if model.goal_mode == "ANY":
		return completed_count > 0
	return completed_count == model.goal_entity_ids.size()

static func _add_inspection_successors(model: LevelModel, state: WorldState, queue: Array) -> void:
	for entity: Dictionary in model.entities.values():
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
			next_state.reveal_entity(revealed_id)
		next_state.event_log.append({"type": "ENTITY_INSPECTED", "entity_id": entity_id})
		queue.append(next_state)

static func _add_movement_successors(model: LevelModel, state: WorldState, queue: Array) -> void:
	if not model.is_spatialized():
		return
	var location: Dictionary = model.get_location(state.current_location)
	for raw_connection: Variant in location.get("connections", []):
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
		queue.append(next_state)

static func _add_action_successors(model: LevelModel, state: WorldState, queue: Array) -> void:
	for action_id: String in model.actions.keys():
		var action: Dictionary = model.get_action(action_id)
		var options: Array = action.get("allowed_options", [])
		if str(action.get("verb", "")) == "solve" and not options.is_empty():
			for option: Variant in options:
				var option_state := _copy_state(state)
				var option_result := ActionExecutor.execute(action_id, model, option_state, {"option": str(option)})
				if bool(option_result.get("ok", false)):
					queue.append(option_state)
		else:
				var next_state := _copy_state(state)
				var result := ActionExecutor.execute(action_id, model, next_state)
				if bool(result.get("ok", false)):
					queue.append(next_state)

static func _copy_state(source: WorldState) -> WorldState:
	var copy := WorldState.new()
	copy.restore(source.to_dictionary())
	return copy

static func _state_fingerprint(state: WorldState) -> String:
	var parts: Array[String] = [state.current_location]
	for dictionary: Dictionary in [state.visited_locations, state.known_entities, state.inventory, state.resources, state.flags, state.completed_tasks, state.completed_actions, state.opened_gates, state.resolved_threats, state.choices, state.entity_states, state.triggered_events]:
		parts.append(_dictionary_fingerprint(dictionary))
	return "|".join(PackedStringArray(parts))

static func _dictionary_fingerprint(values: Dictionary) -> String:
	var keys: Array = values.keys()
	keys.sort()
	var parts: Array[String] = []
	for key: Variant in keys:
		parts.append("%s=%s" % [str(key), str(values[key])])
	return ";".join(PackedStringArray(parts))
