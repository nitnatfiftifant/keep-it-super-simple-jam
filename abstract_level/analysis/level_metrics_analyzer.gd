extends RefCounted
class_name LevelMetricsAnalyzer

## Описательная аналитика структуры уровня.
## Не оценивает качество дизайна и не заменяет проверку достижимости.

static func analyze(model: LevelModel, reachability: Dictionary) -> Dictionary:
	var topology := _analyze_topology(model)
	var progression := _analyze_progression(model, reachability)
	var rhythm := _analyze_rhythm(model)
	var route_mapping := _map_beats_to_route(rhythm, progression)
	rhythm["route_mapping"] = route_mapping
	rhythm["interpretation_note"] = "Порядок beats сопоставлен с одним из кратчайших маршрутов в графе состояний. При нескольких равных маршрутах выбран первый найденный BFS; это не единственный возможный порядок прохождения."
	return {
		"status": "ANALYZED",
		"topology": topology,
		"progression": progression,
		"rhythm": rhythm
	}

static func _analyze_topology(model: LevelModel) -> Dictionary:
	var adjacency: Dictionary = {}
	var directed_pairs: Dictionary = {}
	var undirected_pairs: Dictionary = {}
	var gate_transitions: Array = []
	var self_loops: Array = []
	var directed_transition_count := 0

	for location_id: String in model.locations:
		adjacency[location_id] = {}

	for location_id: String in model.locations:
		var location_value: Variant = model.locations[location_id]
		if typeof(location_value) != TYPE_DICTIONARY:
			continue
		var location: Dictionary = location_value
		var raw_connections: Variant = location.get("connections", [])
		if typeof(raw_connections) != TYPE_ARRAY:
			continue
		for raw_connection: Variant in raw_connections:
			var connection: Dictionary = {}
			if typeof(raw_connection) == TYPE_STRING:
				connection = {"to": str(raw_connection)}
			elif typeof(raw_connection) == TYPE_DICTIONARY:
				connection = raw_connection
			else:
				continue
			var target_id := str(connection.get("to", ""))
			if target_id.is_empty() or not model.locations.has(target_id):
				continue
			directed_transition_count += 1
			var directed_key := "%s\u001f%s" % [location_id, target_id]
			directed_pairs[directed_key] = true
			if location_id == target_id:
				self_loops.append(location_id)
			else:
				adjacency[location_id][target_id] = true
				adjacency[target_id][location_id] = true
				var a := location_id if location_id < target_id else target_id
				var b := target_id if location_id < target_id else location_id
				undirected_pairs["%s\u001f%s" % [a, b]] = {"from": a, "to": b}
			var gate_id := str(connection.get("gate_id", ""))
			if not gate_id.is_empty():
				gate_transitions.append({"from": location_id, "to": target_id, "gate_id": gate_id})

	var start_id := model.start_location_id
	var distances := _bfs_location_distances(adjacency, start_id)
	var unreachable: Array[String] = []
	var dead_ends: Array[String] = []
	var branch_nodes: Array[String] = []
	var degree_distribution: Dictionary = {}
	for location_id: String in model.locations:
		var neighbors_value: Variant = adjacency.get(location_id, {})
		var neighbors: Dictionary = neighbors_value if typeof(neighbors_value) == TYPE_DICTIONARY else {}
		var degree := neighbors.size()
		degree_distribution[str(degree)] = int(degree_distribution.get(str(degree), 0)) + 1
		if not distances.has(location_id):
			unreachable.append(location_id)
		if degree <= 1:
			dead_ends.append(location_id)
		if degree >= 3:
			branch_nodes.append(location_id)

	var one_way_pairs: Array = []
	for pair_key: String in undirected_pairs:
		var pair: Dictionary = undirected_pairs[pair_key]
		var pair_from := str(pair["from"])
		var pair_to := str(pair["to"])
		var forward := "%s\u001f%s" % [pair_from, pair_to]
		var reverse := "%s\u001f%s" % [pair_to, pair_from]
		if not directed_pairs.has(forward) or not directed_pairs.has(reverse):
			one_way_pairs.append({
				"from": pair_from,
				"to": pair_to,
				"has_forward": directed_pairs.has(forward),
				"has_reverse": directed_pairs.has(reverse)
			})

	var component_count := _count_components(adjacency)
	var edge_count := undirected_pairs.size()
	var vertex_count := model.locations.size()
	var cycle_rank := maxi(0, edge_count - vertex_count + component_count)
	var max_distance := 0
	for distance_value: Variant in distances.values():
		max_distance = maxi(max_distance, int(distance_value))

	return {
		"location_count": vertex_count,
		"directed_transition_count": directed_transition_count,
		"undirected_edge_count": edge_count,
		"connected_component_count": component_count,
		"cycle_rank": cycle_rank,
		"start_location_id": start_id,
		"start_reachable_location_count": distances.size(),
		"unreachable_location_ids": unreachable,
		"dead_end_location_ids": dead_ends,
		"branch_location_ids": branch_nodes,
		"degree_distribution": degree_distribution,
		"one_way_transitions": one_way_pairs,
		"gate_transitions": gate_transitions,
		"self_loop_location_ids": self_loops,
		"distance_from_start": distances,
		"maximum_distance_from_start": max_distance
	}

static func _bfs_location_distances(adjacency: Dictionary, start_id: String) -> Dictionary:
	var distances: Dictionary = {}
	if start_id.is_empty() or not adjacency.has(start_id):
		return distances
	var queue: Array[String] = [start_id]
	distances[start_id] = 0
	var head := 0
	while head < queue.size():
		var current := queue[head]
		head += 1
		var neighbors: Dictionary = adjacency.get(current, {})
		for neighbor: String in neighbors:
			if distances.has(neighbor):
				continue
			distances[neighbor] = int(distances[current]) + 1
			queue.append(neighbor)
	return distances

static func _count_components(adjacency: Dictionary) -> int:
	var visited: Dictionary = {}
	var count := 0
	for start_id: String in adjacency:
		if visited.has(start_id):
			continue
		count += 1
		var queue: Array[String] = [start_id]
		visited[start_id] = true
		var head := 0
		while head < queue.size():
			var current := queue[head]
			head += 1
			var neighbors: Dictionary = adjacency.get(current, {})
			for neighbor: String in neighbors:
				if visited.has(neighbor):
					continue
				visited[neighbor] = true
				queue.append(neighbor)
	return count

static func _analyze_progression(model: LevelModel, reachability: Dictionary) -> Dictionary:
	var states: Array = reachability.get("_states", [])
	var edges: Array = reachability.get("_edges", [])
	var goal_indices: Array = reachability.get("_goal_indices", [])
	var reachable_action_ids: Dictionary = {}
	var action_edge_count := 0
	var move_edge_count := 0
	var inspect_edge_count := 0
	var available_action_peak := 0
	var available_action_total := 0
	var states_with_actions := 0
	var outgoing_edge_total := 0

	for state_index in range(edges.size()):
		var outgoing: Array = edges[state_index]
		var local_actions: Dictionary = {}
		outgoing_edge_total += outgoing.size()
		for edge: Dictionary in outgoing:
			match str(edge.get("kind", "")):
				"action":
					action_edge_count += 1
					var action_id := str(edge.get("action_id", ""))
					if not action_id.is_empty():
						reachable_action_ids[action_id] = true
						local_actions[action_id] = true
				"move": move_edge_count += 1
				"inspect": inspect_edge_count += 1
		available_action_peak = maxi(available_action_peak, local_actions.size())
		if not local_actions.is_empty():
			states_with_actions += 1
			available_action_total += local_actions.size()

	var action_ids_by_segment: Dictionary = {}
	var reachable_action_ids_by_segment: Dictionary = {}
	for action_id: String in model.actions:
		var action: Dictionary = model.get_action(action_id)
		var segment_id := str(action.get("segment_id", "(без отрезка)"))
		if not action_ids_by_segment.has(segment_id):
			action_ids_by_segment[segment_id] = []
			reachable_action_ids_by_segment[segment_id] = []
		action_ids_by_segment[segment_id].append(action_id)
		if reachable_action_ids.has(action_id):
			reachable_action_ids_by_segment[segment_id].append(action_id)

	var segment_distribution: Array = []
	for segment_id: String in action_ids_by_segment:
		var all_ids: Array = action_ids_by_segment[segment_id]
		var reachable_ids: Array = reachable_action_ids_by_segment[segment_id]
		segment_distribution.append({
			"segment_id": segment_id,
			"declared_action_count": all_ids.size(),
			"reachable_action_count": reachable_ids.size(),
			"unreachable_action_count": all_ids.size() - reachable_ids.size(),
			"reachable_action_ids": reachable_ids.duplicate()
		})
	segment_distribution.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return str(a["segment_id"]) < str(b["segment_id"])
	)

	var route := _build_shortest_goal_route(edges, goal_indices)
	var shortest_goal_steps := int(route.get("step_count", -1))
	var unreachable_actions: Array[String] = []
	for action_id: String in model.actions:
		if not reachable_action_ids.has(action_id):
			unreachable_actions.append(action_id)
	unreachable_actions.sort()

	var reachability_metrics_value: Variant = reachability.get("metrics", {})
	var reachability_metrics: Dictionary = reachability_metrics_value if typeof(reachability_metrics_value) == TYPE_DICTIONARY else {}
	var mandatory_value: Variant = reachability_metrics.get("mandatory_actions", [])
	var optional_value: Variant = reachability_metrics.get("optional_actions", [])
	var mandatory_action_ids: Array = mandatory_value if typeof(mandatory_value) == TYPE_ARRAY else []
	var optional_action_ids: Array = optional_value if typeof(optional_value) == TYPE_ARRAY else []

	return {
		"reachability_status": str(reachability.get("status", "UNKNOWN")),
		"reachable_state_count": states.size(),
		"goal_state_count": goal_indices.size(),
		"shortest_goal_steps": shortest_goal_steps,
		"shortest_goal_route": route.get("edges", []),
		"shortest_goal_state_index": route.get("goal_state_index", -1),
		"shortest_goal_route_status": str(route.get("status", "NO_GOAL")),
		"route_action_ids": route.get("action_ids", []),
		"route_action_positions": route.get("action_positions", {}),
		"mandatory_action_ids": mandatory_action_ids.duplicate(),
		"optional_action_ids": optional_action_ids.duplicate(),
		"mandatory_actions_available": reachability_metrics.has("mandatory_actions"),
		"state_graph_edge_count": outgoing_edge_total,
		"action_transition_count": action_edge_count,
		"move_transition_count": move_edge_count,
		"inspect_transition_count": inspect_edge_count,
		"reachable_action_count": reachable_action_ids.size(),
		"reachable_action_ids": reachable_action_ids.keys(),
		"unreachable_action_ids": unreachable_actions,
		"available_actions_peak_per_state": available_action_peak,
		"average_available_actions_per_nonempty_state": float(available_action_total) / float(states_with_actions) if states_with_actions > 0 else 0.0,
		"states_with_available_actions": states_with_actions,
		"action_distribution_by_segment": segment_distribution
	}

static func _build_shortest_goal_route(edges: Array, goal_indices: Array) -> Dictionary:
	if goal_indices.is_empty():
		return {"status": "NO_GOAL", "step_count": -1, "goal_state_index": -1, "edges": [], "action_ids": [], "action_positions": {}}

	var parents: Dictionary = {}
	var via_edges: Dictionary = {}
	var distances: Dictionary = {0: 0}
	var queue: Array[int] = [0]
	var head := 0
	while head < queue.size():
		var current := queue[head]
		head += 1
		if current < 0 or current >= edges.size():
			continue
		for edge_value: Variant in edges[current]:
			if typeof(edge_value) != TYPE_DICTIONARY:
				continue
			var edge: Dictionary = edge_value
			var next_index := int(edge.get("to", -1))
			if next_index < 0 or next_index >= edges.size() or distances.has(next_index):
				continue
			distances[next_index] = int(distances[current]) + 1
			parents[next_index] = current
			via_edges[next_index] = edge.duplicate(true)
			queue.append(next_index)

	var selected_goal := -1
	var selected_distance := -1
	for goal_value: Variant in goal_indices:
		var goal_index := int(goal_value)
		if not distances.has(goal_index):
			continue
		var candidate_distance := int(distances[goal_index])
		if selected_goal < 0 or candidate_distance < selected_distance:
			selected_goal = goal_index
			selected_distance = candidate_distance
	if selected_goal < 0:
		return {"status": "GOAL_UNREACHABLE", "step_count": -1, "goal_state_index": -1, "edges": [], "action_ids": [], "action_positions": {}}

	var reversed_route: Array[Dictionary] = []
	var cursor := selected_goal
	while cursor != 0 and parents.has(cursor):
		var edge: Dictionary = via_edges[cursor]
		var parent_index := int(parents[cursor])
		reversed_route.append({
			"from_state": parent_index,
			"to_state": cursor,
			"kind": str(edge.get("kind", "")),
			"action_id": str(edge.get("action_id", "")),
			"label": str(edge.get("label", ""))
		})
		cursor = parent_index
	reversed_route.reverse()

	var route_action_ids: Array[String] = []
	var action_positions: Dictionary = {}
	for route_index in range(reversed_route.size()):
		var route_edge: Dictionary = reversed_route[route_index]
		var action_id := str(route_edge.get("action_id", ""))
		if str(route_edge.get("kind", "")) != "action" or action_id.is_empty():
			continue
		if not route_action_ids.has(action_id):
			route_action_ids.append(action_id)
		if not action_positions.has(action_id):
			action_positions[action_id] = []
		var positions: Array = action_positions[action_id]
		positions.append(route_index + 1)

	return {
		"status": "FOUND",
		"step_count": reversed_route.size(),
		"goal_state_index": selected_goal,
		"edges": reversed_route,
		"action_ids": route_action_ids,
		"action_positions": action_positions
	}

static func _map_beats_to_route(rhythm: Dictionary, progression: Dictionary) -> Dictionary:
	var beats: Array = rhythm.get("beat_profile", [])
	var reachable_ids: Dictionary = {}
	for action_id_value: Variant in progression.get("reachable_action_ids", []):
		reachable_ids[str(action_id_value)] = true
	var route_positions_value: Variant = progression.get("route_action_positions", {})
	var route_positions: Dictionary = route_positions_value if typeof(route_positions_value) == TYPE_DICTIONARY else {}
	var route_available := str(progression.get("shortest_goal_route_status", "")) == "FOUND"

	# Для определения неоднозначности используем индекс объявления, а не только beat_id.
	var action_beat_owners: Dictionary = {}
	for beat_value: Variant in beats:
		if typeof(beat_value) != TYPE_DICTIONARY:
			continue
		var beat: Dictionary = beat_value
		var beat_index := int(beat.get("index", 0))
		var seen_in_beat: Dictionary = {}
		for action_value: Variant in beat.get("action_ids", []):
			var action_id := str(action_value)
			if action_id.is_empty() or seen_in_beat.has(action_id):
				continue
			seen_in_beat[action_id] = true
			if not action_beat_owners.has(action_id):
				action_beat_owners[action_id] = []
			var owners: Array = action_beat_owners[action_id]
			if not owners.has(beat_index):
				owners.append(beat_index)

	var duplicate_actions: Array = []
	var ambiguous_action_ids: Dictionary = {}
	for action_id: String in action_beat_owners:
		var owners: Array = action_beat_owners[action_id]
		if owners.size() > 1:
			ambiguous_action_ids[action_id] = true
			duplicate_actions.append({
				"action_id": action_id,
				"beat_indices": owners.duplicate()
			})
	duplicate_actions.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return str(a["action_id"]) < str(b["action_id"])
	)

	var beat_results: Array = []
	var beat_route_order: Array = []
	var unreachable_action_ids: Dictionary = {}
	var not_on_route_action_ids: Dictionary = {}
	for beat_value: Variant in beats:
		if typeof(beat_value) != TYPE_DICTIONARY:
			continue
		var beat: Dictionary = beat_value
		var beat_id := str(beat.get("id", ""))
		var beat_index := int(beat.get("index", 0))
		var matched_ids: Array[String] = []
		var beat_not_on_route: Array[String] = []
		var beat_unreachable: Array[String] = []
		var ambiguous_ids: Array[String] = []
		var first_route_position := -1
		var seen_ids: Dictionary = {}
		for action_value: Variant in beat.get("action_ids", []):
			var action_id := str(action_value)
			if action_id.is_empty() or seen_ids.has(action_id):
				continue
			seen_ids[action_id] = true
			var is_ambiguous := ambiguous_action_ids.has(action_id)
			if is_ambiguous:
				ambiguous_ids.append(action_id)
			if not reachable_ids.has(action_id):
				beat_unreachable.append(action_id)
				unreachable_action_ids[action_id] = true
				continue
			if not route_available:
				continue
			if not route_positions.has(action_id):
				beat_not_on_route.append(action_id)
				not_on_route_action_ids[action_id] = true
				continue
			if is_ambiguous:
				continue
			matched_ids.append(action_id)
			var positions_value: Variant = route_positions[action_id]
			if typeof(positions_value) == TYPE_ARRAY and not positions_value.is_empty():
				var action_position := int(positions_value[0])
				if first_route_position < 0 or action_position < first_route_position:
					first_route_position = action_position

		var beat_status := "MATCHED"
		if not beat_unreachable.is_empty():
			beat_status = "UNREACHABLE"
		elif not beat_not_on_route.is_empty():
			beat_status = "NOT_ON_SELECTED_ROUTE"
		elif not ambiguous_ids.is_empty():
			beat_status = "AMBIGUOUS"
		elif matched_ids.is_empty() and not route_available and not seen_ids.is_empty():
			beat_status = "NO_ROUTE"
		elif matched_ids.is_empty():
			beat_status = "NO_ACTIONS"
		beat_results.append({
			"index": beat_index,
			"beat_id": beat_id,
			"matched_action_ids": matched_ids,
			"unreachable_action_ids": beat_unreachable,
			"not_on_selected_route_action_ids": beat_not_on_route,
			"ambiguous_action_ids": ambiguous_ids,
			"first_route_position": first_route_position,
			"status": beat_status
		})
		# Не используем неоднозначные ссылки при восстановлении порядка beats.
		if first_route_position >= 0:
			beat_route_order.append({"index": beat_index, "beat_id": beat_id, "position": first_route_position})

	var order_conflicts: Array = []
	for i in range(beat_route_order.size()):
		var earlier: Dictionary = beat_route_order[i]
		for j in range(i + 1, beat_route_order.size()):
			var later: Dictionary = beat_route_order[j]
			if int(earlier["position"]) > int(later["position"]):
				order_conflicts.append({
					"earlier_declared_beat": str(earlier["beat_id"]),
					"later_declared_beat": str(later["beat_id"]),
					"earlier_route_position": int(earlier["position"]),
					"later_route_position": int(later["position"])
				})

	var unreachable_list: Array = unreachable_action_ids.keys()
	var not_on_route_list: Array = not_on_route_action_ids.keys()
	unreachable_list.sort()
	not_on_route_list.sort()
	return {
		"status": "ANALYZED",
		"route_available": route_available,
		"selected_route_step_count": int(progression.get("shortest_goal_steps", -1)),
		"beat_results": beat_results,
		"duplicate_action_references": duplicate_actions,
		"order_conflicts": order_conflicts,
		"unreachable_action_ids": unreachable_list,
		"not_on_selected_route_action_ids": not_on_route_list,
		"note": "Статусы показывают соответствие деклараций beats одному из кратчайших маршрутов, а не всем возможным прохождениям. Повторное использование одного action_id в нескольких beats отмечается как неоднозначность и не используется для проверки порядка."
	}

static func _bfs_state_distances(edges: Array) -> Dictionary:
	var distances: Dictionary = {}
	if edges.is_empty():
		return distances
	var queue: Array[int] = [0]
	distances[0] = 0
	var head := 0
	while head < queue.size():
		var current: int = queue[head]
		head += 1
		if current < 0 or current >= edges.size():
			continue
		for edge: Dictionary in edges[current]:
			var next_index := int(edge.get("to", -1))
			if next_index < 0 or next_index >= edges.size() or distances.has(next_index):
				continue
			distances[next_index] = int(distances[current]) + 1
			queue.append(next_index)
	return distances

static func _analyze_rhythm(model: LevelModel) -> Dictionary:
	var channels_value: Variant = model.tension_budget.get("channels", [])
	var channels: Array = channels_value if typeof(channels_value) == TYPE_ARRAY else []
	var channel_totals: Dictionary = {}
	var channel_peaks: Dictionary = {}
	for channel_value: Variant in channels:
		var channel_id := str(channel_value)
		channel_totals[channel_id] = 0.0
		channel_peaks[channel_id] = 0.0

	var beat_profile: Array = []
	var beat_type_counts: Dictionary = {}
	var beats_without_actions: Array[String] = []
	for beat_index in range(model.beats.size()):
		var raw_beat: Variant = model.beats[beat_index]
		if typeof(raw_beat) != TYPE_DICTIONARY:
			continue
		var beat: Dictionary = raw_beat
		var intensity_value: Variant = beat.get("intensity", {})
		var intensity: Dictionary = intensity_value if typeof(intensity_value) == TYPE_DICTIONARY else {}
		var beat_intensity: Dictionary = {}
		for channel_value: Variant in channels:
			var channel_id := str(channel_value)
			var value := float(intensity.get(channel_id, 0.0))
			beat_intensity[channel_id] = value
			channel_totals[channel_id] = float(channel_totals[channel_id]) + value
			channel_peaks[channel_id] = maxf(float(channel_peaks[channel_id]), value)
		var action_ids_value: Variant = beat.get("action_ids", [])
		var action_ids: Array = action_ids_value if typeof(action_ids_value) == TYPE_ARRAY else []
		if action_ids.is_empty():
			beats_without_actions.append(str(beat.get("id", "beat_%d" % beat_index)))
		var beat_type := str(beat.get("type", "(без типа)"))
		beat_type_counts[beat_type] = int(beat_type_counts.get(beat_type, 0)) + 1
		beat_profile.append({
			"index": beat_index,
			"id": str(beat.get("id", "beat_%d" % beat_index)),
			"type": beat_type,
			"purpose": str(beat.get("purpose", "")),
			"action_ids": action_ids.duplicate(),
			"intensity": beat_intensity
		})

	var beat_count := beat_profile.size()
	var channel_summary: Dictionary = {}
	for channel_value: Variant in channels:
		var channel_id := str(channel_value)
		channel_summary[channel_id] = {
			"total": float(channel_totals[channel_id]),
			"average_per_beat": float(channel_totals[channel_id]) / float(beat_count) if beat_count > 0 else 0.0,
			"peak_single_beat": float(channel_peaks[channel_id])
		}

	return {
		"beat_count": beat_count,
		"beat_type_counts": beat_type_counts,
		"channel_summary": channel_summary,
		"beats_without_actions": beats_without_actions,
		"beat_profile": beat_profile,
		"interpretation_note": "Профиль отражает порядок деклараций beats в JSON, а не восстановленный маршрут прохождения."
	}
