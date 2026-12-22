extends RefCounted
class_name LevelMetricsAnalyzer

## Описательная аналитика структуры уровня. Не является оценкой качества дизайна.
## Топология считается по неориентированной проекции connections; направленность
## переходов и наличие gate фиксируются отдельно.

static func analyze(model: QuestModel, reachability: Dictionary = {}) -> Dictionary:
	var topology := _analyze_topology(model)
	var progression := _analyze_progression(model, reachability)
	var rhythm := _analyze_rhythm(model)
	return {
		"topology": topology,
		"progression": progression,
		"rhythm": rhythm
	}

static func _analyze_topology(model: QuestModel) -> Dictionary:
	var ids: Array[String] = []
	var adjacency: Dictionary = {}
	var directed: Dictionary = {}
	var gated_pairs: Dictionary = {}
	var direct_action_locations: Dictionary = {}
	for location_id_value: Variant in model.locations.keys():
		var location_id := str(location_id_value)
		ids.append(location_id)
		adjacency[location_id] = {}
		directed[location_id] = {}
	for action_value: Variant in model.actions.values():
		if typeof(action_value) == TYPE_DICTIONARY:
			var action: Dictionary = action_value
			var action_location := str(action.get("location_id", ""))
			if not action_location.is_empty():
				direct_action_locations[action_location] = true

	var directed_count := 0
	for from_id in ids:
		var location: Dictionary = model.get_location(from_id)
		var connections: Variant = location.get("connections", [])
		if typeof(connections) != TYPE_ARRAY:
			continue
		for raw_connection: Variant in connections:
			var connection: Dictionary = {}
			if typeof(raw_connection) == TYPE_STRING:
				connection = {"to": str(raw_connection)}
			elif typeof(raw_connection) == TYPE_DICTIONARY:
				connection = raw_connection
			else:
				continue
			var to_id := str(connection.get("to", ""))
			if to_id.is_empty() or not adjacency.has(to_id):
				continue
			directed[from_id][to_id] = true
			adjacency[from_id][to_id] = true
			adjacency[to_id][from_id] = true
			directed_count += 1
			if not str(connection.get("gate_id", "")).is_empty():
				var pair := _pair_key(from_id, to_id)
				gated_pairs[pair] = true

	var edge_pairs: Dictionary = {}
	var one_way_count := 0
	for from_id in ids:
		for to_id_value: Variant in directed[from_id].keys():
			var neighbor_id := str(to_id_value)
			edge_pairs[_pair_key(from_id, neighbor_id)] = true
			if not directed.has(neighbor_id) or not directed[neighbor_id].has(from_id):
				one_way_count += 1
	var edge_count := edge_pairs.size()
	var component_count := 0
	var visited: Dictionary = {}
	for start_id in ids:
		if visited.has(start_id):
			continue
		component_count += 1
		var component_queue: Array[String] = [start_id]
		visited[start_id] = true
		var component_head := 0
		while component_head < component_queue.size():
			var component_current := component_queue[component_head]
			component_head += 1
			for neighbor_value: Variant in adjacency[component_current].keys():
				var neighbor := str(neighbor_value)
				if not visited.has(neighbor):
					visited[neighbor] = true
					component_queue.append(neighbor)

	var reachable: Dictionary = {}
	var distances: Dictionary = {}
	var start := model.start_location_id
	if adjacency.has(start):
		var start_queue: Array[String] = [start]
		reachable[start] = true
		distances[start] = 0
		var start_head := 0
		while start_head < start_queue.size():
			var start_current := start_queue[start_head]
			start_head += 1
			for neighbor_value: Variant in adjacency[start_current].keys():
				var start_neighbor := str(neighbor_value)
				if not reachable.has(start_neighbor):
					reachable[start_neighbor] = true
					distances[start_neighbor] = int(distances[start_current]) + 1
					start_queue.append(start_neighbor)

	var dead_ends: Array[String] = []
	var branch_points: Array[String] = []
	var without_actions: Array[String] = []
	var max_distance := 0
	var distance_sum := 0
	for location_id in ids:
		var degree: int = adjacency[location_id].size()
		if degree <= 1:
			dead_ends.append(location_id)
		if degree >= 3:
			branch_points.append(location_id)
		if not direct_action_locations.has(location_id):
			without_actions.append(location_id)
		if distances.has(location_id):
			var distance := int(distances[location_id])
			max_distance = maxi(max_distance, distance)
			distance_sum += distance

	var goal_distances: Dictionary = {}
	for goal_id_value: Variant in model.goal_entity_ids:
		var goal_id := str(goal_id_value)
		var entity := model.get_entity(goal_id)
		var location_id := str(entity.get("location_id", ""))
		if not location_id.is_empty():
			goal_distances[goal_id] = distances.get(location_id, -1)

	var density := 0.0
	if ids.size() > 1:
		density = (2.0 * float(edge_count)) / float(ids.size() * (ids.size() - 1))
	var average_distance := 0.0
	if reachable.size() > 0:
		average_distance = float(distance_sum) / float(reachable.size())
	return {
		"location_count": ids.size(),
		"reachable_location_count": reachable.size(),
		"unreachable_location_ids": _difference(ids, reachable),
		"directed_connection_count": directed_count,
		"undirected_edge_count": edge_count,
		"one_way_connection_count": one_way_count,
		"gated_edge_count": gated_pairs.size(),
		"connected_components": component_count,
		"cycle_rank": edge_count - ids.size() + component_count,
		"density": density,
		"dead_end_ids": dead_ends,
		"branch_point_ids": branch_points,
		"locations_without_direct_actions": without_actions,
		"average_distance_from_start": average_distance,
		"max_distance_from_start": max_distance,
		"goal_location_distances": goal_distances
	}

static func _analyze_progression(model: QuestModel, reachability: Dictionary) -> Dictionary:
	var referenced_actions: Dictionary = {}
	var segment_counts: Dictionary = {}
	for action_id_value: Variant in model.actions.keys():
		var action_id := str(action_id_value)
		var action: Dictionary = model.get_action(action_id)
		var segment_id := str(action.get("segment_id", ""))
		if not segment_id.is_empty():
			segment_counts[segment_id] = int(segment_counts.get(segment_id, 0)) + 1
	var states: Array = reachability.get("_states", [])
	var edges: Array = reachability.get("_edges", [])
	var goal_indices: Array = reachability.get("_goal_indices", [])
	var reachable_action_ids: Dictionary = {}
	var branch_state_count := 0
	var action_choice_state_count := 0
	var total_action_choices := 0
	var max_action_choices := 0
	var shortest_goal_steps := -1
	var distances: Array[int] = []
	distances.resize(states.size())
	distances.fill(-1)
	if not states.is_empty():
		distances[0] = 0
	for index in range(edges.size()):
		var outgoing: Variant = edges[index]
		if typeof(outgoing) != TYPE_ARRAY:
			continue
		var distinct_actions: Dictionary = {}
		var outgoing_count := 0
		for edge_value: Variant in outgoing:
			if typeof(edge_value) != TYPE_DICTIONARY:
				continue
			var edge: Dictionary = edge_value
			outgoing_count += 1
			var target_index := int(edge.get("to", -1))
			if target_index >= 0 and target_index < distances.size() and distances[index] >= 0:
				if distances[target_index] < 0 or distances[target_index] > distances[index] + 1:
					distances[target_index] = distances[index] + 1
			if str(edge.get("kind", "")) == "action":
				var action_id := str(edge.get("action_id", ""))
				if not action_id.is_empty():
					distinct_actions[action_id] = true
					reachable_action_ids[action_id] = true
		if outgoing_count > 1:
			branch_state_count += 1
		if distinct_actions.size() > 1:
			action_choice_state_count += 1
		total_action_choices += distinct_actions.size()
		max_action_choices = maxi(max_action_choices, distinct_actions.size())
	for goal_index_value: Variant in goal_indices:
		var goal_index := int(goal_index_value)
		if goal_index >= 0 and goal_index < distances.size() and distances[goal_index] >= 0:
			if shortest_goal_steps < 0 or distances[goal_index] < shortest_goal_steps:
				shortest_goal_steps = distances[goal_index]
	var unreferenced: Array[String] = []
	var no_segment: Array[String] = []
	for action_id_value: Variant in model.actions.keys():
		var action_id := str(action_id_value)
		if not reachable_action_ids.has(action_id):
			unreferenced.append(action_id)
		if str(model.get_action(action_id).get("segment_id", "")).is_empty():
			no_segment.append(action_id)
	var mean_choices := 0.0
	if edges.size() > 0:
		mean_choices = float(total_action_choices) / float(edges.size())
	var beat_type_counts: Dictionary = {}
	for beat_value: Variant in model.beats:
		if typeof(beat_value) == TYPE_DICTIONARY:
			var beat: Dictionary = beat_value
			var beat_type := str(beat.get("type", "unspecified"))
			beat_type_counts[beat_type] = int(beat_type_counts.get(beat_type, 0)) + 1
	return {
		"action_count": model.actions.size(),
		"beat_count": model.beats.size(),
		"beat_type_counts": beat_type_counts,
		"reachable_state_count": states.size(),
		"goal_state_count": goal_indices.size(),
		"shortest_goal_steps": shortest_goal_steps,
		"branching_state_count": branch_state_count,
		"action_choice_state_count": action_choice_state_count,
		"mean_action_choices_at_state": mean_choices,
		"max_action_choices": max_action_choices,
		"reachable_action_ids": reachable_action_ids.keys(),
		"reachable_action_count": reachable_action_ids.size(),
		"unreferenced_action_ids": unreferenced,
		"actions_without_segment_ids": no_segment,
		"segment_action_counts": segment_counts,
		"reachability_status": str(reachability.get("status", "NOT_RUN")),
		"solver_metrics": reachability.get("metrics", {})
	}

static func _analyze_rhythm(model: QuestModel) -> Dictionary:
	var channels_value: Variant = model.tension_budget.get("channels", [])
	var channels: Array = channels_value if typeof(channels_value) == TYPE_ARRAY else []
	var totals: Dictionary = {}
	for channel_value: Variant in channels:
		totals[str(channel_value)] = 0.0
	var profile: Array[Dictionary] = []
	var zero_intensity: Array[String] = []
	for index in range(model.beats.size()):
		var raw_beat: Variant = model.beats[index]
		if typeof(raw_beat) != TYPE_DICTIONARY:
			continue
		var beat: Dictionary = raw_beat
		var intensity_value: Variant = beat.get("intensity", {})
		var intensity: Dictionary = intensity_value if typeof(intensity_value) == TYPE_DICTIONARY else {}
		var peak := 0.0
		var total := 0.0
		for channel_value: Variant in channels:
			var channel := str(channel_value)
			var amount := float(intensity.get(channel, 0.0))
			totals[channel] = float(totals.get(channel, 0.0)) + amount
			total += amount
			peak = maxf(peak, amount)
		var beat_id := str(beat.get("id", "beat_%d" % index))
		if total <= 0.0:
			zero_intensity.append(beat_id)
		profile.append({
			"id": beat_id,
			"type": str(beat.get("type", "")),
			"purpose": str(beat.get("purpose", "")),
			"intensity": intensity.duplicate(true),
			"total_intensity": total,
			"peak_channel_intensity": peak
		})
	var declared_weight := 0.0
	for action_value: Variant in model.actions.values():
		if typeof(action_value) != TYPE_DICTIONARY:
			continue
		var action: Dictionary = action_value
		var metrics_value: Variant = action.get("metrics", {})
		if typeof(metrics_value) == TYPE_DICTIONARY:
			declared_weight += float(metrics_value.get("expected_actions", 0.0))
	return {
		"channels": channels,
		"total_intensity_by_channel": totals,
		"beat_profile": profile,
		"zero_intensity_beat_ids": zero_intensity,
		"expected_length_actions": model.expected_length_actions,
		"declared_action_weight_total": declared_weight,
		"action_weight_delta": declared_weight - float(model.expected_length_actions),
		"beat_order_note": "Порядок профиля повторяет порядок beats в JSON; это не восстановленный маршрут прохождения."
	}

static func _difference(values: Array, included: Dictionary) -> Array[String]:
	var result: Array[String] = []
	for value: Variant in values:
		var key := str(value)
		if not included.has(key):
			result.append(key)
	return result

static func _pair_key(a: String, b: String) -> String:
	return a + "|" + b if a < b else b + "|" + a
