extends RefCounted
class_name LevelDesignSpatialComposer

## Orthogonal room-graph embedding for Architectural Layout v1.
## Every semantic transition is retained. Horizontal edges become shared-wall
## openings; vertical edges become stair transitions. Cycles are constraints,
## not discarded edges. The search backtracks when a placement collides.

const SCHEMA_VERSION := 1
const FLOOR_HEIGHT_MIN := 4.0
const WALL_THICKNESS := 0.22
const FLOOR_THICKNESS := 0.28
const WALL_HEIGHT_DEFAULT := 3.2
const MIN_ROOM_SIZE := 3.0
const STAIR_WIDTH_DEFAULT := 1.8
const EPSILON := 0.05
const TANGENT_OFFSETS := [0.0, 1.5, -1.5, 3.0, -3.0, 4.5, -4.5, 6.0, -6.0]

static func compose(design: LevelDesignModel, demand: Dictionary, options: Dictionary = {}) -> Dictionary:
	var result := {"success": false, "layout": {}, "issues": [], "floor_count": 0, "diagnostics": {}}
	if design == null:
		_error(result, "LevelDesignModel отсутствует.")
		return result
	if int(demand.get("schema_version", 0)) != 1:
		_error(result, "Некорректная версия Spatial Demand.")
		return result
	var demands: Dictionary = demand.get("spaces", {})
	var transition_demands: Dictionary = demand.get("transitions", {})
	if design.spaces.is_empty() or demands.size() != design.spaces.size():
		_error(result, "Spatial Demand не соответствует набору LevelSpace.")
		return result
	for sid: String in design.spaces:
		if not demands.has(sid):
			_error(result, "Отсутствует Spatial Demand для %s." % sid)
	for tid: String in design.transitions:
		if not transition_demands.has(tid):
			_error(result, "Отсутствует Spatial Demand для Transition %s." % tid)
	if not result.issues.is_empty():
		return result

	var start_id := str(options.get("start_space_id", demand.get("start_space_id", "")))
	if not design.spaces.has(start_id):
		_error(result, "Стартовое пространство не найдено: %s." % start_id)
		return result

	var transition_ids: Array = design.transitions.keys()
	transition_ids.sort()

	var adjacency: Dictionary = {}

	for sid: String in design.spaces:
		adjacency[sid] = []

	for raw_tid: Variant in transition_ids:
		var tid := str(raw_tid)
		var tr: Dictionary = design.transitions[tid]

		var a := str(tr.get("from_space_id", ""))
		var b := str(tr.get("to_space_id", ""))

		if not adjacency.has(a) or not adjacency.has(b) or a == b:
			_error(
				result,
				"Transition %s имеет некорректные концы." % tid
			)
			continue

		# Physical adjacency is independent of traversal direction.
		# Directionality remains in LevelDesignModel and gameplay logic.
		adjacency[a].append(tid)
		adjacency[b].append(tid)

	if not result.issues.is_empty():
		return result


	var room_sizes: Dictionary = {}

	for sid: String in design.spaces:
		var room_size := _calculate_room_size(demands[sid])

		if room_size == Vector2.ZERO:
			_error(
				result,
				"Невозможно подобрать размеры пространства %s: "
				+ "min_area=%s, target_area=%s, max_area=%s, "
				+ "min_width=%s, min_depth=%s, max_aspect=%s."
				% [
					sid,
					demands[sid].get("min_area_m2", 0.0),
					demands[sid].get("target_area_m2", 0.0),
					demands[sid].get("max_area_m2", 0.0),
					demands[sid].get("min_width_m", 0.0),
					demands[sid].get("min_depth_m", 0.0),
					demands[sid].get("max_aspect_ratio", 0.0)
				]
			)
			continue

		room_sizes[sid] = room_size

	if not result.issues.is_empty():
		return result

	# Assign floor indices from explicit vertical requirements. A cycle that
	# implies contradictory floor levels is rejected instead of being flattened.
	var floor_by_space: Dictionary = {start_id: 0}
	var queue: Array[String] = [start_id]
	var head := 0
	while head < queue.size():
		var current := queue[head]
		head += 1
		var edges: Array = adjacency[current]
		edges.sort()
		for raw_tid: Variant in edges:
			var tid := str(raw_tid)
			var tr: Dictionary = design.transitions[tid]
			var td: Dictionary = transition_demands[tid]
			var a := str(tr.from_space_id)
			var b := str(tr.to_space_id)
			var neighbor := b if a == current else a
			var delta := 1 if bool(td.get("vertical", false)) else 0
			var proposed := int(floor_by_space[current]) + delta
			# Vertical transitions are treated as upward from their declared from-space.
			if bool(td.get("vertical", false)) and a != current:
				proposed = int(floor_by_space[current]) - 1
			if floor_by_space.has(neighbor):
				if int(floor_by_space[neighbor]) != proposed:
					_error(result, "Противоречивые этажи в цикле через Transition %s (%s -> %s)." % [tid, current, neighbor])
			else:
				floor_by_space[neighbor] = proposed
				queue.append(neighbor)
	if floor_by_space.size() != design.spaces.size():
		_error(result, "Топология несвязна: часть LevelSpace недостижима от старта.")
		return result
	if not result.issues.is_empty():
		return result
	var min_floor := 0
	for sid: String in floor_by_space:
		min_floor = mini(min_floor, int(floor_by_space[sid]))
	for sid: String in floor_by_space:
		floor_by_space[sid] = int(floor_by_space[sid]) - min_floor

	var max_clearance := WALL_HEIGHT_DEFAULT
	for sid: String in demands:
		max_clearance = maxf(max_clearance, float(demands[sid].get("clear_height_m", WALL_HEIGHT_DEFAULT)))
	var floor_height := maxf(FLOOR_HEIGHT_MIN, float(options.get("floor_height_m", max_clearance + 0.6)))

	var centers: Dictionary = {}
	centers[start_id] = Vector3.ZERO
	var placed: Dictionary = {start_id: true}
	var state := {"attempts": 0, "max_attempts": int(options.get("max_layout_attempts", 6000))}
	var solved := _search_embedding(design, transition_demands, adjacency, room_sizes, floor_by_space, centers, placed, state)
	result.diagnostics = {"search_attempts": int(state.attempts), "search_limit": int(state.max_attempts), "placed_spaces": centers.size()}
	if not solved:
		_error(result, "Не найдено ортогональное размещение без пересечений, сохраняющее все связи. Попыток: %d. Увеличьте spatial demand/бюджет поиска или измените топологию." % int(state.attempts))
		return result

	var layout := {
		"schema_version": SCHEMA_VERSION,
		"start_space_id": start_id,
		"wall_height": WALL_HEIGHT_DEFAULT,
		"wall_thickness": WALL_THICKNESS,
		"floor_thickness": FLOOR_THICKNESS,
		"wall_height_by_space": {},
		"spaces": [],
		"transitions": [],
		"vertical_transitions": [],
		"floor_openings": [],
		"player_spawn": [],
		"landmark_positions": {},
		"anchor_positions": {}
	}
	var space_ids: Array = design.spaces.keys()
	space_ids.sort()
	for raw_sid: Variant in space_ids:
		var sid := str(raw_sid)
		var c: Vector3 = centers[sid]
		var size: Vector2 = room_sizes[sid]
		layout.spaces.append({"space_id": sid, "center": [c.x, float(floor_by_space[sid]) * floor_height, c.z], "size": [size.x, size.y]})
		layout.wall_height_by_space[sid] = maxf(WALL_HEIGHT_DEFAULT, float(demands[sid].get("clear_height_m", WALL_HEIGHT_DEFAULT)))

	for raw_tid: Variant in transition_ids:
		var tid := str(raw_tid)
		var tr: Dictionary = design.transitions[tid]
		var td: Dictionary = transition_demands[tid]
		var from_id := str(tr.from_space_id)
		var to_id := str(tr.to_space_id)
		var from_floor := int(floor_by_space[from_id])
		var to_floor := int(floor_by_space[to_id])
		var from_center: Vector3 = centers[from_id]
		var to_center: Vector3 = centers[to_id]
		var from_size: Vector2 = room_sizes[from_id]
		var to_size: Vector2 = room_sizes[to_id]
		if bool(td.get("vertical", false)):
			var run := minf(6.0, minf(minf(from_size.x, from_size.y), minf(to_size.x, to_size.y)) - 1.0)
			if run < 2.0:
				_error(result, "Недостаточно места для лестницы %s." % tid)
				continue
			var stair_width := clampf(float(td.get("preferred_width_m", STAIR_WIDTH_DEFAULT)), 1.2, 2.4)
			var low_to_high := to_floor > from_floor
			var start_x := from_center.x - run * 0.5 if low_to_high else from_center.x + run * 0.5
			var end_x := to_center.x + run * 0.5 if low_to_high else to_center.x - run * 0.5
			var start := Vector3(start_x, float(from_floor) * floor_height, from_center.z)
			var finish := Vector3(end_x, float(to_floor) * floor_height, to_center.z)
			var rise := absf(finish.y - start.y)
			var steps := maxi(3, ceili(rise / 0.19))
			layout.vertical_transitions.append({"transition_id": tid, "start": [start.x, start.y, start.z], "end": [finish.x, finish.y, finish.z], "width": stair_width, "steps": steps})
			var upper_id := from_id if from_floor > to_floor else to_id
			var upper_center: Vector3 = centers[upper_id]
			layout.floor_openings.append({"opening_id": "stairwell_%s" % tid, "space_id": upper_id, "center_xz": [upper_center.x, upper_center.z], "size": [run + 0.4, stair_width + 0.4], "transition_id": tid})
		else:
			var relation := _shared_port(from_center, from_size, to_center, to_size, float(td.get("preferred_width_m", 2.0)))
			if not bool(relation.get("valid", false)):
				_error(result, "Горизонтальный Transition %s не имеет общей границы достаточной длины." % tid)
				continue
			layout.transitions.append({
				"transition_id": tid,
				"from_side": relation.from_side,
				"to_side": relation.to_side,
				"from_offset": relation.from_offset,
				"to_offset": relation.to_offset,
				"width": clampf(float(td.get("preferred_width_m", 2.0)), 1.2, 6.0),
				"height": minf(2.5, WALL_HEIGHT_DEFAULT - 0.1)
			})
	if not result.issues.is_empty():
		return result

	# Explicit atrium relationship: a gallery stacked above a main hall receives
	# a real floor void, separate from the stair shaft.
	for raw_tid: Variant in transition_ids:
		var tid := str(raw_tid)
		var td: Dictionary = transition_demands[tid]
		if not bool(td.get("vertical", false)):
			continue
		var tr: Dictionary = design.transitions[tid]
		var a := str(tr.from_space_id)
		var b := str(tr.to_space_id)
		var lower_id := a if int(floor_by_space[a]) < int(floor_by_space[b]) else b
		var upper_id := b if lower_id == a else a
		var lower_role := str(design.spaces[lower_id].get("spatial_role", design.spaces[lower_id].get("role", ""))).to_lower()
		var upper_role := str(design.spaces[upper_id].get("spatial_role", design.spaces[upper_id].get("role", ""))).to_lower()
		if (lower_role.contains("atrium") or lower_role.contains("main_hall") or lower_role.contains("hub")) and upper_role.contains("gallery"):
			var upper_center: Vector3 = centers[upper_id]
			var upper_size: Vector2 = room_sizes[upper_id]
			layout.floor_openings.append({
				"opening_id": "atrium_void",
				"space_id": upper_id,
				"center_xz": [upper_center.x, upper_center.z + minf(2.5, upper_size.y * 0.28)],
				"size": [1.8, 1.8]
			})

	var spawn: Vector3 = centers[start_id]
	layout.player_spawn = [spawn.x, float(floor_by_space[start_id]) * floor_height + 0.1, spawn.z]
	for landmark_id: String in design.landmarks:
		var sid := str(design.landmarks[landmark_id].get("space_id", ""))
		if centers.has(sid):
			var p: Vector3 = centers[sid]
			layout.landmark_positions[landmark_id] = [p.x, float(floor_by_space[sid]) * floor_height + 1.5, p.z]
	for placement_id: String in design.event_placements:
		var placement: Dictionary = design.event_placements[placement_id]
		var anchor_id := str(placement.get("anchor_id", ""))
		var sid := str(placement.get("space_id", ""))
		if not anchor_id.is_empty() and centers.has(sid):
			var p: Vector3 = centers[sid]
			layout.anchor_positions[anchor_id] = {"position": [p.x, float(floor_by_space[sid]) * floor_height + 1.0, p.z]}

	result.layout = layout
	result.floor_count = 1
	for sid: String in floor_by_space:
		result.floor_count = maxi(int(result.floor_count), int(floor_by_space[sid]) + 1)
	result.success = true
	return result


static func _search_embedding(design: LevelDesignModel, transition_demands: Dictionary, adjacency: Dictionary, room_sizes: Dictionary, floor_by_space: Dictionary, centers: Dictionary, placed: Dictionary, state: Dictionary) -> bool:
	if placed.size() == design.spaces.size():
		return true
	if int(state.attempts) >= int(state.max_attempts):
		return false
	var chosen_id := ""
	var best_links := -1
	for sid: String in design.spaces:
		if placed.has(sid):
			continue
		var linked := 0
		for raw_tid: Variant in adjacency[sid]:
			var tr: Dictionary = design.transitions[str(raw_tid)]
			var other := str(tr.to_space_id) if str(tr.from_space_id) == sid else str(tr.from_space_id)
			if placed.has(other):
				linked += 1
		if linked > best_links:
			best_links = linked
			chosen_id = sid
	if chosen_id.is_empty() or best_links <= 0:
		return false
	var candidates := _candidate_positions(chosen_id, design, transition_demands, adjacency, room_sizes, floor_by_space, centers, placed)
	for candidate: Vector2 in candidates:
		state.attempts = int(state.attempts) + 1
		if int(state.attempts) > int(state.max_attempts):
			return false
		if not _candidate_valid(chosen_id, candidate, design, transition_demands, adjacency, room_sizes, floor_by_space, centers, placed):
			continue
		centers[chosen_id] = Vector3(candidate.x, 0.0, candidate.y)
		placed[chosen_id] = true
		if _search_embedding(design, transition_demands, adjacency, room_sizes, floor_by_space, centers, placed, state):
			return true
		centers.erase(chosen_id)
		placed.erase(chosen_id)
	return false


static func _candidate_positions(sid: String, design: LevelDesignModel, transition_demands: Dictionary, adjacency: Dictionary, room_sizes: Dictionary, floor_by_space: Dictionary, centers: Dictionary, placed: Dictionary) -> Array[Vector2]:
	var candidates: Array[Vector2] = []
	var seen: Dictionary = {}
	var own_size: Vector2 = room_sizes[sid]
	for raw_tid: Variant in adjacency[sid]:
		var tid := str(raw_tid)
		var tr: Dictionary = design.transitions[tid]
		var other := str(tr.to_space_id) if str(tr.from_space_id) == sid else str(tr.from_space_id)
		if not placed.has(other):
			continue
		var td: Dictionary = transition_demands[tid]
		var other_center: Vector3 = centers[other]
		if bool(td.get("vertical", false)):
			var vertical_key := "%.3f|%.3f" % [other_center.x, other_center.z]
			if not seen.has(vertical_key):
				seen[vertical_key] = true
				candidates.append(Vector2(other_center.x, other_center.z))
			continue
		if int(floor_by_space[sid]) != int(floor_by_space[other]):
			continue
		var other_size: Vector2 = room_sizes[other]
		for side in ["east", "west", "north", "south"]:
			for tangent: float in TANGENT_OFFSETS:
				var p := Vector2(other_center.x, other_center.z)
				match side:
					"east": p = Vector2(other_center.x + (other_size.x + own_size.x) * 0.5, other_center.z + tangent)
					"west": p = Vector2(other_center.x - (other_size.x + own_size.x) * 0.5, other_center.z + tangent)
					"north": p = Vector2(other_center.x + tangent, other_center.z - (other_size.y + own_size.y) * 0.5)
					"south": p = Vector2(other_center.x + tangent, other_center.z + (other_size.y + own_size.y) * 0.5)
				var key := "%.3f|%.3f" % [p.x, p.y]
				if not seen.has(key):
					seen[key] = true
					candidates.append(p)
	# Prefer compact placements, but do not sacrifice constraints for compactness.
	candidates.sort_custom(func(a: Vector2, b: Vector2) -> bool:
		return _candidate_score(a, centers, placed) < _candidate_score(b, centers, placed)
	)
	return candidates


static func _candidate_valid(sid: String, p: Vector2, design: LevelDesignModel, transition_demands: Dictionary, adjacency: Dictionary, room_sizes: Dictionary, floor_by_space: Dictionary, centers: Dictionary, placed: Dictionary) -> bool:
	var own_size: Vector2 = room_sizes[sid]
	for other: String in placed:
		if int(floor_by_space[sid]) != int(floor_by_space[other]):
			continue
		var oc: Vector3 = centers[other]
		var os: Vector2 = room_sizes[other]
		if absf(p.x - oc.x) < (own_size.x + os.x) * 0.5 - EPSILON and absf(p.y - oc.z) < (own_size.y + os.y) * 0.5 - EPSILON:
			return false
	for raw_tid: Variant in adjacency[sid]:
		var tid := str(raw_tid)
		var tr: Dictionary = design.transitions[tid]
		var other := str(tr.to_space_id) if str(tr.from_space_id) == sid else str(tr.from_space_id)
		if not placed.has(other):
			continue
		var td: Dictionary = transition_demands[tid]
		var oc: Vector3 = centers[other]
		if bool(td.get("vertical", false)):
			if absf(p.x - oc.x) > EPSILON or absf(p.y - oc.z) > EPSILON:
				return false
		else:
			var relation := _shared_port(Vector3(p.x, 0.0, p.y), own_size, oc, room_sizes[other], float(td.get("min_width_m", 1.2)))
			if not bool(relation.get("valid", false)):
				return false
	return true


static func _shared_port(a: Vector3, asize: Vector2, b: Vector3, bsize: Vector2, required_width: float) -> Dictionary:
	var half_a_x := asize.x * 0.5
	var half_a_z := asize.y * 0.5
	var half_b_x := bsize.x * 0.5
	var half_b_z := bsize.y * 0.5
	var overlap := 0.0
	var port := 0.0
	var side_a := ""
	var side_b := ""
	var offset_a := 0.0
	var offset_b := 0.0
	if absf((a.x + half_a_x) - (b.x - half_b_x)) <= EPSILON:
		overlap = minf(a.z + half_a_z, b.z + half_b_z) - maxf(a.z - half_a_z, b.z - half_b_z)
		port = (maxf(a.z - half_a_z, b.z - half_b_z) + minf(a.z + half_a_z, b.z + half_b_z)) * 0.5
		side_a = "east"
		side_b = "west"
		offset_a = port - a.z
		offset_b = port - b.z
	elif absf((a.x - half_a_x) - (b.x + half_b_x)) <= EPSILON:
		overlap = minf(a.z + half_a_z, b.z + half_b_z) - maxf(a.z - half_a_z, b.z - half_b_z)
		port = (maxf(a.z - half_a_z, b.z - half_b_z) + minf(a.z + half_a_z, b.z + half_b_z)) * 0.5
		side_a = "west"
		side_b = "east"
		offset_a = port - a.z
		offset_b = port - b.z
	elif absf((a.z - half_a_z) - (b.z + half_b_z)) <= EPSILON:
		overlap = minf(a.x + half_a_x, b.x + half_b_x) - maxf(a.x - half_a_x, b.x - half_b_x)
		port = (maxf(a.x - half_a_x, b.x - half_b_x) + minf(a.x + half_a_x, b.x + half_b_x)) * 0.5
		side_a = "north"
		side_b = "south"
		offset_a = port - a.x
		offset_b = port - b.x
	elif absf((a.z + half_a_z) - (b.z - half_b_z)) <= EPSILON:
		overlap = minf(a.x + half_a_x, b.x + half_b_x) - maxf(a.x - half_a_x, b.x - half_b_x)
		port = (maxf(a.x - half_a_x, b.x - half_b_x) + minf(a.x + half_a_x, b.x + half_b_x)) * 0.5
		side_a = "south"
		side_b = "north"
		offset_a = port - a.x
		offset_b = port - b.x
	return {"valid": not side_a.is_empty() and overlap >= required_width + 0.1, "from_side": side_a, "to_side": side_b, "from_offset": offset_a, "to_offset": offset_b, "overlap": overlap}


static func _candidate_score(p: Vector2, centers: Dictionary, placed: Dictionary) -> float:
	var score := 0.0
	for sid: String in placed:
		var c: Vector3 = centers[sid]
		score += p.distance_to(Vector2(c.x, c.z))
	return score



static func _calculate_room_size(demand: Dictionary) -> Vector2:
	var min_area := float(demand.get("min_area_m2", 25.0))
	var target_area := float(demand.get("target_area_m2", 45.0))
	var max_area := float(demand.get("max_area_m2", 85.0))

	var min_width := maxf(MIN_ROOM_SIZE, float(demand.get("min_width_m", 4.5)))
	var min_depth := maxf(MIN_ROOM_SIZE, float(demand.get("min_depth_m", 4.5)))
	var max_aspect := maxf(1.0, float(demand.get("max_aspect_ratio", 2.5)))

	if min_area <= 0.0 or target_area <= 0.0 or max_area <= 0.0:
		return Vector2.ZERO

	if min_area > target_area or target_area > max_area:
		return Vector2.ZERO

	if min_width * min_depth > max_area:
		return Vector2.ZERO

	# Проверяем несколько площадей: целевую и обе границы.
	# Это позволяет найти допустимую комнату, даже если target_area
	# невозможно реализовать при заданных минимальных габаритах.
	var area_candidates: Array[float] = [
		target_area,
		min_area,
		max_area,
		min_width * min_depth
	]

	var candidates: Array[Vector2] = []

	for area: float in area_candidates:
		area = clampf(area, min_area, max_area)

		# При d = area / w:
		# w / d <= max_aspect
		# d / w <= max_aspect
		var lower_width := maxf(
			min_width,
			sqrt(area / max_aspect)
		)

		var upper_width := minf(
			area / min_depth,
			sqrt(area * max_aspect)
		)

		if lower_width > upper_width + 0.001:
			continue

		var width := clampf(
			sqrt(area),
			lower_width,
			upper_width
		)

		var depth := area / width
		var size := Vector2(width, depth)

		var actual_area := size.x * size.y
		var actual_aspect := maxf(
			size.x / size.y,
			size.y / size.x
		)

		if actual_area < min_area - 0.001:
			continue
		if actual_area > max_area + 0.001:
			continue
		if actual_aspect > max_aspect + 0.001:
			continue
		if size.x < min_width - 0.001:
			continue
		if size.y < min_depth - 0.001:
			continue

		candidates.append(size)

	if candidates.is_empty():
		return Vector2.ZERO

	var best := candidates[0]
	var best_score := INF

	for candidate: Vector2 in candidates:
		var area_error := absf(candidate.x * candidate.y - target_area)
		var aspect := maxf(
			candidate.x / candidate.y,
			candidate.y / candidate.x
		)

		var score := area_error + aspect * 0.001

		if score < best_score:
			best_score = score
			best = candidate

	return best

static func _error(result: Dictionary, message: String) -> void:
	result.issues.append(message)
