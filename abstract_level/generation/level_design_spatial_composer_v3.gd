extends RefCounted
class_name LevelDesignSpatialComposerV3

const LegacyComposerV2 = preload(
	"res://abstract_level/generation/level_design_spatial_composer.gd"
)

## Continuous, constraint-driven macro-space embedding.
##
## The previous implementation placed rooms on a small set of orthogonal
## offsets and used recursive backtracking to find a valid arrangement. This
## implementation keeps the existing Architectural Layout contract, but uses
## continuous positions, graph springs, collision resolution and corridor
## clearance forces. Transition connectivity is never changed.

const SCHEMA_VERSION := 1
const FLOOR_HEIGHT_MIN := 4.0
const WALL_THICKNESS := 0.22
const FLOOR_THICKNESS := 0.28
const WALL_HEIGHT_DEFAULT := 3.2
const MIN_ROOM_SIZE := 3.0
const STAIR_WIDTH_DEFAULT := 1.8
const EPSILON := 0.05
const DEFAULT_CORRIDOR_CLEARANCE := 0.75
const MAX_CANDIDATES := 16
const SOLVER_ITERATIONS := 220
const OVERLAP_ITERATIONS := 180


static func compose_candidates(
	design: LevelDesignModel,
	demand: Dictionary,
	options: Dictionary = {}
) -> Dictionary:
	var requested := clampi(int(options.get("candidate_count", 8)), 1, MAX_CANDIDATES)
	var result := {
		"success": false,
		"layout": {},
		"issues": [],
		"floor_count": 0,
		"diagnostics": {
			"candidate_count_requested": requested,
			"candidate_count_tested": 0,
			"candidate_count_valid": 0,
			"selected_embedding_root": "",
			"selected_candidate_index": -1,
			"candidate_summaries": [],
			"distinct_layouts": 0,
			"selection_pool_size": requested,
			"selected_score": INF,
			"continuous_embedding": true
		}
	}

	if design == null:
		result.issues.append("LevelDesignModel отсутствует.")
		return result
	if int(demand.get("schema_version", 0)) != 1:
		result.issues.append("Некорректная версия Spatial Demand.")
		return result
	if design.spaces.is_empty() or demand.get("spaces", {}).size() != design.spaces.size():
		result.issues.append("Spatial Demand не соответствует набору LevelSpace.")
		return result

	for raw_issue: Variant in demand.get("source_issues", []):
		if typeof(raw_issue) == TYPE_DICTIONARY and str(raw_issue.get("severity", "ERROR")).to_upper() == "ERROR":
			result.issues.append(str(raw_issue.get("message", "Ошибка Spatial Demand.")))
	if not result.issues.is_empty():
		return result

	var start_id := str(options.get("start_space_id", demand.get("start_space_id", "")))
	if not design.spaces.has(start_id):
		result.issues.append("Стартовое пространство не найдено: %s." % start_id)
		return result

	var selected_layout: Dictionary = {}
	var selected_score := INF
	var selected_index := -1
	var signatures: Dictionary = {}
	var first_failure := ""
	var floor_count := 0
	var seed := int(options.get("seed", 0))

	for candidate_index in range(requested):
		result.diagnostics.candidate_count_tested += 1
		var candidate_seed := seed + candidate_index * 7919
		var candidate := _compose_single_candidate(
			design,
			demand,
			start_id,
			candidate_seed,
			options
		)
		if not bool(candidate.get("success", false)):
			var issue_text := _join_issues(candidate.get("issues", []))
			if first_failure.is_empty():
				first_failure = issue_text
			result.diagnostics.candidate_summaries.append({
				"candidate_index": candidate_index,
				"success": false,
				"issues": candidate.get("issues", []).duplicate(true),
				"solver_diagnostics": candidate.get("diagnostics", {}).duplicate(true)
			})
			continue

		var layout: Dictionary = candidate.layout
		var signature := _layout_signature(layout)
		if signatures.has(signature):
			result.diagnostics.candidate_summaries.append({
				"candidate_index": candidate_index,
				"success": true,
				"duplicate": true,
				"score": float(candidate.score)
			})
			continue

		signatures[signature] = true
		result.diagnostics.candidate_count_valid += 1
		var score := float(candidate.score)
		result.diagnostics.candidate_summaries.append({
			"candidate_index": candidate_index,
			"success": true,
			"duplicate": false,
			"score": score,
			"footprint_area": float(candidate.get("footprint_area", 0.0)),
			"connector_length": float(candidate.get("connector_length", 0.0))
		})
		if score < selected_score:
			selected_score = score
			selected_layout = layout
			selected_index = candidate_index
			floor_count = int(candidate.get("floor_count", 1))

	result.diagnostics.distinct_layouts = signatures.size()
	result.diagnostics.selected_embedding_root = start_id
	result.diagnostics.selected_candidate_index = selected_index
	result.diagnostics.selected_score = selected_score
	result.diagnostics.source_diagnostics = {
		"solver": "continuous_graph_embedding",
		"iterations": SOLVER_ITERATIONS,
		"collision_iterations": OVERLAP_ITERATIONS,
		"candidate_seeds_tested": result.diagnostics.candidate_count_tested
	}

	result.diagnostics["continuous_success"] = not selected_layout.is_empty()
	result.diagnostics["continuous_failure_summary"] = []
	for candidate_summary: Dictionary in result.diagnostics.candidate_summaries:
		if not bool(candidate_summary.get("success", false)):
			result.diagnostics.continuous_failure_summary.append({
				"candidate_index": int(candidate_summary.get("candidate_index", -1)),
				"issues": candidate_summary.get("issues", []).duplicate(true),
				"solver_diagnostics": candidate_summary.get("solver_diagnostics", {}).duplicate(true)
			})
	result.diagnostics["continuous_failure_count"] = result.diagnostics.continuous_failure_summary.size()

	if selected_layout.is_empty():
		var continuous_failure := _join_issues([first_failure])
		if not bool(options.get("allow_legacy_fallback", true)):
			var all_failures: Array[String] = []
			for failure: Dictionary in result.diagnostics.continuous_failure_summary:
				all_failures.append(
					"candidate %d: %s" % [
						int(failure.get("candidate_index", -1)),
						_join_issues(failure.get("issues", []))
					]
				)
			result.diagnostics["legacy_fallback"] = false
			result.diagnostics["continuous_failure_details"] = all_failures
			result.issues.append(
				"Непрерывная композиция не смогла построить ни одного допустимого кандидата: %s" % _join_issues(all_failures)
			)
			return result

		var legacy_result: Dictionary = LegacyComposerV2.compose(
			design,
			demand,
			options
		)
		if bool(legacy_result.get("success", false)):
			selected_layout = legacy_result.get("layout", {}).duplicate(true)
			selected_layout["embedding_method"] = "legacy_orthogonal_fallback"
			floor_count = int(legacy_result.get("floor_count", 1))
			result.diagnostics["continuous_embedding"] = false
			result.diagnostics["legacy_fallback"] = true
			result.diagnostics["legacy_fallback_reason"] = continuous_failure
			result.diagnostics["legacy_diagnostics"] = legacy_result.get("diagnostics", {}).duplicate(true)
		else:
			result.issues.append(
				"Непрерывная композиция не прошла проверку (%s); совместимый ортогональный fallback также не сработал (%s)." % [
					continuous_failure,
					_join_issues(legacy_result.get("issues", []))
				]
			)
			return result
	else:
		result.diagnostics["legacy_fallback"] = false

	result.success = true
	result.layout = selected_layout
	result.floor_count = floor_count
	return result


static func _compose_single_candidate(
	design: LevelDesignModel,
	demand: Dictionary,
	start_id: String,
	seed: int,
	options: Dictionary
) -> Dictionary:
	var demands: Dictionary = demand.get("spaces", {})
	var raw_transition_demands: Dictionary = demand.get("transitions", {})
	var transition_demands: Dictionary = {}
	var space_ids: Array = design.spaces.keys()
	space_ids.sort()
	var transition_ids: Array = design.transitions.keys()
	transition_ids.sort()

	var issues: Array[String] = []
	for tid_value: Variant in transition_ids:
		var tid := str(tid_value)
		if not raw_transition_demands.has(tid):
			issues.append("Отсутствует Spatial Demand для Transition %s." % tid)
			continue
		var transition_demand: Dictionary = raw_transition_demands[tid].duplicate(true)
		var geometry_mode := str(transition_demand.get("geometry_mode", "connector")).to_lower()
		if geometry_mode not in ["connector", "shared_wall"]:
			issues.append("Неизвестный geometry_mode у Transition %s." % tid)
			continue
		transition_demand["geometry_mode"] = geometry_mode
		transition_demand["vertical"] = bool(transition_demand.get("vertical", false))
		var minimum_width := maxf(0.9, float(transition_demand.get("min_width_m", 1.2)))
		var preferred_width := maxf(minimum_width, float(transition_demand.get("preferred_width_m", 2.0)))
		var maximum_width := float(transition_demand.get("max_width_m", 6.0))
		if minimum_width > 6.0 or preferred_width > 6.0 or minimum_width > maximum_width:
			issues.append("Ширина Transition %s выходит за допустимый диапазон генератора." % tid)
			continue
		transition_demand["min_width_m"] = minimum_width
		transition_demand["preferred_width_m"] = clampf(preferred_width, minimum_width, maximum_width)
		if not bool(transition_demand["vertical"]) and geometry_mode == "connector":
			var min_length := float(transition_demand.get("min_connector_length_m", 2.0))
			var preferred_length := float(transition_demand.get("preferred_connector_length_m", 3.0))
			if min_length < 1.0 or preferred_length < min_length:
				issues.append("Некорректный диапазон длины Connector у %s." % tid)
				continue
			transition_demand["min_connector_length_m"] = min_length
			transition_demand["preferred_connector_length_m"] = preferred_length
		transition_demands[tid] = transition_demand
	if not issues.is_empty():
		return {"success": false, "issues": issues}

	var room_sizes: Dictionary = {}
	for sid_value: Variant in space_ids:
		var sid := str(sid_value)
		if not demands.has(sid):
			issues.append("Отсутствует Spatial Demand для %s." % sid)
			continue
		var size := _calculate_room_size(demands[sid])
		if size == Vector2.ZERO:
			issues.append("Невозможно подобрать размеры пространства %s." % sid)
		else:
			room_sizes[sid] = size
	if not issues.is_empty():
		return {"success": false, "issues": issues}

	var adjacency: Dictionary = {}
	for sid: String in space_ids:
		adjacency[sid] = []
	for tid_value: Variant in transition_ids:
		var tid := str(tid_value)
		var transition: Dictionary = design.transitions[tid]
		var from_id := str(transition.get("from_space_id", ""))
		var to_id := str(transition.get("to_space_id", ""))
		if from_id == to_id or not adjacency.has(from_id) or not adjacency.has(to_id):
			issues.append("Transition %s имеет некорректные концы." % tid)
			continue
		if not transition_demands.has(tid):
			issues.append("Отсутствует Spatial Demand для Transition %s." % tid)
			continue
		adjacency[from_id].append({"transition_id": tid, "neighbor_id": to_id})
		adjacency[to_id].append({"transition_id": tid, "neighbor_id": from_id})
	if not issues.is_empty():
		return {"success": false, "issues": issues}

	var floor_result := _assign_floors(design, transition_demands, adjacency, start_id)
	if not bool(floor_result.get("valid", false)):
		return {"success": false, "issues": [str(floor_result.get("reason", "Не удалось назначить этажи."))]}
	var floor_by_space: Dictionary = floor_result.floors
	var floor_count := int(floor_result.floor_count)

	var max_clearance := WALL_HEIGHT_DEFAULT
	for sid: String in demands:
		max_clearance = maxf(max_clearance, float(demands[sid].get("clear_height_m", WALL_HEIGHT_DEFAULT)))
	var minimum_vertical_rise := 0.0
	var preferred_vertical_rise := 0.0
	for tid: String in transition_demands:
		var vertical_demand: Dictionary = transition_demands[tid]
		if not bool(vertical_demand.get("vertical", false)):
			continue
		minimum_vertical_rise = maxf(minimum_vertical_rise, float(vertical_demand.get("min_vertical_rise_m", 0.0)))
		preferred_vertical_rise = maxf(preferred_vertical_rise, float(vertical_demand.get("preferred_vertical_rise_m", 0.0)))
	var required_floor_height := maxf(max_clearance + 0.6, maxf(minimum_vertical_rise, preferred_vertical_rise))
	var floor_height := maxf(FLOOR_HEIGHT_MIN, float(options.get("floor_height_m", required_floor_height)))
	if floor_height < max_clearance + 0.6 or floor_height < minimum_vertical_rise - 0.001:
		return {"success": false, "issues": ["Заданная высота этажа %.2f м не удовлетворяет clearance/rise требованиям." % floor_height]}

	var vertical_groups := _build_vertical_groups(design, transition_demands, adjacency, space_ids)
	var positions := _initial_positions(
		design,
		transition_demands,
		adjacency,
		room_sizes,
		floor_by_space,
		vertical_groups.group_by_space,
		start_id,
		seed
	)
	if positions.size() != design.spaces.size():
		return {"success": false, "issues": ["Граф LevelSpace не связан со стартовым пространством."]}

	var portal_constraints := _build_locked_portal_constraints(
		design,
		transition_demands,
		room_sizes,
		floor_by_space,
		positions
	)
	_relax_positions(
		design,
		transition_demands,
		adjacency,
		room_sizes,
		floor_by_space,
		vertical_groups,
		positions,
		start_id,
		seed,
		portal_constraints
	)
	# Keep the portal axes selected for the relaxation stage, but derive the
	# actual side from the final relaxed positions. The collision solver must
	# not inherit a side chosen from the pre-relaxation embedding.
	portal_constraints = _lock_portal_sides_after_relaxation(
		portal_constraints,
		positions
	)
	var collision_result := _resolve_room_overlaps(
		design,
		transition_demands,
		room_sizes,
		floor_by_space,
		vertical_groups,
		positions,
		start_id,
		portal_constraints
	)
	if not bool(collision_result.get("valid", false)):
		return {
			"success": false,
			"issues": [
				str(collision_result.get(
					"reason",
					"Не удалось устранить пересечения помещений."
				))
			],
			"diagnostics": {
				"collision_solver": collision_result.get(
					"diagnostics",
					{}
				).duplicate(true),
				"collision_corrections": int(
					collision_result.get("corrections", 0)
				)
			}
		}
	var layout := _build_layout(
		design,
		demands,
		transition_demands,
		room_sizes,
		floor_by_space,
		positions,
		start_id,
		floor_height
	)
	var portal_result := _build_horizontal_transitions(
		design,
		transition_demands,
		room_sizes,
		floor_by_space,
		positions,
		floor_height,
		layout
	)
	if not bool(portal_result.get("valid", false)):
		return {"success": false, "issues": [str(portal_result.get("reason", "Не удалось разместить порталы и соединители."))]}

	var vertical_result := _build_vertical_transitions(
		design,
		transition_demands,
		room_sizes,
		floor_by_space,
		positions,
		floor_height,
		layout
	)
	if not bool(vertical_result.get("valid", false)):
		return {"success": false, "issues": [str(vertical_result.get("reason", "Не удалось построить вертикальные переходы."))]}

	_add_atrium_openings(design, floor_by_space, positions, room_sizes, layout)
	_add_spawn_and_anchors(design, floor_by_space, positions, floor_height, start_id, layout)

	var footprint_area := _layout_footprint_area(layout)
	var connector_length := _total_connector_length(layout)
	var direct_conflicts := int(layout.get("direct_corridor_conflicts", []).size())
	var score := footprint_area * 0.035 + connector_length * 1.0 + _layout_aspect_penalty(layout) * 2.0 + float(direct_conflicts) * 16.0
	return {
		"success": true,
		"layout": layout,
		"floor_count": floor_count,
		"score": score,
		"footprint_area": footprint_area,
		"connector_length": connector_length,
		"diagnostics": {
			"solver": "continuous_graph_embedding",
			"rooms": design.spaces.size(),
			"transitions": design.transitions.size(),
			"positions": positions.size(),
			"collision_corrections": int(collision_result.get("corrections", 0)),
			"connector_count": layout.connectors.size(),
			"direct_corridor_conflicts": direct_conflicts
		}
	}


static func _assign_floors(
	design: LevelDesignModel,
	transition_demands: Dictionary,
	adjacency: Dictionary,
	start_id: String
) -> Dictionary:
	var floors: Dictionary = {start_id: 0}
	var queue: Array[String] = [start_id]
	var head := 0
	while head < queue.size():
		var current := queue[head]
		head += 1
		for edge: Dictionary in adjacency[current]:
			var tid := str(edge.transition_id)
			var neighbor := str(edge.neighbor_id)
			var transition_demand: Dictionary = transition_demands[tid]
			var transition: Dictionary = design.transitions[tid]
			var delta := 0
			if bool(transition_demand.get("vertical", false)):
				delta = 1 if str(transition.get("from_space_id", "")) == current else -1
			var expected := int(floors[current]) + delta
			if floors.has(neighbor):
				if int(floors[neighbor]) != expected:
					return {"valid": false, "reason": "Противоречивые этажи в цикле через Transition %s." % tid}
			else:
				floors[neighbor] = expected
				queue.append(neighbor)
	if floors.size() != design.spaces.size():
		return {"valid": false, "reason": "Топология несвязна: часть LevelSpace недостижима от старта."}
	var minimum_floor := 0
	for sid: String in floors:
		minimum_floor = mini(minimum_floor, int(floors[sid]))
	for sid: String in floors:
		floors[sid] = int(floors[sid]) - minimum_floor
	var maximum_floor := 0
	for sid: String in floors:
		maximum_floor = maxi(maximum_floor, int(floors[sid]))
	return {"valid": true, "floors": floors, "floor_count": maximum_floor + 1}


static func _build_vertical_groups(
	design: LevelDesignModel,
	transition_demands: Dictionary,
	adjacency: Dictionary,
	space_ids: Array
) -> Dictionary:
	var visited: Dictionary = {}
	var groups: Array = []
	var group_by_space: Dictionary = {}
	for sid_value: Variant in space_ids:
		var sid := str(sid_value)
		if visited.has(sid):
			continue
		var group: Array[String] = []
		var queue: Array[String] = [sid]
		visited[sid] = true
		var head := 0
		while head < queue.size():
			var current := queue[head]
			head += 1
			group.append(current)
			for edge: Dictionary in adjacency[current]:
				var tid := str(edge.transition_id)
				if not bool(transition_demands[tid].get("vertical", false)):
					continue
				var neighbor := str(edge.neighbor_id)
				if not visited.has(neighbor):
					visited[neighbor] = true
					queue.append(neighbor)
		var group_id := "vg_%03d" % groups.size()
		groups.append(group)
		for member: String in group:
			group_by_space[member] = group_id
	return {"groups": groups, "group_by_space": group_by_space}



static func _initial_positions(
	design: LevelDesignModel,
	transition_demands: Dictionary,
	adjacency: Dictionary,
	room_sizes: Dictionary,
	floor_by_space: Dictionary,
	group_by_space: Dictionary,
	start_id: String,
	seed: int
) -> Dictionary:
	var positions: Dictionary = {start_id: Vector2.ZERO}
	var parent: Dictionary = {start_id: ""}
	var rng := RandomNumberGenerator.new()
	rng.seed = absi(seed + 19260817)

	var cardinal_step := PI * 0.5
	var queue: Array[String] = [start_id]
	var head := 0

	while head < queue.size():
		var current := queue[head]
		head += 1

		var fresh_horizontal: Array[Dictionary] = []
		var fresh_vertical: Array[Dictionary] = []

		var edges: Array = adjacency[current].duplicate(true)
		edges.sort_custom(
			func(a: Dictionary, b: Dictionary) -> bool:
				return str(a.neighbor_id) < str(b.neighbor_id)
		)

		for edge: Dictionary in edges:
			var neighbor := str(edge.neighbor_id)

			if positions.has(neighbor):
				continue

			var tid := str(edge.transition_id)

			if bool(transition_demands[tid].get("vertical", false)):
				fresh_vertical.append(edge)
			else:
				fresh_horizontal.append(edge)

		for edge: Dictionary in fresh_vertical:
			var neighbor := str(edge.neighbor_id)
			positions[neighbor] = positions[current]
			parent[neighbor] = current
			queue.append(neighbor)

		if fresh_horizontal.is_empty():
			continue

		var count := fresh_horizontal.size()
		var has_parent := not str(parent[current]).is_empty()

		var base_angle := rng.randf_range(-PI, PI)

		if has_parent:
			var incoming: Vector2 = (
				positions[current] - positions[str(parent[current])]
			)

			if incoming.length() > 0.01:
				base_angle = incoming.angle()

		# Начальная ориентация всегда совпадает с одной из четырёх осей.
		base_angle = (
			roundf(base_angle / cardinal_step) * cardinal_step
		)

		var total_span := 0.0

		if has_parent and count > 1:
			total_span = minf(
				deg_to_rad(270.0),
				deg_to_rad(120.0 + float(count - 2) * 45.0)
			)

		for child_index in range(count):
			var edge: Dictionary = fresh_horizontal[child_index]
			var neighbor := str(edge.neighbor_id)
			var tid := str(edge.transition_id)

			var angle_offset := 0.0

			if not has_parent:
				angle_offset = (
					TAU * float(child_index) / float(count)
				)
			elif count > 1:
				var normalized_index := (
					float(child_index) / float(count - 1)
				)

				angle_offset = lerpf(
					-total_span * 0.5,
					total_span * 0.5,
					normalized_index
				)

			# Портальная геометрия V3 поддерживает только оси X/Z.
			# Поэтому непрерывный угол веера квантуется до 90 градусов.
			var raw_angle := base_angle + angle_offset
			var snapped_angle := (
				roundf(raw_angle / cardinal_step) * cardinal_step
			)

			var direction := Vector2.from_angle(
				snapped_angle
			).normalized()

			if has_parent:
				var forward_direction := Vector2.from_angle(
					base_angle
				).normalized()

				# Не позволяем дочернему пространству оказаться
				# за родителем. Если округление направило ветвь назад,
				# переносим её на соответствующую боковую ось.
				if direction.dot(forward_direction) < -0.01:
					var side_sign := signf(angle_offset)

					if absf(side_sign) < 0.01:
						side_sign = 1.0

					direction = forward_direction.rotated(
						PI * 0.5 * side_sign
					)

			var current_size: Vector2 = room_sizes[current]
			var neighbor_size: Vector2 = room_sizes[neighbor]

			var distance := (
				_projected_extent(current_size, direction)
				+ _projected_extent(neighbor_size, direction)
			)

			var geometry_mode := str(
				transition_demands[tid].get(
					"geometry_mode",
					"connector"
				)
			)

			var preferred_gap := float(
				transition_demands[tid].get(
					"preferred_connector_length_m",
					3.0
				)
			)

			var minimum_gap := float(
				transition_demands[tid].get(
					"min_connector_length_m",
					2.0
				)
			)

			var gap := (
				0.15
				if geometry_mode == "shared_wall"
				else maxf(minimum_gap, preferred_gap) + 1.4
			)

			positions[neighbor] = (
				positions[current] + direction * (distance + gap)
			)

			parent[neighbor] = current
			queue.append(neighbor)

	# Вертикальные группы сохраняют общую X/Z-позицию.
	for group_id: String in _unique_values(group_by_space):
		var members := _group_members(group_by_space, group_id)

		if members.size() <= 1:
			continue

		var average := Vector2.ZERO

		for member: String in members:
			average += positions.get(member, Vector2.ZERO)

		average /= float(members.size())

		for member: String in members:
			positions[member] = average

	return positions



static func _relax_positions(
	design: LevelDesignModel,
	transition_demands: Dictionary,
	adjacency: Dictionary,
	room_sizes: Dictionary,
	floor_by_space: Dictionary,
	vertical_groups: Dictionary,
	positions: Dictionary,
	start_id: String,
	seed: int,
	portal_constraints: Dictionary
) -> void:
	var space_ids: Array = positions.keys()
	var initial_positions_for_relax: Dictionary = positions.duplicate(true)
	space_ids.sort()
	var transition_ids: Array = design.transitions.keys()
	transition_ids.sort()
	var group_by_space: Dictionary = vertical_groups.group_by_space
	var anchor_group := str(group_by_space.get(start_id, start_id))
	var group_members: Dictionary = {}
	for sid: String in space_ids:
		var gid := str(group_by_space.get(sid, sid))
		if not group_members.has(gid):
			group_members[gid] = []
		group_members[gid].append(sid)

	for iteration in range(SOLVER_ITERATIONS):
		var forces: Dictionary = {}
		for sid: String in space_ids:
			forces[sid] = Vector2.ZERO

		# Graph springs maintain useful corridor lengths and align portal axes.
		for tid_value: Variant in transition_ids:
			var tid := str(tid_value)
			var td: Dictionary = transition_demands[tid]
			if bool(td.get("vertical", false)):
				continue
			var tr: Dictionary = design.transitions[tid]
			var a := str(tr.get("from_space_id", ""))
			var b := str(tr.get("to_space_id", ""))
			var delta: Vector2 = positions[b] - positions[a]
			var portal_key := _space_pair_key(a, b)
			var portal_constraint: Dictionary = portal_constraints.get(portal_key, {})
			var axis_x := bool(portal_constraint.get(
				"axis_x",
				absf(delta.x) >= absf(delta.y)
			))
			var preferred_gap := float(td.get("preferred_connector_length_m", 3.0))
			var minimum_gap := float(td.get("min_connector_length_m", 2.0))
			var geometry_mode := str(td.get("geometry_mode", "connector"))
			# A shared-wall portal requires coincident world-space port points in
			# the legacy layout contract. A slight 2 cm envelope overlap allows the
			# overlap resolver to leave a small, validator-safe contact tolerance.
			var gap_target := -0.02 if geometry_mode == "shared_wall" else maxf(minimum_gap, preferred_gap) + 0.55
			var target_axis = room_sizes[a].x * 0.5 + room_sizes[b].x * 0.5 + gap_target if axis_x else room_sizes[a].y * 0.5 + room_sizes[b].y * 0.5 + gap_target
			var axis_delta := delta.x if axis_x else delta.y
			# During relaxation the side is intentionally not locked. The
			# spring follows the current geometric ordering; the final side is
			# captured only after the embedding has settled.
			var sign_axis := signf(axis_delta)
			if absf(sign_axis) < 0.01:
				sign_axis = 1.0 if a < b else -1.0
			var distance_error = absf(axis_delta) - target_axis
			var axis_force := sign_axis * clampf(distance_error * 0.035, -0.75, 0.75)
			var tangent_delta := delta.y if axis_x else delta.x
			var required_port_width := maxf(float(td.get("min_width_m", 1.2)), float(td.get("preferred_width_m", 2.0)))
			var tangent_limit = (room_sizes[a].y + room_sizes[b].y) * 0.5 - required_port_width - 0.40 if axis_x else (room_sizes[a].x + room_sizes[b].x) * 0.5 - required_port_width - 0.40
			var tangent_force := 0.0
			if absf(tangent_delta) > maxf(0.0, tangent_limit):
				# Keep diagonal offsets whenever the wall overlap can still host the
				# required portal. Pull only when the actual overlap is insufficient.
				tangent_force = signf(tangent_delta) * minf(0.9, (absf(tangent_delta) - maxf(0.0, tangent_limit)) * 0.10)
			var force := Vector2(axis_force, tangent_force) if axis_x else Vector2(tangent_force, axis_force)
			var spring_force_a: Vector2 = forces[a]
			var spring_force_b: Vector2 = forces[b]
			spring_force_a += force
			spring_force_b -= force
			forces[a] = spring_force_a
			forces[b] = spring_force_b

		# Room envelopes repel one another on the same floor.
		for i in range(space_ids.size()):
			var a := str(space_ids[i])
			for j in range(i + 1, space_ids.size()):
				var b := str(space_ids[j])
				if int(floor_by_space[a]) != int(floor_by_space[b]):
					continue
				var delta: Vector2 = positions[b] - positions[a]
				var clearance := _pair_clearance(design, transition_demands, a, b)
				var overlap_x = (room_sizes[a].x + room_sizes[b].x) * 0.5 + clearance - absf(delta.x)
				var overlap_y = (room_sizes[a].y + room_sizes[b].y) * 0.5 + clearance - absf(delta.y)
				if overlap_x > 0.0 and overlap_y > 0.0:
					if overlap_x < overlap_y:
						var sx := signf(delta.x)
						if absf(sx) < 0.01: sx = 1.0 if int((a + b).hash()) % 2 == 0 else -1.0
						var push_x := sx * minf(1.0, overlap_x * 0.16)
						var repel_force_a_x: Vector2 = forces[a]
						var repel_force_b_x: Vector2 = forces[b]
						repel_force_a_x.x -= push_x
						repel_force_b_x.x += push_x
						forces[a] = repel_force_a_x
						forces[b] = repel_force_b_x
					else:
						var sy := signf(delta.y)
						if absf(sy) < 0.01: sy = 1.0 if int((a + b).hash()) % 2 == 0 else -1.0
						var push_y := sy * minf(1.0, overlap_y * 0.16)
						var repel_force_a_y: Vector2 = forces[a]
						var repel_force_b_y: Vector2 = forces[b]
						repel_force_a_y.y -= push_y
						repel_force_b_y.y += push_y
						forces[a] = repel_force_a_y
						forces[b] = repel_force_b_y

		# Keep unrelated rooms out of the direct corridor envelopes. This is the
		# force that the old solver lacked: a connection is planned as usable
		# negative space, not merely as a line between two room centers.
		for tid_value: Variant in transition_ids:
			var tid := str(tid_value)
			if bool(transition_demands[tid].get("vertical", false)):
				continue
			var tr: Dictionary = design.transitions[tid]
			var a := str(tr.get("from_space_id", ""))
			var b := str(tr.get("to_space_id", ""))
			var delta: Vector2 = positions[b] - positions[a]
			var portal_key := _space_pair_key(a, b)
			var portal_constraint: Dictionary = portal_constraints.get(portal_key, {})
			var axis_x := bool(portal_constraint.get(
				"axis_x",
				absf(delta.x) >= absf(delta.y)
			))
			var port_width := maxf(float(transition_demands[tid].get("min_width_m", 1.2)), float(transition_demands[tid].get("preferred_width_m", 2.0)))
			var segment_start: Vector2
			var segment_end: Vector2
			if axis_x:
				var overlap_min_z := maxf(positions[a].y - room_sizes[a].y * 0.5, positions[b].y - room_sizes[b].y * 0.5) + port_width * 0.5 + 0.18
				var overlap_max_z := minf(positions[a].y + room_sizes[a].y * 0.5, positions[b].y + room_sizes[b].y * 0.5) - port_width * 0.5 - 0.18
				if overlap_max_z <= overlap_min_z:
					continue
				var portal_z := clampf((positions[a].y + positions[b].y) * 0.5, overlap_min_z, overlap_max_z)
				var corridor_normal_sign := signf(delta.x)
				if absf(corridor_normal_sign) < 0.01:
					corridor_normal_sign = 1.0 if a < b else -1.0
				if corridor_normal_sign >= 0.0:
					segment_start = Vector2(positions[a].x + room_sizes[a].x * 0.5, portal_z)
					segment_end = Vector2(positions[b].x - room_sizes[b].x * 0.5, portal_z)
				else:
					segment_start = Vector2(positions[a].x - room_sizes[a].x * 0.5, portal_z)
					segment_end = Vector2(positions[b].x + room_sizes[b].x * 0.5, portal_z)
			else:
				var overlap_min_x := maxf(positions[a].x - room_sizes[a].x * 0.5, positions[b].x - room_sizes[b].x * 0.5) + port_width * 0.5 + 0.18
				var overlap_max_x := minf(positions[a].x + room_sizes[a].x * 0.5, positions[b].x + room_sizes[b].x * 0.5) - port_width * 0.5 - 0.18
				if overlap_max_x <= overlap_min_x:
					continue
				var portal_x := clampf((positions[a].x + positions[b].x) * 0.5, overlap_min_x, overlap_max_x)
				var corridor_normal_sign := signf(delta.y)
				if absf(corridor_normal_sign) < 0.01:
					corridor_normal_sign = 1.0 if a < b else -1.0
				if corridor_normal_sign >= 0.0:
					segment_start = Vector2(portal_x, positions[a].y + room_sizes[a].y * 0.5)
					segment_end = Vector2(portal_x, positions[b].y - room_sizes[b].y * 0.5)
				else:
					segment_start = Vector2(portal_x, positions[a].y - room_sizes[a].y * 0.5)
					segment_end = Vector2(portal_x, positions[b].y + room_sizes[b].y * 0.5)
			var segment := segment_end - segment_start
			var segment_length_sq := segment.length_squared()
			if segment_length_sq < 0.01:
				continue
			var direction := segment.normalized()
			var corridor_radius := port_width * 0.5 + 0.75
			for other: String in space_ids:
				if other in [a, b] or int(floor_by_space[other]) != int(floor_by_space[a]):
					continue
				var t := clampf((positions[other] - segment_start).dot(segment) / segment_length_sq, 0.0, 1.0)
				if t <= 0.12 or t >= 0.88:
					continue
				var nearest := segment_start + segment * t
				var offset: Vector2 = positions[other] - nearest
				var desired := corridor_radius + minf(room_sizes[other].x, room_sizes[other].y) * 0.5
				var distance := offset.length()
				if distance < desired:
					var away := offset.normalized()
					if away.length() < 0.01:
						away = Vector2(-direction.y, direction.x)
					var obstacle_force: Vector2 = forces[other]
					obstacle_force += away * minf(1.1, (desired - distance) * 0.10)
					forces[other] = obstacle_force

		# Apply forces to vertical groups so linked stair spaces keep their
		# shared X/Z footprint. The mission start remains a fixed anchor.
		for group_id: String in group_members:
			if group_id == anchor_group:
				continue
			var members: Array = group_members[group_id]
			var group_force := Vector2.ZERO
			for member_value: Variant in members:
				group_force += forces[str(member_value)]
			group_force /= maxf(1.0, float(members.size()))
			group_force = group_force.limit_length(1.15)
			var current_position: Vector2 = positions[str(members[0])]
			var next_position := current_position + group_force
			for member_value: Variant in members:
				positions[str(member_value)] = next_position

		# Stop the force relaxation if the embedding is escaping its initial
		# spatial scale. The collision solver gets a bounded candidate instead
		# of spending hundreds of iterations on a divergent layout.
		var displacement_limit := 40.0
		var displacement_sum := 0.0
		for sid: String in space_ids:
			displacement_sum += maxf(
				room_sizes[sid].x,
				room_sizes[sid].y
			)
		displacement_limit = maxf(
			displacement_limit,
			displacement_sum * 2.5
		)
		var max_displacement := 0.0
		for sid: String in space_ids:
			max_displacement = maxf(
				max_displacement,
				positions[sid].distance_to(initial_positions_for_relax[sid])
			)
		if max_displacement > displacement_limit:
			break


static func _resolve_room_overlaps(
	design: LevelDesignModel,
	transition_demands: Dictionary,
	room_sizes: Dictionary,
	floor_by_space: Dictionary,
	vertical_groups: Dictionary,
	positions: Dictionary,
	start_id: String,
	portal_constraints: Dictionary
) -> Dictionary:
	const MAX_ITERATIONS := 600
	const DAMPING := 0.9
	const CONTACT_MARGIN := 0.025
	const SOLVER_EPSILON := 0.001
	const VALIDATION_EPSILON := 0.02

	var space_ids: Array = positions.keys()
	space_ids.sort()

	var initial_positions: Dictionary = positions.duplicate(true)
	var group_by_space: Dictionary = vertical_groups.group_by_space
	var group_members: Dictionary = {}

	for sid: String in space_ids:
		var gid := str(group_by_space.get(sid, sid))
		if not group_members.has(gid):
			group_members[gid] = []
		group_members[gid].append(sid)

	var anchor_group := str(group_by_space.get(start_id, start_id))

	# Портальные оси выбраны до relaxation, стороны зафиксированы после него.
	# На collision stage обе величины остаются неизменными.
	var portal_pair_count := portal_constraints.size()

	var corrections := 0
	var iterations_used := 0
	var total_group_displacement := 0.0
	var termination_reason := "iteration_limit"

	var peak_constraint_violation := 0.0
	var peak_violation_pair := ""
	var previous_residual := INF
	var stagnant_iterations := 0
	var diverging_iterations := 0
	var best_residual := INF

	for iteration in range(MAX_ITERATIONS):
		iterations_used = iteration + 1

		var applied_any := false

		for i in range(space_ids.size()):
			var a := str(space_ids[i])

			for j in range(i + 1, space_ids.size()):
				var b := str(space_ids[j])

				if int(floor_by_space[a]) != int(floor_by_space[b]):
					continue

				var group_a := str(group_by_space.get(a, a))
				var group_b := str(group_by_space.get(b, b))

				var position_a: Vector2 = positions[a]
				var position_b: Vector2 = positions[b]
				var delta := position_b - position_a

				var size_a: Vector2 = room_sizes[a]
				var size_b: Vector2 = room_sizes[b]

				var clearance := _pair_clearance(
					design,
					transition_demands,
					a,
					b
				)

				var half_x := (size_a.x + size_b.x) * 0.5
				var half_y := (size_a.y + size_b.y) * 0.5

				var overlap_x := half_x + clearance - absf(delta.x)
				var overlap_y := half_y + clearance - absf(delta.y)

				var pair_key := a + "::" + b
				var required_portal := _pair_portal_requirement(
					design,
					transition_demands,
					a,
					b
				)

				var relative_correction := Vector2.ZERO
				var violation := 0.0

				if required_portal > 0.0:
					# Ось берётся из зафиксированной таблицы.
					var portal_constraint: Dictionary = portal_constraints.get(
						pair_key,
						{}
					)
					var portal_axis_x := bool(
						portal_constraint.get("axis_x", true)
					)

					var tangent_extent := half_y if portal_axis_x else half_x
					var tangent_delta := delta.y if portal_axis_x else delta.x

					var maximum_tangent_offset := (
						tangent_extent - required_portal
					)

					if maximum_tangent_offset < -VALIDATION_EPSILON:
						return {
							"valid": false,
							"reason": "Пространства %s и %s физически не могут обеспечить ширину портала %.2f м." % [
								a,
								b,
								required_portal
							],
							"corrections": corrections,
							"diagnostics": {
								"solver": "gauss_seidel_post_relax_locked_portal_sides",
								"iterations": iterations_used,
								"termination_reason": "portal_impossible",
								"failed_pair": pair_key,
								"required_portal": required_portal,
								"portal_axis_x": portal_axis_x
							}
						}

					var tangent_excess := absf(tangent_delta) - maxf(
						0.0,
						maximum_tangent_offset
					)

					if tangent_excess > SOLVER_EPSILON:
						var tangent_sign := signf(tangent_delta)

						if absf(tangent_sign) < SOLVER_EPSILON:
							tangent_sign = 1.0 if posmod(
								(a + b).hash(),
								2
							) == 0 else -1.0

						var tangent_push := -tangent_sign * (
							tangent_excess + CONTACT_MARGIN
						)

						if portal_axis_x:
							relative_correction.y += tangent_push
						else:
							relative_correction.x += tangent_push

						violation = maxf(violation, tangent_excess)

					var normal_delta := delta.x if portal_axis_x else delta.y
					var normal_extent := half_x if portal_axis_x else half_y
					var normal_sign := float(
						portal_constraint.get("normal_sign", 1.0)
					)
					# The portal side is directional. abs(normal_delta) is wrong here:
					# it considers a pair valid even after the rooms cross and end up
					# on the opposite sides of the locked portal plane.
					var signed_normal_distance := normal_delta * normal_sign
					var normal_penetration := (
						normal_extent + clearance - signed_normal_distance
					)

					if normal_penetration > SOLVER_EPSILON:
						var normal_push := normal_sign * (
							normal_penetration + CONTACT_MARGIN
						)

						if portal_axis_x:
							relative_correction.x += normal_push
						else:
							relative_correction.y += normal_push

						violation = maxf(
							violation,
							normal_penetration
						)

				elif overlap_x > SOLVER_EPSILON and overlap_y > SOLVER_EPSILON:
					# Несвязанные пространства раздвигаются
					# по оси наименьшего проникновения.
					if overlap_x <= overlap_y:
						var sx := signf(delta.x)

						if absf(sx) < SOLVER_EPSILON:
							sx = 1.0 if posmod(
								(a + b).hash(),
								2
							) == 0 else -1.0

						relative_correction.x = sx * (
							overlap_x + CONTACT_MARGIN
						)
						violation = overlap_x
					else:
						var sy := signf(delta.y)

						if absf(sy) < SOLVER_EPSILON:
							sy = 1.0 if posmod(
								(a + b).hash(),
								2
							) == 0 else -1.0

						relative_correction.y = sy * (
							overlap_y + CONTACT_MARGIN
						)
						violation = overlap_y

				if relative_correction.length_squared() <= (
					SOLVER_EPSILON * SOLVER_EPSILON
				):
					continue

				if group_a == group_b:
					return {
						"valid": false,
						"reason": "Невозможно разрешить пространственное ограничение внутри одной вертикальной группы: %s / %s." % [
							a,
							b
						],
						"corrections": corrections,
						"diagnostics": {
							"solver": "gauss_seidel_post_relax_locked_portal_sides",
							"iterations": iterations_used,
							"termination_reason": "constraint_inside_vertical_group",
							"failed_pair": pair_key,
							"overlap_x": overlap_x,
							"overlap_y": overlap_y
						}
					}

				var movable_a := group_a != anchor_group
				var movable_b := group_b != anchor_group

				if not movable_a and not movable_b:
					return {
						"valid": false,
						"reason": "Невозможно разрешить ограничение между закреплёнными группами %s и %s." % [
							a,
							b
						],
						"corrections": corrections,
						"diagnostics": {
							"solver": "gauss_seidel_post_relax_locked_portal_sides",
							"iterations": iterations_used,
							"termination_reason": "both_groups_anchored",
							"failed_pair": pair_key
						}
					}

				if movable_a and movable_b:
					var offset_a := -relative_correction * 0.5 * DAMPING
					var offset_b := relative_correction * 0.5 * DAMPING

					_apply_group_offset(
						group_members[group_a],
						positions,
						offset_a
					)
					_apply_group_offset(
						group_members[group_b],
						positions,
						offset_b
					)

					total_group_displacement += (
						offset_a.length() + offset_b.length()
					)

				elif movable_a:
					var offset_a := -relative_correction * DAMPING

					_apply_group_offset(
						group_members[group_a],
						positions,
						offset_a
					)

					total_group_displacement += offset_a.length()

				else:
					var offset_b := relative_correction * DAMPING

					_apply_group_offset(
						group_members[group_b],
						positions,
						offset_b
					)

					total_group_displacement += offset_b.length()

				applied_any = true
				corrections += 1

				if violation > peak_constraint_violation:
					peak_constraint_violation = violation
					peak_violation_pair = pair_key

		if not applied_any:
			termination_reason = "converged"
			break

		var residual_result := _measure_collision_residual(
			design,
			transition_demands,
			room_sizes,
			floor_by_space,
			positions,
			portal_constraints
		)
		var current_residual := float(residual_result.get("residual", 0.0))
		best_residual = minf(best_residual, current_residual)
		if previous_residual < INF:
			if current_residual < previous_residual - 0.001:
				stagnant_iterations = 0
			else:
				stagnant_iterations += 1
			if current_residual > previous_residual + 0.02:
				diverging_iterations += 1
			else:
				diverging_iterations = 0
		previous_residual = current_residual

		if current_residual <= VALIDATION_EPSILON:
			termination_reason = "residual_converged"
			break

		if diverging_iterations >= 12 or stagnant_iterations >= 32:
			termination_reason = (
				"residual_divergence"
				if diverging_iterations >= 12
				else "residual_stagnation"
			)
			return {
				"valid": false,
				"reason": "Collision solver остановлен: остаточное нарушение %.3f м, пара %s, причина %s." % [
					current_residual,
					str(residual_result.get("pair", "unknown")),
					termination_reason
				],
				"corrections": corrections,
				"diagnostics": {
					"solver": "gauss_seidel_post_relax_locked_portal_sides",
					"iterations": iterations_used,
					"termination_reason": termination_reason,
					"current_residual": current_residual,
					"best_residual": best_residual,
					"residual_pair": str(residual_result.get("pair", "unknown")),
					"stagnant_iterations": stagnant_iterations,
					"diverging_iterations": diverging_iterations,
					"total_group_displacement": total_group_displacement,
					"portal_pair_count": portal_pair_count
				}
			}

		# Guard against a constraint cycle that keeps pushing the graph away
		# from its initial embedding. More iterations cannot repair divergence.
		var displacement_limit := 40.0
		var displacement_scale := 0.0
		for sid: String in space_ids:
			displacement_scale += maxf(
				room_sizes[sid].x,
				room_sizes[sid].y
			)
		displacement_limit = maxf(
			displacement_limit,
			displacement_scale * 2.5
		)
		var max_candidate_displacement := 0.0
		var max_displacement_space := ""
		for sid: String in space_ids:
			var displacement = positions[sid].distance_to(initial_positions[sid])
			if displacement > max_candidate_displacement:
				max_candidate_displacement = displacement
				max_displacement_space = sid

		if max_candidate_displacement > displacement_limit:
			return {
				"valid": false,
				"reason": "Решатель ограничений расходится: пространство %s сместилось на %.2f м (предел %.2f м)." % [
					max_displacement_space,
					max_candidate_displacement,
					displacement_limit
				],
				"corrections": corrections,
				"diagnostics": {
					"solver": "gauss_seidel_post_relax_locked_portal_sides",
					"iterations": iterations_used,
					"termination_reason": "displacement_divergence",
					"maximum_space_displacement": max_candidate_displacement,
					"maximum_displacement_space": max_displacement_space,
					"displacement_limit": displacement_limit,
					"total_group_displacement": total_group_displacement,
					"portal_pair_count": portal_pair_count
				}
			}

	# Финальная проверка физических пересечений.
	var final_max_overlap := 0.0
	var final_max_overlap_pair := ""

	for i in range(space_ids.size()):
		var a := str(space_ids[i])

		for j in range(i + 1, space_ids.size()):
			var b := str(space_ids[j])

			if int(floor_by_space[a]) != int(floor_by_space[b]):
				continue

			var delta: Vector2 = positions[b] - positions[a]

			var clearance := _pair_clearance(
				design,
				transition_demands,
				a,
				b
			)

			var overlap_x = (
				(room_sizes[a].x + room_sizes[b].x) * 0.5
				+ clearance
				- absf(delta.x)
			)

			var overlap_y = (
				(room_sizes[a].y + room_sizes[b].y) * 0.5
				+ clearance
				- absf(delta.y)
			)

			var pair_overlap := minf(overlap_x, overlap_y)

			if overlap_x > VALIDATION_EPSILON and overlap_y > VALIDATION_EPSILON:
				if pair_overlap > final_max_overlap:
					final_max_overlap = pair_overlap
					final_max_overlap_pair = a + " / " + b

				return {
					"valid": false,
					"reason": "После разрешения коллизий пересекаются пространства %s и %s: penetration X=%.3f, Z=%.3f." % [
						a,
						b,
						overlap_x,
						overlap_y
					],
					"corrections": corrections,
					"diagnostics": {
						"solver": "gauss_seidel_post_relax_locked_portal_sides",
						"iterations": iterations_used,
						"termination_reason": "unresolved_room_overlap",
						"failed_pair": a + " / " + b,
						"overlap_x": overlap_x,
						"overlap_y": overlap_y,
						"final_max_overlap": pair_overlap,
						"peak_constraint_violation": peak_constraint_violation,
						"peak_violation_pair": peak_violation_pair,
						"total_group_displacement": total_group_displacement,
						"portal_pair_count": portal_pair_count
					}
				}

	# Финальная проверка ширины порталов по тем же зафиксированным осям.
	var max_portal_deficit := 0.0
	var max_portal_pair := ""

	for i in range(space_ids.size()):
		var a := str(space_ids[i])

		for j in range(i + 1, space_ids.size()):
			var b := str(space_ids[j])

			if int(floor_by_space[a]) != int(floor_by_space[b]):
				continue

			var required := _pair_portal_requirement(
				design,
				transition_demands,
				a,
				b
			)

			if required <= 0.0:
				continue

			var pair_key := a + "::" + b
			var portal_constraint: Dictionary = portal_constraints.get(
				pair_key,
				{}
			)
			var portal_axis_x := bool(
				portal_constraint.get("axis_x", true)
			)

			var delta: Vector2 = positions[b] - positions[a]
			var normal_delta := delta.x if portal_axis_x else delta.y
			var normal_extent = (
				(room_sizes[a].x + room_sizes[b].x) * 0.5
				if portal_axis_x
				else (room_sizes[a].y + room_sizes[b].y) * 0.5
			)
			var locked_normal_sign := float(
				portal_constraint.get("normal_sign", 1.0)
			)
			var signed_normal_distance := normal_delta * locked_normal_sign
			var normal_deficit = normal_extent + _pair_clearance(
				design,
				transition_demands,
				a,
				b
			) - signed_normal_distance
			if normal_deficit > VALIDATION_EPSILON:
				return {
					"valid": false,
					"reason": "Нарушена зафиксированная сторона портала между %s и %s: отклонение %.3f м." % [
						a,
						b,
						normal_deficit
					],
					"corrections": corrections,
					"diagnostics": {
						"solver": "gauss_seidel_post_relax_locked_portal_sides",
						"iterations": iterations_used,
						"termination_reason": "unresolved_portal_side",
						"failed_pair": a + " / " + b,
						"normal_deficit": normal_deficit,
						"normal_sign": locked_normal_sign,
						"portal_axis_x": portal_axis_x
					}
				}

			var tangent_overlap = (
				(room_sizes[a].y + room_sizes[b].y) * 0.5 - absf(delta.y)
				if portal_axis_x
				else (room_sizes[a].x + room_sizes[b].x) * 0.5 - absf(delta.x)
			)

			var deficit = required - tangent_overlap

			if deficit > VALIDATION_EPSILON:
				max_portal_deficit = deficit
				max_portal_pair = a + " / " + b

				return {
					"valid": false,
					"reason": "Недостаточная ширина портала между %s и %s: %.3f м, требуется %.3f м." % [
						a,
						b,
						tangent_overlap,
						required
					],
					"corrections": corrections,
					"diagnostics": {
						"solver": "gauss_seidel_post_relax_locked_portal_sides",
						"iterations": iterations_used,
						"termination_reason": "unresolved_portal_width",
						"failed_pair": max_portal_pair,
						"portal_overlap": tangent_overlap,
						"portal_required": required,
						"portal_deficit": deficit,
						"portal_axis_x": portal_axis_x,
						"total_group_displacement": total_group_displacement
					}
				}

	var maximum_space_displacement := 0.0
	var maximum_displacement_space := ""

	for sid: String in space_ids:
		var initial_position: Vector2 = initial_positions[sid]
		var final_position: Vector2 = positions[sid]
		var displacement := initial_position.distance_to(final_position)

		if displacement > maximum_space_displacement:
			maximum_space_displacement = displacement
			maximum_displacement_space = sid

	var final_diagnostics := {
		"solver": "gauss_seidel_post_relax_locked_portal_sides",
		"iterations": iterations_used,
		"termination_reason": termination_reason,
		"corrections": corrections,
		"peak_constraint_violation": peak_constraint_violation,
		"peak_violation_pair": peak_violation_pair,
		"max_portal_deficit": max_portal_deficit,
		"max_portal_pair": max_portal_pair,
		"total_group_displacement": total_group_displacement,
		"maximum_space_displacement": maximum_space_displacement,
		"maximum_displacement_space": maximum_displacement_space,
		"portal_pair_count": portal_pair_count,
		"vertical_group_count": group_members.size(),
		"anchor_group": anchor_group
	}

	return {
		"valid": true,
		"corrections": corrections,
		"diagnostics": final_diagnostics
	}


static func _space_pair_key(a: String, b: String) -> String:
	return a + "::" + b if a < b else b + "::" + a


static func _build_locked_portal_constraints(
	design: LevelDesignModel,
	transition_demands: Dictionary,
	room_sizes: Dictionary,
	floor_by_space: Dictionary,
	positions: Dictionary
) -> Dictionary:
	var constraints: Dictionary = {}
	var space_ids: Array = positions.keys()
	space_ids.sort()

	for i in range(space_ids.size()):
		var a := str(space_ids[i])

		for j in range(i + 1, space_ids.size()):
			var b := str(space_ids[j])

			if int(floor_by_space[a]) != int(floor_by_space[b]):
				continue

			var required_portal := _pair_portal_requirement(
				design,
				transition_demands,
				a,
				b
			)

			if required_portal <= 0.0:
				continue

			var initial_delta: Vector2 = positions[b] - positions[a]
			var axis_x := _portal_axis_x_for_pair(
				initial_delta,
				room_sizes[a],
				room_sizes[b],
				required_portal
			)
			constraints[_space_pair_key(a, b)] = {
				"space_a": a,
				"space_b": b,
				"axis_x": axis_x,
				"required_portal": required_portal
			}

	return constraints


static func _lock_portal_sides_after_relaxation(
	axis_constraints: Dictionary,
	positions: Dictionary
) -> Dictionary:
	var locked_constraints: Dictionary = {}
	var pair_keys: Array = axis_constraints.keys()
	pair_keys.sort()

	for pair_key_value: Variant in pair_keys:
		var pair_key := str(pair_key_value)
		var constraint: Dictionary = axis_constraints[pair_key]
		var a := str(constraint.get("space_a", ""))
		var b := str(constraint.get("space_b", ""))
		if not positions.has(a) or not positions.has(b):
			continue

		var axis_x := bool(constraint.get("axis_x", true))
		var delta: Vector2 = positions[b] - positions[a]
		var normal_delta := delta.x if axis_x else delta.y
		var normal_sign := signf(normal_delta)
		if absf(normal_sign) < 0.001:
			normal_sign = 1.0

		var locked_constraint := constraint.duplicate(true)
		locked_constraint["normal_sign"] = normal_sign
		locked_constraints[pair_key] = locked_constraint

	return locked_constraints


static func _measure_collision_residual(
	design: LevelDesignModel,
	transition_demands: Dictionary,
	room_sizes: Dictionary,
	floor_by_space: Dictionary,
	positions: Dictionary,
	portal_constraints: Dictionary
) -> Dictionary:
	var space_ids: Array = positions.keys()
	space_ids.sort()
	var maximum_residual := 0.0
	var maximum_pair := ""

	for i in range(space_ids.size()):
		var a := str(space_ids[i])
		for j in range(i + 1, space_ids.size()):
			var b := str(space_ids[j])
			if int(floor_by_space[a]) != int(floor_by_space[b]):
				continue

			var delta: Vector2 = positions[b] - positions[a]
			var half_x = (room_sizes[a].x + room_sizes[b].x) * 0.5
			var half_y = (room_sizes[a].y + room_sizes[b].y) * 0.5
			var clearance := _pair_clearance(design, transition_demands, a, b)
			var required_portal := _pair_portal_requirement(
				design, transition_demands, a, b
			)
			var pair_residual := 0.0

			if required_portal > 0.0:
				var pair_key := _space_pair_key(a, b)
				var constraint: Dictionary = portal_constraints.get(pair_key, {})
				var axis_x := bool(constraint.get("axis_x", true))
				var tangent_extent = half_y if axis_x else half_x
				var tangent_delta := delta.y if axis_x else delta.x
				var normal_extent = half_x if axis_x else half_y
				var normal_delta := delta.x if axis_x else delta.y
				var normal_sign := float(constraint.get("normal_sign", 1.0))
				var tangent_excess := absf(tangent_delta) - maxf(0.0, tangent_extent - required_portal)
				# Match the collision solver's directional portal-side constraint.
				var signed_normal_distance := normal_delta * normal_sign
				var normal_penetration = normal_extent + clearance - signed_normal_distance
				pair_residual = maxf(maxf(tangent_excess, 0.0), maxf(normal_penetration, 0.0))
			else:
				var overlap_x = half_x + clearance - absf(delta.x)
				var overlap_y = half_y + clearance - absf(delta.y)
				if overlap_x > 0.0 and overlap_y > 0.0:
					pair_residual = minf(overlap_x, overlap_y)

			if pair_residual > maximum_residual:
				maximum_residual = pair_residual
				maximum_pair = a + " / " + b

	return {"residual": maximum_residual, "pair": maximum_pair}


static func _portal_axis_x_for_pair(
	delta: Vector2,
	size_a: Vector2,
	size_b: Vector2,
	required_portal: float
) -> bool:
	var half_x := (size_a.x + size_b.x) * 0.5
	var half_y := (size_a.y + size_b.y) * 0.5

	# Если переход проходит через восточную/западную стену,
	# ширина портала определяется перекрытием по Z.
	var x_tangent_overlap := half_y - absf(delta.y)
	var x_normal_gap := absf(delta.x) - half_x

	# Если переход проходит через северную/южную стену,
	# ширина портала определяется перекрытием по X.
	var y_tangent_overlap := half_x - absf(delta.x)
	var y_normal_gap := absf(delta.y) - half_y

	var x_feasible := (
		x_tangent_overlap >= required_portal - 0.02
		and x_normal_gap >= -0.08
	)

	var y_feasible := (
		y_tangent_overlap >= required_portal - 0.02
		and y_normal_gap >= -0.08
	)

	if x_feasible and y_feasible:
		# Если допустимы обе ориентации, выбираем более короткий зазор.
		return x_normal_gap <= y_normal_gap

	if x_feasible:
		return true

	if y_feasible:
		return false

	# Пока ни одна ориентация невалидна, выбираем ту,
	# которая ближе к требуемой ширине портала.
	return x_tangent_overlap >= y_tangent_overlap


static func _pair_portal_requirement(
	design: LevelDesignModel,
	transition_demands: Dictionary,
	a: String,
	b: String
) -> float:
	var required := 0.0

	for tid_value: Variant in design.transitions.keys():
		var tid := str(tid_value)
		var transition: Dictionary = design.transitions[tid]

		var from_id := str(transition.get("from_space_id", ""))
		var to_id := str(transition.get("to_space_id", ""))

		var endpoints_match := (
			(from_id == a and to_id == b)
			or (from_id == b and to_id == a)
		)

		if not endpoints_match:
			continue

		var demand: Dictionary = transition_demands.get(tid, {})

		if bool(demand.get("vertical", false)):
			continue

		var width := _transition_width(demand)

		if width <= 0.0:
			continue

		# 0.18 м с каждой стороны портала.
		required = maxf(required, width + 0.36)

	return required



static func _build_layout(
	design: LevelDesignModel,
	demands: Dictionary,
	transition_demands: Dictionary,
	room_sizes: Dictionary,
	floor_by_space: Dictionary,
	positions: Dictionary,
	start_id: String,
	floor_height: float
) -> Dictionary:
	var layout := {
		"schema_version": SCHEMA_VERSION,
		"start_space_id": start_id,
		"wall_height": WALL_HEIGHT_DEFAULT,
		"wall_thickness": WALL_THICKNESS,
		"floor_thickness": FLOOR_THICKNESS,
		"wall_height_by_space": {},
		"spaces": [],
		"transitions": [],
		"connectors": [],
		"vertical_transitions": [],
		"floor_openings": [],
		"player_spawn": [],
		"landmark_positions": {},
		"anchor_positions": {},
		"direct_corridor_conflicts": [],
		"embedding_method": "continuous_force_layout"
	}
	var ids: Array = positions.keys()
	ids.sort()
	for sid_value: Variant in ids:
		var sid := str(sid_value)
		var center: Vector2 = positions[sid]
		var floor_y := float(floor_by_space[sid]) * floor_height
		var size: Vector2 = room_sizes[sid]
		layout.spaces.append({
			"space_id": sid,
			"center": [center.x, floor_y, center.y],
			"size": [size.x, size.y]
		})
		layout.wall_height_by_space[sid] = maxf(WALL_HEIGHT_DEFAULT, float(demands.get(sid, {}).get("clear_height_m", WALL_HEIGHT_DEFAULT)))
	return layout



static func _build_horizontal_transitions(
	design: LevelDesignModel,
	transition_demands: Dictionary,
	room_sizes: Dictionary,
	floor_by_space: Dictionary,
	positions: Dictionary,
	floor_height: float,
	layout: Dictionary
) -> Dictionary:
	var reservation: Dictionary = {}
	var corridor_rects: Array[Dictionary] = []
	var transition_ids: Array[String] = []
	var candidate_map: Dictionary = {}

	# Собираем все горизонтальные переходы и заранее строим
	# полный список геометрически допустимых вариантов порталов.
	for tid_value: Variant in design.transitions.keys():
		var tid := str(tid_value)
		var tr: Dictionary = design.transitions[tid]
		var td: Dictionary = transition_demands[tid]

		if bool(td.get("vertical", false)):
			continue

		var from_id := str(tr.get("from_space_id", ""))
		var to_id := str(tr.get("to_space_id", ""))

		if not positions.has(from_id) or not positions.has(to_id):
			return {
				"valid": false,
				"reason": "Transition %s ссылается на отсутствующее пространство." % tid
			}

		if int(floor_by_space[from_id]) != int(floor_by_space[to_id]):
			return {
				"valid": false,
				"reason": "Горизонтальный Transition %s соединяет разные этажи." % tid
			}

		var width := _transition_width(td)

		if width <= 0.0:
			return {
				"valid": false,
				"reason": "Требуемая ширина Transition %s превышает допустимый диапазон генератора." % tid
			}

		var candidates := _find_relation(
			positions[from_id],
			room_sizes[from_id],
			positions[to_id],
			room_sizes[to_id],
			width,
			td,
			from_id,
			to_id
		)

		if candidates.is_empty():
			return {
				"valid": false,
				"reason": "Для Transition %s нет геометрически допустимых вариантов порталов." % tid
			}

		transition_ids.append(tid)
		candidate_map[tid] = candidates

	# Сначала обрабатываем переходы с наименьшим количеством вариантов.
	# Это уменьшает вероятность того, что свободные порталы займут
	# менее ограниченные переходы.
	transition_ids.sort_custom(
		func(a: String, b: String) -> bool:
			var count_a: int = candidate_map[a].size()
			var count_b: int = candidate_map[b].size()

			if count_a != count_b:
				return count_a < count_b

			return a < b
	)

	# Назначаем порталы рекурсивно с возвратом.
	# Если следующий переход не помещается, предыдущая резервация
	# снимается и проверяется следующий вариант.
	var selected: Dictionary = {}
	var search_state := {
		"nodes": 0,
		"exhausted": false,
		"max_nodes": 100000
	}

	var assignment_valid := _assign_portal_relations(
		transition_ids,
		candidate_map,
		0,
		reservation,
		selected,
		search_state
	)

	if not assignment_valid:
		if bool(search_state.exhausted):
			return {
				"valid": false,
				"reason": "Поиск размещения порталов исчерпал лимит узлов (%d). Размещено переходов: %d из %d." % [
					int(search_state.nodes),
					selected.size(),
					transition_ids.size()
				]
			}

		return {
			"valid": false,
			"reason": "Не удалось назначить непересекающиеся порталы всем горизонтальным переходам. Размещено переходов: %d из %d." % [
				selected.size(),
				transition_ids.size()
			]
		}

	# Все порталы назначены. Теперь формируем итоговый layout
	# в том же формате, который использовался предыдущей реализацией.
	for tid: String in transition_ids:
		var tr: Dictionary = design.transitions[tid]
		var td: Dictionary = transition_demands[tid]
		var relation: Dictionary = selected[tid]

		var from_id := str(tr.get("from_space_id", ""))
		var to_id := str(tr.get("to_space_id", ""))
		var width := _transition_width(td)

		var transition_layout := {
			"transition_id": tid,
			"from_side": str(relation.from_side),
			"to_side": str(relation.to_side),
			"from_offset": float(relation.from_offset),
			"to_offset": float(relation.to_offset),
			"width": width,
			"height": minf(2.5, WALL_HEIGHT_DEFAULT - 0.1)
		}

		if str(td.get("geometry_mode", "connector")) != "connector":
			layout.transitions.append(transition_layout)
			continue

		var from_floor_y := float(floor_by_space[from_id]) * floor_height
		var to_floor_y := float(floor_by_space[to_id]) * floor_height

		var from_center := Vector3(
			positions[from_id].x,
			from_floor_y,
			positions[from_id].y
		)

		var to_center := Vector3(
			positions[to_id].x,
			to_floor_y,
			positions[to_id].y
		)

		var start := _space_port(
			from_center,
			room_sizes[from_id],
			str(relation.from_side),
			float(relation.from_offset)
		)

		var finish := _space_port(
			to_center,
			room_sizes[to_id],
			str(relation.to_side),
			float(relation.to_offset)
		)

		var wall_height := minf(
			float(layout.wall_height_by_space[from_id]),
			float(layout.wall_height_by_space[to_id])
		)

		var connector_id := "connector_%s" % tid

		layout.connectors.append({
			"connector_id": connector_id,
			"transition_id": tid,
			"start": [start.x, start.y, start.z],
			"end": [finish.x, finish.y, finish.z],
			"width": width,
			"wall_height": wall_height
		})

		transition_layout["connector_id"] = connector_id
		layout.transitions.append(transition_layout)

		var corridor_rect: Rect2 = relation.corridor_rect

		if not _corridor_clear(
			corridor_rect,
			from_id,
			to_id,
			tid,
			positions,
			room_sizes,
			floor_by_space,
			design,
			transition_demands,
			corridor_rects
		):
			layout.direct_corridor_conflicts.append({
				"transition_id": tid
			})

		corridor_rects.append({
			"transition_id": tid,
			"from_id": from_id,
			"to_id": to_id,
			"floor_index": int(floor_by_space[from_id]),
			"rect": corridor_rect
		})

	return {
		"valid": true,
		"search_nodes": int(search_state.nodes),
		"assigned_transitions": selected.size()
	}




static func _find_relation(
	a: Vector2,
	asize: Vector2,
	b: Vector2,
	bsize: Vector2,
	width: float,
	demand: Dictionary,
	from_id: String,
	to_id: String
) -> Array[Dictionary]:
	var geometry_mode := str(
		demand.get("geometry_mode", "connector")
	)

	var min_gap := (
		0.0
		if geometry_mode == "shared_wall"
		else maxf(1.0, float(demand.get("min_connector_length_m", 2.0)))
	)

	var preferred_gap := (
		0.0
		if geometry_mode == "shared_wall"
		else maxf(min_gap, float(demand.get("preferred_connector_length_m", 3.0)))
	)

	var max_gap := (
		0.20
		if geometry_mode == "shared_wall"
		else float(demand.get("max_connector_length_m", INF))
	)

	var options: Array[Dictionary] = []
	var rect_width := width + WALL_THICKNESS * 2.0
	var required_overlap := width + 0.36

	var dx := b.x - a.x
	var dz := b.y - a.y

	# Восточная / западная стены.
	var gap_x := absf(dx) - (asize.x + bsize.x) * 0.5

	var overlap_z := (
		minf(a.y + asize.y * 0.5, b.y + bsize.y * 0.5)
		- maxf(a.y - asize.y * 0.5, b.y - bsize.y * 0.5)
	)

	if (
		overlap_z >= required_overlap
		and gap_x >= min_gap - EPSILON
		and gap_x <= max_gap + EPSILON
	):
		var side_a := "east" if dx > 0.0 else "west"
		var side_b := "west" if dx > 0.0 else "east"

		var center_min := (
			maxf(
				a.y - asize.y * 0.5,
				b.y - bsize.y * 0.5
			)
			+ width * 0.5
			+ 0.18
		)

		var center_max := (
			minf(
				a.y + asize.y * 0.5,
				b.y + bsize.y * 0.5
			)
			- width * 0.5
			- 0.18
		)

		var coordinates := _portal_coordinate_candidates(
			center_min,
			center_max,
			(a.y + b.y) * 0.5
		)

		for coordinate: float in coordinates:
			var corridor_start_x := (
				a.x + asize.x * 0.5
				if dx > 0.0
				else a.x - asize.x * 0.5
			)

			var corridor_end_x := (
				b.x - bsize.x * 0.5
				if dx > 0.0
				else b.x + bsize.x * 0.5
			)

			options.append({
				"valid": true,
				"axis": "x",
				"from_side": side_a,
				"to_side": side_b,
				"from_offset": coordinate - a.y,
				"to_offset": coordinate - b.y,
				"port_coordinate": coordinate,
				"from_key": from_id + "|" + side_a,
				"to_key": to_id + "|" + side_b,
				"width": width,
				"gap": gap_x,
				"score": (
					absf(gap_x - preferred_gap)
					+ absf((a.y + b.y) * 0.5 - coordinate) * 0.05
				),
				"corridor_rect": Rect2(
					Vector2(
						minf(corridor_start_x, corridor_end_x),
						coordinate - rect_width * 0.5
					),
					Vector2(
						absf(corridor_end_x - corridor_start_x),
						rect_width
					)
				)
			})

	# Северная / южная стены.
	var gap_z := absf(dz) - (asize.y + bsize.y) * 0.5

	var overlap_x := (
		minf(a.x + asize.x * 0.5, b.x + bsize.x * 0.5)
		- maxf(a.x - asize.x * 0.5, b.x - bsize.x * 0.5)
	)

	if (
		overlap_x >= required_overlap
		and gap_z >= min_gap - EPSILON
		and gap_z <= max_gap + EPSILON
	):
		var side_a := "south" if dz > 0.0 else "north"
		var side_b := "north" if dz > 0.0 else "south"

		var center_min := (
			maxf(
				a.x - asize.x * 0.5,
				b.x - bsize.x * 0.5
			)
			+ width * 0.5
			+ 0.18
		)

		var center_max := (
			minf(
				a.x + asize.x * 0.5,
				b.x + bsize.x * 0.5
			)
			- width * 0.5
			- 0.18
		)

		var coordinates := _portal_coordinate_candidates(
			center_min,
			center_max,
			(a.x + b.x) * 0.5
		)

		for coordinate: float in coordinates:
			var corridor_start_z := (
				a.y + asize.y * 0.5
				if dz > 0.0
				else a.y - asize.y * 0.5
			)

			var corridor_end_z := (
				b.y - bsize.y * 0.5
				if dz > 0.0
				else b.y + bsize.y * 0.5
			)

			options.append({
				"valid": true,
				"axis": "z",
				"from_side": side_a,
				"to_side": side_b,
				"from_offset": coordinate - a.x,
				"to_offset": coordinate - b.x,
				"port_coordinate": coordinate,
				"from_key": from_id + "|" + side_a,
				"to_key": to_id + "|" + side_b,
				"width": width,
				"gap": gap_z,
				"score": (
					absf(gap_z - preferred_gap)
					+ absf((a.x + b.x) * 0.5 - coordinate) * 0.05
				),
				"corridor_rect": Rect2(
					Vector2(
						coordinate - rect_width * 0.5,
						minf(corridor_start_z, corridor_end_z)
					),
					Vector2(
						rect_width,
						absf(corridor_end_z - corridor_start_z)
					)
				)
			})

	options.sort_custom(
		func(x: Dictionary, y: Dictionary) -> bool:
			if not is_equal_approx(float(x.score), float(y.score)):
				return float(x.score) < float(y.score)

			if str(x.axis) != str(y.axis):
				return str(x.axis) < str(y.axis)

			return float(x.port_coordinate) < float(y.port_coordinate)
	)

	return options


static func _reserve_port_coordinate(
	minimum: float,
	maximum: float,
	desired: float,
	width: float,
	key_a: String,
	key_b: String,
	reservation: Dictionary
) -> Dictionary:
	if maximum < minimum:
		return {"valid": false}

	var span := maximum - minimum
	var step_count := clampi(ceili(span / 0.05), 1, 256)
	var candidates: Array[float] = []

	# Desired position is always tested explicitly.
	candidates.append(clampf(desired, minimum, maximum))

	for i in range(step_count + 1):
		candidates.append(
			lerpf(minimum, maximum, float(i) / float(step_count))
		)

	candidates.sort_custom(
		func(a: float, b: float) -> bool:
			return absf(a - desired) < absf(b - desired)
	)

	for candidate: float in candidates:
		if (
			_port_coordinate_free(candidate, width, key_a, reservation)
			and
			_port_coordinate_free(candidate, width, key_b, reservation)
		):
			return {
				"valid": true,
				"coordinate": candidate
			}

	return {"valid": false}


static func _portal_relation_rank(
	a: Vector2,
	asize: Vector2,
	b: Vector2,
	bsize: Vector2,
	width: float,
	demand: Dictionary
) -> Dictionary:
	var geometry_mode := str(
		demand.get("geometry_mode", "connector")
	)

	var min_gap := (
		0.0
		if geometry_mode == "shared_wall"
		else maxf(1.0, float(demand.get("min_connector_length_m", 2.0)))
	)

	var max_gap := (
		0.20
		if geometry_mode == "shared_wall"
		else float(demand.get("max_connector_length_m", INF))
	)

	var dx := b.x - a.x
	var dz := b.y - a.y

	var gap_x := absf(dx) - (asize.x + bsize.x) * 0.5
	var overlap_z := (
		minf(a.y + asize.y * 0.5, b.y + bsize.y * 0.5)
		- maxf(a.y - asize.y * 0.5, b.y - bsize.y * 0.5)
	)

	var gap_z := absf(dz) - (asize.y + bsize.y) * 0.5
	var overlap_x := (
		minf(a.x + asize.x * 0.5, b.x + bsize.x * 0.5)
		- maxf(a.x - asize.x * 0.5, b.x - bsize.x * 0.5)
	)

	var valid_x := (
		overlap_z >= width + 0.1
		and gap_x >= min_gap - EPSILON
		and gap_x <= max_gap + EPSILON
	)

	var valid_z := (
		overlap_x >= width + 0.1
		and gap_z >= min_gap - EPSILON
		and gap_z <= max_gap + EPSILON
	)

	var count := int(valid_x) + int(valid_z)
	var slack := -INF

	if valid_x:
		slack = maxf(slack, overlap_z - width - 0.1)

	if valid_z:
		slack = maxf(slack, overlap_x - width - 0.1)

	return {
		"option_count": count,
		"slack": slack
	}

static func _port_coordinate_free(coordinate: float, width: float, key: String, reservation: Dictionary) -> bool:
	for entry: Dictionary in reservation.get(key, []):
		var separation := (width + float(entry.width)) * 0.5 + 0.35
		if absf(coordinate - float(entry.coordinate)) < separation:
			return false
	return true


static func _reserve_port_value(reservation: Dictionary, key: String, coordinate: float, width: float) -> void:
	if not reservation.has(key):
		reservation[key] = []
	reservation[key].append({"coordinate": coordinate, "width": width})


static func _corridor_clear(
	candidate_rect: Rect2,
	from_id: String,
	to_id: String,
	transition_id: String,
	positions: Dictionary,
	room_sizes: Dictionary,
	floor_by_space: Dictionary,
	design: LevelDesignModel,
	transition_demands: Dictionary,
	existing: Array[Dictionary]
) -> bool:
	var safety_rect := candidate_rect.grow(0.38)
	for sid: String in positions:
		if sid in [from_id, to_id] or int(floor_by_space[sid]) != int(floor_by_space[from_id]):
			continue
		var center: Vector2 = positions[sid]
		var size: Vector2 = room_sizes[sid]
		var room_rect := Rect2(center - size * 0.5, size)
		if _rects_overlap(safety_rect, room_rect):
			return false
	for entry: Dictionary in existing:
		if int(entry.get("floor_index", 0)) != int(floor_by_space[from_id]):
			continue
		var old_id := str(entry.transition_id)
		if old_id == transition_id:
			continue
		if str(entry.from_id) in [from_id, to_id] or str(entry.to_id) in [from_id, to_id]:
			continue
		var existing_rect: Rect2 = entry.rect
		if _rects_overlap(safety_rect, existing_rect.grow(0.20)):
			return false
	return true


static func _build_vertical_transitions(
	design: LevelDesignModel,
	transition_demands: Dictionary,
	room_sizes: Dictionary,
	floor_by_space: Dictionary,
	positions: Dictionary,
	floor_height: float,
	layout: Dictionary
) -> Dictionary:
	var ids: Array = design.transitions.keys()
	ids.sort()
	for tid_value: Variant in ids:
		var tid := str(tid_value)
		var td: Dictionary = transition_demands[tid]
		if not bool(td.get("vertical", false)):
			continue
		var tr: Dictionary = design.transitions[tid]
		var from_id := str(tr.get("from_space_id", ""))
		var to_id := str(tr.get("to_space_id", ""))
		var from_floor := int(floor_by_space[from_id])
		var to_floor := int(floor_by_space[to_id])
		if from_floor == to_floor:
			return {"valid": false, "reason": "Вертикальный Transition %s не меняет этаж." % tid}
		var run := minf(4.0, minf(minf(room_sizes[from_id].x, room_sizes[from_id].y), minf(room_sizes[to_id].x, room_sizes[to_id].y)) - 1.0)
		if run < 2.0:
			return {"valid": false, "reason": "Недостаточно места для лестницы %s." % tid}
		var minimum_width := maxf(1.0, float(td.get("min_width_m", STAIR_WIDTH_DEFAULT)))
		var preferred_width := maxf(minimum_width, float(td.get("preferred_width_m", STAIR_WIDTH_DEFAULT)))
		var maximum_width := float(td.get("max_width_m", 6.0))
		if minimum_width > maximum_width:
			return {"valid": false, "reason": "Недопустимый диапазон ширины лестницы %s." % tid}
		var width := clampf(preferred_width, minimum_width, maximum_width)
		var available_width := minf(room_sizes[from_id].x, room_sizes[from_id].y) - 0.6
		available_width = minf(available_width, minf(room_sizes[to_id].x, room_sizes[to_id].y) - 0.6)
		if width > available_width + 0.01:
			return {"valid": false, "reason": "Лестница %s шириной %.2f м не помещается в площадки (доступно %.2f м)." % [tid, width, available_width]}
		var start_center: Vector2 = positions[from_id]
		var end_center: Vector2 = positions[to_id]
		var low_to_high := to_floor > from_floor
		var start_x := start_center.x - run * 0.5 if low_to_high else start_center.x + run * 0.5
		var end_x := end_center.x + run * 0.5 if low_to_high else end_center.x - run * 0.5
		var start_y := float(from_floor) * floor_height
		var end_y := float(to_floor) * floor_height
		var steps := maxi(3, ceili(absf(end_y - start_y) / 0.19))
		layout.vertical_transitions.append({
			"transition_id": tid,
			"start": [start_x, start_y, start_center.y],
			"end": [end_x, end_y, end_center.y],
			"width": width,
			"steps": steps
		})
		var upper_id := from_id if from_floor > to_floor else to_id
		var upper_center: Vector2 = positions[upper_id]
		layout.floor_openings.append({
			"opening_id": "stairwell_%s" % tid,
			"space_id": upper_id,
			"center_xz": [upper_center.x, upper_center.y],
			"size": [run + 0.4, width + 0.4],
			"transition_id": tid,
			"opening_type": "stairwell",
		})
	return {"valid": true}


static func _add_atrium_openings(
	design: LevelDesignModel,
	floor_by_space: Dictionary,
	positions: Dictionary,
	room_sizes: Dictionary,
	layout: Dictionary
) -> void:
	for tid: String in design.transitions:
		var tr: Dictionary = design.transitions[tid]
		var a := str(tr.get("from_space_id", ""))
		var b := str(tr.get("to_space_id", ""))
		if int(floor_by_space[a]) == int(floor_by_space[b]):
			continue
		var lower_id := a if int(floor_by_space[a]) < int(floor_by_space[b]) else b
		var upper_id := b if lower_id == a else a
		var lower_role := str(design.spaces[lower_id].get("spatial_role", design.spaces[lower_id].get("role", ""))).to_lower()
		var upper_role := str(design.spaces[upper_id].get("spatial_role", design.spaces[upper_id].get("role", ""))).to_lower()
		if (lower_role.contains("atrium") or lower_role.contains("main_hall") or lower_role.contains("hub")) and upper_role.contains("gallery"):
			var center: Vector2 = positions[upper_id]
			var size: Vector2 = room_sizes[upper_id]
			layout.floor_openings.append({
				"opening_id": "atrium_void_%s" % tid,
				"space_id": upper_id,
				"center_xz": [center.x, center.y + minf(2.5, size.y * 0.28)],
				"size": [1.8, 1.8],
				"transition_id": tid,
				"opening_type": "atrium_void",
			})


static func _add_spawn_and_anchors(
	design: LevelDesignModel,
	floor_by_space: Dictionary,
	positions: Dictionary,
	floor_height: float,
	start_id: String,
	layout: Dictionary
) -> void:
	var spawn: Vector2 = positions[start_id]
	layout.player_spawn = [spawn.x, float(floor_by_space[start_id]) * floor_height + 0.1, spawn.y]
	for landmark_id: String in design.landmarks:
		var sid := str(design.landmarks[landmark_id].get("space_id", ""))
		if positions.has(sid):
			var p: Vector2 = positions[sid]
			layout.landmark_positions[landmark_id] = [p.x, float(floor_by_space[sid]) * floor_height + 1.5, p.y]
	for placement_id: String in design.event_placements:
		var placement: Dictionary = design.event_placements[placement_id]
		var anchor_id := str(placement.get("anchor_id", ""))
		var sid := str(placement.get("space_id", ""))
		if not anchor_id.is_empty() and positions.has(sid):
			var p: Vector2 = positions[sid]
			layout.anchor_positions[anchor_id] = {"position": [p.x, float(floor_by_space[sid]) * floor_height + 1.0, p.y]}


static func _calculate_room_size(demand: Dictionary) -> Vector2:
	var min_area := float(demand.get("min_area_m2", 25.0))
	var target_area := float(demand.get("target_area_m2", 45.0))
	var max_area := float(demand.get("max_area_m2", 85.0))
	var min_width := maxf(MIN_ROOM_SIZE, float(demand.get("min_width_m", 4.5)))
	var min_depth := maxf(MIN_ROOM_SIZE, float(demand.get("min_depth_m", 4.5)))
	var max_aspect := maxf(1.0, float(demand.get("max_aspect_ratio", 2.5)))
	if min_area <= 0.0 or target_area <= 0.0 or max_area <= 0.0 or min_area > target_area or target_area > max_area:
		return Vector2.ZERO
	var dimension_area := maxf(min_width * min_depth, maxf(min_width * min_width / max_aspect, min_depth * min_depth / max_aspect))
	var feasible_min_area := maxf(min_area, dimension_area)
	if feasible_min_area > max_area:
		return Vector2.ZERO
	var area := clampf(target_area, feasible_min_area, max_area)
	var lower_width := maxf(min_width, sqrt(area / max_aspect))
	var upper_width := minf(area / min_depth, sqrt(area * max_aspect))
	if lower_width > upper_width + 0.001:
		return Vector2.ZERO
	var width := clampf(sqrt(area), lower_width, upper_width)
	var depth := area / width
	return Vector2(width, depth)


static func _transition_width(demand: Dictionary) -> float:
	var minimum := maxf(0.9, float(demand.get("min_width_m", 1.2)))
	var preferred := float(demand.get("preferred_width_m", 2.0))
	var maximum := float(demand.get("max_width_m", 6.0))
	if minimum > maximum:
		return -1.0
	return clampf(preferred, minimum, maximum)


static func _pair_clearance(
	design: LevelDesignModel,
	transition_demands: Dictionary,
	a: String,
	b: String
) -> float:
	var has_shared_wall := false
	var transition_ids: Array = design.transitions.keys()
	transition_ids.sort()
	for tid_value: Variant in transition_ids:
		var tid := str(tid_value)
		var tr: Dictionary = design.transitions[tid]
		var endpoints_match := (str(tr.get("from_space_id", "")) == a and str(tr.get("to_space_id", "")) == b) or (str(tr.get("from_space_id", "")) == b and str(tr.get("to_space_id", "")) == a)
		if not endpoints_match:
			continue
		if str(transition_demands.get(tid, {}).get("geometry_mode", "connector")).to_lower() == "connector":
			return DEFAULT_CORRIDOR_CLEARANCE
		if str(transition_demands.get(tid, {}).get("geometry_mode", "")).to_lower() == "shared_wall":
			has_shared_wall = true
	return 0.0 if has_shared_wall else DEFAULT_CORRIDOR_CLEARANCE


static func _projected_extent(size: Vector2, direction: Vector2) -> float:
	return absf(direction.x) * size.x * 0.5 + absf(direction.y) * size.y * 0.5


static func _space_port(center: Vector3, size: Vector2, side: String, offset: float) -> Vector3:
	match side:
		"north": return center + Vector3(offset, 0.0, -size.y * 0.5)
		"south": return center + Vector3(offset, 0.0, size.y * 0.5)
		"east": return center + Vector3(size.x * 0.5, 0.0, offset)
		"west": return center + Vector3(-size.x * 0.5, 0.0, offset)
	return center


static func _apply_group_offset(members: Array, positions: Dictionary, offset: Vector2) -> void:
	for member_value: Variant in members:
		var member := str(member_value)
		var current_position: Vector2 = positions[member]
		positions[member] = current_position + offset


static func _group_members(group_by_space: Dictionary, group_id: String) -> Array[String]:
	var result: Array[String] = []
	for sid: String in group_by_space:
		if str(group_by_space[sid]) == group_id:
			result.append(sid)
	result.sort()
	return result


static func _unique_values(source: Dictionary) -> Array[String]:
	var values: Dictionary = {}
	for sid: String in source:
		values[str(source[sid])] = true
	var result: Array[String] = []
	for value: String in values:
		result.append(value)
	result.sort()
	return result


static func _rects_overlap(a: Rect2, b: Rect2) -> bool:
	return a.position.x < b.end.x - EPSILON and b.position.x < a.end.x - EPSILON and a.position.y < b.end.y - EPSILON and b.position.y < a.end.y - EPSILON


static func _layout_footprint_area(layout: Dictionary) -> float:
	var bounds_by_floor: Dictionary = {}
	for entry: Dictionary in layout.get("spaces", []):
		var center: Array = entry.get("center", [])
		var size: Array = entry.get("size", [])
		if center.size() != 3 or size.size() != 2:
			continue
		var floor_key := str(snappedf(float(center[1]), 0.01))
		var rect := Rect2(Vector2(float(center[0]) - float(size[0]) * 0.5, float(center[2]) - float(size[1]) * 0.5), Vector2(float(size[0]), float(size[1])))
		if not bounds_by_floor.has(floor_key):
			bounds_by_floor[floor_key] = rect
		else:
			var old: Rect2 = bounds_by_floor[floor_key]
			bounds_by_floor[floor_key] = old.merge(rect)
	var total := 0.0
	for key: String in bounds_by_floor:
		var bounds: Rect2 = bounds_by_floor[key]
		total += bounds.size.x * bounds.size.y
	return total


static func _total_connector_length(layout: Dictionary) -> float:
	var total := 0.0
	for connector: Dictionary in layout.get("connectors", []):
		var start: Array = connector.get("start", [])
		var finish: Array = connector.get("end", [])
		if start.size() == 3 and finish.size() == 3:
			total += Vector3(float(start[0]), float(start[1]), float(start[2])).distance_to(Vector3(float(finish[0]), float(finish[1]), float(finish[2])))
	return total


static func _layout_aspect_penalty(layout: Dictionary) -> float:
	var penalty := 0.0
	for entry: Dictionary in layout.get("spaces", []):
		var size: Array = entry.get("size", [])
		if size.size() != 2:
			continue
		var ratio := maxf(float(size[0]) / maxf(float(size[1]), 0.01), float(size[1]) / maxf(float(size[0]), 0.01))
		penalty += maxf(0.0, ratio - 1.7)
	return penalty


static func _layout_signature(layout: Dictionary) -> String:
	var entries: Array[String] = []
	for entry: Dictionary in layout.get("spaces", []):
		var center: Array = entry.get("center", [])
		if center.size() != 3:
			continue
		entries.append("%s:%.1f,%.1f" % [str(entry.get("space_id", "")), float(center[0]), float(center[2])])
	entries.sort()
	var packed_entries := PackedStringArray()
	for entry: String in entries:
		packed_entries.append(entry)
	return "|".join(packed_entries)


static func _join_issues(values: Array) -> String:
	var parts := PackedStringArray()
	for value: Variant in values:
		parts.append(str(value))
	return "; ".join(parts)


static func _portal_coordinate_candidates(
	minimum: float,
	maximum: float,
	desired: float
) -> Array[float]:
	var result: Array[float] = []

	if maximum < minimum:
		return result

	var span := maximum - minimum
	var step_count := clampi(ceili(span / 0.05), 1, 256)

	result.append(clampf(desired, minimum, maximum))

	for i in range(step_count + 1):
		var coordinate := lerpf(
			minimum,
			maximum,
			float(i) / float(step_count)
		)

		var duplicate := false

		for existing: float in result:
			if absf(existing - coordinate) < 0.001:
				duplicate = true
				break

		if not duplicate:
			result.append(coordinate)

	result.sort_custom(
		func(a: float, b: float) -> bool:
			return absf(a - desired) < absf(b - desired)
	)

	return result


static func _assign_portal_relations(
	transition_ids: Array[String],
	candidate_map: Dictionary,
	index: int,
	reservation: Dictionary,
	selected: Dictionary,
	search_state: Dictionary
) -> bool:
	if index >= transition_ids.size():
		return true

	if int(search_state.nodes) >= int(search_state.max_nodes):
		search_state.exhausted = true
		return false

	var tid := transition_ids[index]
	var candidates: Array = candidate_map[tid]

	for candidate_value: Variant in candidates:
		if bool(search_state.exhausted):
			return false

		if int(search_state.nodes) >= int(search_state.max_nodes):
			search_state.exhausted = true
			return false

		search_state.nodes = int(search_state.nodes) + 1

		var candidate: Dictionary = candidate_value

		var from_key := str(candidate.from_key)
		var to_key := str(candidate.to_key)
		var coordinate := float(candidate.port_coordinate)
		var width := float(candidate.width)

		# Обе стороны портала должны оставаться свободными.
		if not _port_coordinate_free(
			coordinate,
			width,
			from_key,
			reservation
		):
			continue

		if not _port_coordinate_free(
			coordinate,
			width,
			to_key,
			reservation
		):
			continue

		# Резервируем обе стороны.
		_reserve_port_value(
			reservation,
			from_key,
			coordinate,
			width
		)

		_reserve_port_value(
			reservation,
			to_key,
			coordinate,
			width
		)

		selected[tid] = candidate

		# Переходим к следующему переходу.
		if _assign_portal_relations(
			transition_ids,
			candidate_map,
			index + 1,
			reservation,
			selected,
			search_state
		):
			return true

		# Следующий переход не удалось разместить.
		# Откатываем обе резервации и пробуем другой вариант.
		selected.erase(tid)

		_release_port_value(reservation, to_key)
		_release_port_value(reservation, from_key)

	return false


static func _release_port_value(
	reservation: Dictionary,
	key: String
) -> void:
	if not reservation.has(key):
		return

	var entries: Array = reservation[key]

	if entries.is_empty():
		reservation.erase(key)
		return

	entries.pop_back()

	if entries.is_empty():
		reservation.erase(key)
	else:
		reservation[key] = entries
