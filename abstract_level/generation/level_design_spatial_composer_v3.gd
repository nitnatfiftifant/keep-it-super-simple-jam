extends RefCounted
class_name LevelDesignSpatialComposerV3

const LegacyComposerV2 = preload(
	"res://abstract_level/generation/level_design_spatial_composer.gd"
)
const Relations = preload(
	"res://abstract_level/generation/spatial_composition/spatial_composition_relations.gd"
)

const Relaxation = preload(
	"res://abstract_level/generation/spatial_composition/spatial_composition_relaxation.gd"
)
const Embedding = preload(
	"res://abstract_level/generation/spatial_composition/spatial_composition_embedding.gd"
)

const Config = preload(
	"res://abstract_level/generation/spatial_composition/spatial_composition_config.gd"
)

const Geometry = preload(
	"res://abstract_level/generation/spatial_composition/spatial_composition_geometry.gd"
)
const CollisionSolver = preload(
	"res://abstract_level/generation/spatial_composition/spatial_composition_collision_solver.gd"
)
# Compatibility aliases.
# Сохраняют прежние имена для остального кода и внешних обращений.
const SCHEMA_VERSION := Config.SCHEMA_VERSION
const FLOOR_HEIGHT_MIN := Config.FLOOR_HEIGHT_MIN
const WALL_THICKNESS := Config.WALL_THICKNESS
const FLOOR_THICKNESS := Config.FLOOR_THICKNESS
const WALL_HEIGHT_DEFAULT := Config.WALL_HEIGHT_DEFAULT
const MIN_ROOM_SIZE := Config.MIN_ROOM_SIZE
const STAIR_WIDTH_DEFAULT := Config.STAIR_WIDTH_DEFAULT
const EPSILON := Config.EPSILON
const DEFAULT_CORRIDOR_CLEARANCE := Config.DEFAULT_CORRIDOR_CLEARANCE
const MAX_CANDIDATES := Config.MAX_CANDIDATES
const SOLVER_ITERATIONS := Config.SOLVER_ITERATIONS
const OVERLAP_ITERATIONS := Config.OVERLAP_ITERATIONS

static func _measure_collision_residual(
	design: LevelDesignModel,
	transition_demands: Dictionary,
	room_sizes: Dictionary,
	floor_by_space: Dictionary,
	positions: Dictionary,
	portal_constraints: Dictionary
) -> Dictionary:
	return CollisionSolver.measure_collision_residual(
		design,
		transition_demands,
		room_sizes,
		floor_by_space,
		positions,
		portal_constraints,
		{},
		{}
	)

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
	return CollisionSolver._resolve_room_overlaps(
		design,
		transition_demands,
		room_sizes,
		floor_by_space,
		vertical_groups,
		positions,
		start_id,
		portal_constraints
	)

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
		return {
			"success": false,
			"issues": [
				str(
					portal_result.get(
						"reason",
						"Не удалось разместить порталы и соединители."
					)
				)
			],
			"diagnostics": {
				"solver": "continuous_graph_embedding",
				"portal_search": portal_result.get(
					"search_diagnostics",
					{}
				).duplicate(true)
			}
		}
	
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
	return Embedding.assign_floors(
		design,
		transition_demands,
		adjacency,
		start_id
	)


static func _build_vertical_groups(
	design: LevelDesignModel,
	transition_demands: Dictionary,
	adjacency: Dictionary,
	space_ids: Array
) -> Dictionary:
	return Embedding.build_vertical_groups(
		design,
		transition_demands,
		adjacency,
		space_ids
	)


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
	return Embedding.initial_positions(
		design,
		transition_demands,
		adjacency,
		room_sizes,
		floor_by_space,
		group_by_space,
		start_id,
		seed
	)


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
	Relaxation.relax_positions(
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





static func _space_pair_key(a: String, b: String) -> String:
	return Relations.space_pair_key(a, b)


static func _build_locked_portal_constraints(
	design: LevelDesignModel,
	transition_demands: Dictionary,
	room_sizes: Dictionary,
	floor_by_space: Dictionary,
	positions: Dictionary
) -> Dictionary:
	var pairs: Array[Dictionary] = []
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

			pairs.append({
				"space_a": a,
				"space_b": b,
				"pair_key": _space_pair_key(a, b),
				"required_portal": required_portal,
				"priority": required_portal
			})

	# Крупные порталы распределяем первыми.
	# Это уменьшает вероятность того, что маленькие переходы
	# займут стену, необходимую для большого портала.
	pairs.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool:
			if not is_equal_approx(
				float(a.priority),
				float(b.priority)
			):
				return float(a.priority) > float(b.priority)

			return str(a.pair_key) < str(b.pair_key)
	)

	var wall_loads: Dictionary = {}
	var constraints: Dictionary = {}

	for pair: Dictionary in pairs:
		var a := str(pair.space_a)
		var b := str(pair.space_b)

		var delta: Vector2 = positions[b] - positions[a]
		var required_portal := float(pair.required_portal)

		var score_x = _portal_axis_assignment_score(
			a,
			b,
			true,
			delta,
			room_sizes,
			required_portal,
			wall_loads
		)

		var score_y = _portal_axis_assignment_score(
			a,
			b,
			false,
			delta,
			room_sizes,
			required_portal,
			wall_loads
		)

		var axis_x = score_x <= score_y

		constraints[str(pair.pair_key)] = {
			"space_a": a,
			"space_b": b,
			"axis_x": axis_x,
			"required_portal": required_portal
		}

		var normal_delta := delta.x if axis_x else delta.y
		var normal_sign := signf(normal_delta)

		if absf(normal_sign) < 0.001:
			normal_sign = 1.0 if a < b else -1.0

		var wall_a = _portal_wall_key(
			a,
			axis_x,
			normal_sign
		)

		var wall_b = _portal_wall_key(
			b,
			axis_x,
			-normal_sign
		)

		var portal_width := maxf(
			0.9,
			required_portal - 0.36
		)

		_register_portal_wall_load(
			wall_loads,
			wall_a,
			portal_width
		)

		_register_portal_wall_load(
			wall_loads,
			wall_b,
			portal_width
		)

	return constraints


static func _portal_axis_assignment_score(
	a: String,
	b: String,
	axis_x: bool,
	delta: Vector2,
	room_sizes: Dictionary,
	required_portal: float,
	wall_loads: Dictionary
) -> float:
	var normal_delta := delta.x if axis_x else delta.y
	var tangent_delta := delta.y if axis_x else delta.x

	var normal_sign := signf(normal_delta)

	if absf(normal_sign) < 0.001:
		normal_sign = 1.0 if a < b else -1.0

	var wall_a := _portal_wall_key(
		a,
		axis_x,
		normal_sign
	)

	var wall_b := _portal_wall_key(
		b,
		axis_x,
		-normal_sign
	)

	var tangent_capacity_a := (
		float(room_sizes[a].y)
		if axis_x
		else float(room_sizes[a].x)
	)

	var tangent_capacity_b := (
		float(room_sizes[b].y)
		if axis_x
		else float(room_sizes[b].x)
	)

	var portal_width := maxf(
		0.9,
		required_portal - 0.36
	)

	var load_a: Dictionary = wall_loads.get(wall_a, {
		"width": 0.0,
		"count": 0
	})

	var load_b: Dictionary = wall_loads.get(wall_b, {
		"width": 0.0,
		"count": 0
	})

	var required_a := (
		float(load_a.width)
		+ portal_width
		+ (0.35 if int(load_a.count) > 0 else 0.0)
		+ 0.36
	)

	var required_b := (
		float(load_b.width)
		+ portal_width
		+ (0.35 if int(load_b.count) > 0 else 0.0)
		+ 0.36
	)

	var overflow_a := maxf(
		0.0,
		required_a - tangent_capacity_a
	)

	var overflow_b := maxf(
		0.0,
		required_b - tangent_capacity_b
	)

	var utilization_a := (
		required_a / maxf(tangent_capacity_a, 0.01)
	)

	var utilization_b := (
		required_b / maxf(tangent_capacity_b, 0.01)
	)

	var tangent_extent := (
		float(room_sizes[a].y + room_sizes[b].y) * 0.5
		if axis_x
		else float(room_sizes[a].x + room_sizes[b].x) * 0.5
	)

	var tangent_deficit := maxf(
		0.0,
		required_portal - (
			tangent_extent - absf(tangent_delta)
		)
	)

	var normal_extent := (
		float(room_sizes[a].x + room_sizes[b].x) * 0.5
		if axis_x
		else float(room_sizes[a].y + room_sizes[b].y) * 0.5
	)

	var normal_overlap := maxf(
		0.0,
		normal_extent - absf(normal_delta) - 0.08
	)

	return (
		(overflow_a + overflow_b) * 1000.0
		+ maxf(utilization_a, utilization_b) * 10.0
		+ tangent_deficit * 100.0
		+ normal_overlap * 5.0
	)


static func _portal_wall_key(
	space_id: String,
	axis_x: bool,
	normal_sign: float
) -> String:
	var axis := "x" if axis_x else "z"
	var side := "positive" if normal_sign >= 0.0 else "negative"

	return "%s|%s|%s" % [
		space_id,
		axis,
		side
	]


static func _register_portal_wall_load(
	wall_loads: Dictionary,
	wall_key: String,
	width: float
) -> void:
	var load: Dictionary = wall_loads.get(wall_key, {
		"width": 0.0,
		"count": 0
	})

	load.width = float(load.width) + width
	load.count = int(load.count) + 1

	wall_loads[wall_key] = load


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
			var relation_diagnostics := _relation_failure_diagnostics(
				positions[from_id],
				room_sizes[from_id],
				positions[to_id],
				room_sizes[to_id],
				width,
				td
			)

			return {
				"valid": false,
				"reason": (
					"Для Transition %s нет геометрически допустимых "
					+ "вариантов порталов."
				) % tid,
				"search_diagnostics": {
					"nodes": 0,
					"max_depth": 0,
					"dead_end_transition": tid,
					"initial_relation_failure": relation_diagnostics
				}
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

	var initial_candidate_counts: Dictionary = {}

	for tid: String in transition_ids:
		initial_candidate_counts[tid] = candidate_map[tid].size()

	var search_state := {
	"nodes": 0,
	"exhausted": false,
	"max_nodes": 100000,
	"backtracks": 0,
	"forward_prunes": 0,
	"dead_ends": 0,
	"max_depth": 0,
	"selected_order": [],
	"best_order": [],
	"dead_end_transition": "",
	"dead_end_depth": -1,
	"dead_end_counts": {},
	"candidate_counts": initial_candidate_counts,
	"library_block_report": {}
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
				],"search_diagnostics": {
					"nodes": int(search_state.nodes),
					"backtracks": int(search_state.backtracks),
					"forward_prunes": int(search_state.forward_prunes),
					"dead_ends": int(search_state.dead_ends),
					"max_depth": int(search_state.max_depth),
					"candidate_counts": search_state.candidate_counts,
					"selected_order": search_state.selected_order.duplicate(),
					"best_order": search_state.best_order.duplicate(),
					"dead_end_transition": str(search_state.dead_end_transition),
					"dead_end_depth": int(search_state.dead_end_depth),
					"dead_end_counts": search_state.dead_end_counts.duplicate(true),
					"library_block_report": (search_state.library_block_report.duplicate(true)),
					"portal_block_reports": search_state.get("portal_block_reports",{}).duplicate(true),
					"last_portal_block_report": search_state.get("last_portal_block_report",{}).duplicate(true),}}

		return {
			"valid": false,
			"reason": "Не удалось назначить непересекающиеся порталы всем горизонтальным переходам. Размещено переходов: %d из %d." % [
				selected.size(),
				transition_ids.size(),
			],"search_diagnostics": {
				"nodes": int(search_state.nodes),
				"backtracks": int(search_state.backtracks),
				"forward_prunes": int(search_state.forward_prunes),
				"dead_ends": int(search_state.dead_ends),
				"max_depth": int(search_state.max_depth),
				"candidate_counts": search_state.candidate_counts,
				"selected_order": search_state.selected_order.duplicate(),
				"best_order": search_state.best_order.duplicate(),
				"dead_end_transition": str(search_state.dead_end_transition),
				"dead_end_depth": int(search_state.dead_end_depth),
				"dead_end_counts": search_state.dead_end_counts.duplicate(true),
				"library_block_report": (search_state.library_block_report.duplicate(true)),
				"portal_block_reports": search_state.get("portal_block_reports",{}).duplicate(true),
				"last_portal_block_report": search_state.get("last_portal_block_report",{}).duplicate(true)}}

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
		"assigned_transitions": selected.size(),
		"d": {
			"nodes": int(search_state.nodes),
			"backtracks": int(search_state.backtracks),
			"forward_prunes": int(search_state.forward_prunes),
			"dead_ends": int(search_state.dead_ends),
			"max_depth": int(search_state.max_depth),
			"candidate_counts": search_state.candidate_counts,
			"selected_order": search_state.selected_order.duplicate()
			
		}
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

	if geometry_mode == "connector":
		_append_alternative_connector_relations(
			options,
			a,
			asize,
			b,
			bsize,
			width,
			min_gap,
			max_gap,
			from_id,
			to_id
		)

		options.sort_custom(
		func(x: Dictionary, y: Dictionary) -> bool:
			var priority_x := int(x.get("priority", 0))
			var priority_y := int(y.get("priority", 0))

			if priority_x != priority_y:
				return priority_x < priority_y

			if not is_equal_approx(float(x.score), float(y.score)):
				return float(x.score) < float(y.score)

			if str(x.axis) != str(y.axis):
				return str(x.axis) < str(y.axis)

			var coordinate_x := float(
				x.get("from_coordinate", x.get("port_coordinate", 0.0))
			)
			var coordinate_y := float(
				y.get("from_coordinate", y.get("port_coordinate", 0.0))
			)

			return coordinate_x < coordinate_y
	)

	return options


static func _portal_offset_samples(
	half_extent: float,
	width: float,
	desired: float
) -> Array[float]:
	var result: Array[float] = []

	var limit := half_extent - width * 0.5 - 0.18
	if limit < 0.0:
		return result

	var center := clampf(desired, -limit, limit)
	var spread := limit * 0.45

	var candidates: Array[float] = [
		center,
		clampf(center - spread, -limit, limit),
		clampf(center + spread, -limit, limit)
	]

	for value: float in candidates:
		var duplicate := false

		for existing: float in result:
			if is_equal_approx(existing, value):
				duplicate = true
				break

		if not duplicate:
			result.append(value)

	return result


static func _append_alternative_connector_relations(
	options: Array[Dictionary],
	a: Vector2,
	asize: Vector2,
	b: Vector2,
	bsize: Vector2,
	width: float,
	min_gap: float,
	max_gap: float,
	from_id: String,
	to_id: String
) -> void:
	var side_data: Array[Dictionary] = [
		{
			"name": "east",
			"normal": Vector2.RIGHT,
			"tangent": Vector2.DOWN,
			"half_extent": 0.0
		},
		{
			"name": "west",
			"normal": Vector2.LEFT,
			"tangent": Vector2.DOWN,
			"half_extent": 0.0
		},
		{
			"name": "south",
			"normal": Vector2.DOWN,
			"tangent": Vector2.RIGHT,
			"half_extent": 0.0
		},
		{
			"name": "north",
			"normal": Vector2.UP,
			"tangent": Vector2.RIGHT,
			"half_extent": 0.0
		}
	]

	side_data[0].half_extent = asize.y * 0.5
	side_data[1].half_extent = asize.y * 0.5
	side_data[2].half_extent = asize.x * 0.5
	side_data[3].half_extent = asize.x * 0.5

	var target_side_data: Array[Dictionary] = [
		{
			"name": "east",
			"normal": Vector2.RIGHT,
			"tangent": Vector2.DOWN,
			"half_extent": bsize.y * 0.5
		},
		{
			"name": "west",
			"normal": Vector2.LEFT,
			"tangent": Vector2.DOWN,
			"half_extent": bsize.y * 0.5
		},
		{
			"name": "south",
			"normal": Vector2.DOWN,
			"tangent": Vector2.RIGHT,
			"half_extent": bsize.x * 0.5
		},
		{
			"name": "north",
			"normal": Vector2.UP,
			"tangent": Vector2.RIGHT,
			"half_extent": bsize.x * 0.5
		}
	]

	# Существующие facing-варианты имеют абсолютный приоритет.
	var existing_pairs: Dictionary = {}

	for option: Dictionary in options:
		var pair_key := "%s|%s" % [
			str(option.get("from_side", "")),
			str(option.get("to_side", ""))
		]
		existing_pairs[pair_key] = true

	var direction := b - a
	var direction_normalized := direction.normalized()

	var pair_candidates: Array[Dictionary] = []

	for from_side: Dictionary in side_data:
		for to_side: Dictionary in target_side_data:
			var from_name := str(from_side.name)
			var to_name := str(to_side.name)

			var pair_key := "%s|%s" % [
				from_name,
				to_name
			]

			if existing_pairs.has(pair_key):
				continue

			var from_tangent: Vector2 = from_side.tangent
			var to_tangent: Vector2 = to_side.tangent

			var from_desired := (
				(b - a).dot(from_tangent)
			)

			var to_desired := (
				(a - b).dot(to_tangent)
			)

			var from_offsets := _portal_offset_samples(
				float(from_side.half_extent),
				width,
				from_desired
			)

			var to_offsets := _portal_offset_samples(
				float(to_side.half_extent),
				width,
				to_desired
			)

			if from_offsets.is_empty() or to_offsets.is_empty():
				continue

			var from_normal: Vector2 = from_side.normal
			var to_normal: Vector2 = to_side.normal

			var alignment_penalty := (
				1.0 - maxf(
					0.0,
					from_normal.dot(direction_normalized)
				)
			) * 2.0

			alignment_penalty += (
				1.0 - maxf(
					0.0,
					to_normal.dot(-direction_normalized)
				)
			) * 2.0

			var variants: Array[Dictionary] = []
			var pair_score := INF

			for from_offset: float in from_offsets:
				var from_port := _space_port(
					Vector3(a.x, 0.0, a.y),
					asize,
					from_name,
					from_offset
				)

				for to_offset: float in to_offsets:
					var to_port := _space_port(
						Vector3(b.x, 0.0, b.y),
						bsize,
						to_name,
						to_offset
					)

					var from_xz := Vector2(
						from_port.x,
						from_port.z
					)

					var to_xz := Vector2(
						to_port.x,
						to_port.z
					)

					var distance := from_xz.distance_to(to_xz)

					if distance < min_gap - EPSILON:
						continue

					if distance > max_gap + EPSILON:
						continue

					var from_coordinate := (
						from_port.z
						if from_name in ["east", "west"]
						else from_port.x
					)

					var to_coordinate := (
						to_port.z
						if to_name in ["east", "west"]
						else to_port.x
					)

					var rect_width := (
						width + WALL_THICKNESS * 2.0
					)

					var corridor_rect := Rect2(
						Vector2(
							minf(from_xz.x, to_xz.x) - rect_width * 0.5,
							minf(from_xz.y, to_xz.y) - rect_width * 0.5
						),
						Vector2(
							absf(to_xz.x - from_xz.x) + rect_width,
							absf(to_xz.y - from_xz.y) + rect_width
						)
					)

					var candidate_score := (
						distance + alignment_penalty
					)

					pair_score = minf(
						pair_score,
						candidate_score
					)

					var axis := (
						"x"
						if from_name in ["east", "west"]
						else "z"
					)

					var candidate := {
						"valid": true,
						"priority": 1,
						"axis": axis,
						"from_side": from_name,
						"to_side": to_name,
						"from_offset": from_offset,
						"to_offset": to_offset,
						"from_coordinate": from_coordinate,
						"to_coordinate": to_coordinate,
						"port_coordinate": from_coordinate,
						"from_key": from_id + "|" + from_name,
						"to_key": to_id + "|" + to_name,
						"width": width,
						"gap": distance,
						"score": candidate_score,
						"corridor_rect": corridor_rect
					}

					variants.append(candidate)

			if not variants.is_empty():
				pair_candidates.append({
					"pair_key": pair_key,
					"score": pair_score,
					"variants": variants
				})

	# Ограничиваем число альтернативных пар стен.
	# Максимум: 4 пары × 9 координатных комбинаций.
	pair_candidates.sort_custom(
		func(x: Dictionary, y: Dictionary) -> bool:
			return float(x.score) < float(y.score)
	)

	var selected_pairs := 0

	for pair: Dictionary in pair_candidates:
		if selected_pairs >= 4:
			break

		var variants: Array = pair.variants

		variants.sort_custom(
			func(x: Dictionary, y: Dictionary) -> bool:
				return float(x.score) < float(y.score)
		)

		for candidate: Dictionary in variants:
			options.append(candidate)

		selected_pairs += 1


static func _relation_failure_diagnostics(
	a: Vector2,
	asize: Vector2,
	b: Vector2,
	bsize: Vector2,
	width: float,
	demand: Dictionary
) -> Dictionary:
	var geometry_mode := str(
		demand.get("geometry_mode", "connector")
	).to_lower()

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

	var required_overlap := width + 0.36

	var dx := b.x - a.x
	var dz := b.y - a.y

	var gap_x := absf(dx) - (asize.x + bsize.x) * 0.5
	var gap_z := absf(dz) - (asize.y + bsize.y) * 0.5

	var overlap_x := (
		minf(a.x + asize.x * 0.5, b.x + bsize.x * 0.5)
		- maxf(a.x - asize.x * 0.5, b.x - bsize.x * 0.5)
	)

	var overlap_z := (
		minf(a.y + asize.y * 0.5, b.y + bsize.y * 0.5)
		- maxf(a.y - asize.y * 0.5, b.y - bsize.y * 0.5)
	)

	var x_reason := "eligible"
	if overlap_z < required_overlap:
		x_reason = "insufficient_tangent_overlap"
	elif gap_x < min_gap - EPSILON:
		x_reason = "gap_below_minimum"
	elif gap_x > max_gap + EPSILON:
		x_reason = "gap_above_maximum"

	var z_reason := "eligible"
	if overlap_x < required_overlap:
		z_reason = "insufficient_tangent_overlap"
	elif gap_z < min_gap - EPSILON:
		z_reason = "gap_below_minimum"
	elif gap_z > max_gap + EPSILON:
		z_reason = "gap_above_maximum"

	return {
		"geometry_mode": geometry_mode,
		"required_overlap_m": required_overlap,
		"min_gap_m": min_gap,
		"max_gap_m": max_gap if is_finite(max_gap) else -1.0,
		"max_gap_unbounded": not is_finite(max_gap),
		"gap_x_m": gap_x,
		"gap_z_m": gap_z,
		"overlap_x_m": overlap_x,
		"overlap_z_m": overlap_z,
		"x_axis_result": x_reason,
		"z_axis_result": z_reason,
		"from_center": [a.x, a.y],
		"to_center": [b.x, b.y],
		"from_size": [asize.x, asize.y],
		"to_size": [bsize.x, bsize.y]
	}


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

static func _pair_portal_requirement(
	design: LevelDesignModel,
	transition_demands: Dictionary,
	a: String,
	b: String
) -> float:
	return CollisionSolver.pair_portal_requirement(
		design, transition_demands, a, b
	)


static func _transition_width(demand: Dictionary) -> float:
	return CollisionSolver.transition_width(demand)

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


static func _pair_clearance(
	design: LevelDesignModel,
	transition_demands: Dictionary,
	a: String,
	b: String
) -> float:
	return Relations.pair_clearance(
		design,
		transition_demands,
		a,
		b
	)


static func _projected_extent(size: Vector2, direction: Vector2) -> float:
	return Geometry.projected_extent(size, direction)

static func _space_port(
	center: Vector3,
	size: Vector2,
	side: String,
	offset: float
) -> Vector3:
	return Geometry.space_port(center, size, side, offset)




static func _group_members(
	group_by_space: Dictionary,
	group_id: String
) -> Array[String]:
	return Embedding.group_members(
		group_by_space,
		group_id
	)


static func _unique_values(source: Dictionary) -> Array[String]:
	return Embedding.unique_values(source)


static func _rects_overlap(a: Rect2, b: Rect2) -> bool:
	return Geometry.rects_overlap(a, b)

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
	return Geometry.portal_coordinate_candidates(
		minimum,
		maximum,
		desired
	)

static func _portal_candidate_is_free(
	candidate: Dictionary,
	reservation: Dictionary
) -> bool:
	var from_key := str(candidate.from_key)
	var to_key := str(candidate.to_key)

	var from_coordinate := float(
		candidate.get(
			"from_coordinate",
			candidate.get("port_coordinate", 0.0)
		)
	)

	var to_coordinate := float(
		candidate.get(
			"to_coordinate",
			candidate.get("port_coordinate", 0.0)
		)
	)

	var width := float(candidate.width)

	return (
		_port_coordinate_free(
			from_coordinate,
			width,
			from_key,
			reservation
		)
		and
		_port_coordinate_free(
			to_coordinate,
			width,
			to_key,
			reservation
		)
	)

static func _portal_candidate_block_report(
	candidates: Array,
	reservation: Dictionary
) -> Dictionary:
	var report := {
		"total": candidates.size(),
		"available": 0,
		"blocked_from_only": 0,
		"blocked_to_only": 0,
		"blocked_both": 0,
		"from_keys": {},
		"to_keys": {},
		"reserved": {}
	}

	for candidate_value: Variant in candidates:
		var candidate: Dictionary = candidate_value

		var from_key := str(candidate.from_key)
		var to_key := str(candidate.to_key)

		var from_coordinate := float(
			candidate.get(
				"from_coordinate",
				candidate.get("port_coordinate", 0.0)
			)
		)

		var to_coordinate := float(
			candidate.get(
				"to_coordinate",
				candidate.get("port_coordinate", 0.0)
			)
		)

		var width := float(candidate.width)

		var from_free := _port_coordinate_free(
			from_coordinate,
			width,
			from_key,
			reservation
		)

		var to_free := _port_coordinate_free(
			to_coordinate,
			width,
			to_key,
			reservation
		)

		if from_free and to_free:
			report.available += 1
		elif not from_free and to_free:
			report.blocked_from_only += 1
		elif from_free and not to_free:
			report.blocked_to_only += 1
		else:
			report.blocked_both += 1

		var from_keys: Dictionary = report.from_keys
		var to_keys: Dictionary = report.to_keys

		from_keys[from_key] = int(
			from_keys.get(from_key, 0)
		) + 1

		to_keys[to_key] = int(
			to_keys.get(to_key, 0)
		) + 1

	for key: String in report.from_keys:
		if reservation.has(key):
			report.reserved[key] = reservation[key].duplicate(true)

	for key: String in report.to_keys:
		if reservation.has(key):
			report.reserved[key] = reservation[key].duplicate(true)

	return report

static func _count_available_portal_candidates(
	candidates: Array,
	reservation: Dictionary
) -> int:
	var count := 0

	for candidate_value: Variant in candidates:
		var candidate: Dictionary = candidate_value

		if _portal_candidate_is_free(candidate, reservation):
			count += 1

	return count

static func _assign_portal_relations(
	transition_ids: Array[String],
	candidate_map: Dictionary,
	index: int,
	reservation: Dictionary,
	selected: Dictionary,
	search_state: Dictionary
) -> bool:
	if selected.size() >= transition_ids.size():
		return true

	if int(search_state.nodes) >= int(search_state.max_nodes):
		search_state.exhausted = true
		return false

	var selected_tid := ""
	var selected_available_count := 2147483647
	var selected_initial_count := 2147483647

	for tid: String in transition_ids:
		if selected.has(tid):
			continue

		var candidates: Array = candidate_map[tid]
		var available_count := _count_available_portal_candidates(
			candidates,
			reservation
		)

		if available_count == 0:
			search_state.dead_ends = int(search_state.dead_ends) + 1

			var dead_end_counts: Dictionary = search_state.dead_end_counts
			dead_end_counts[tid] = int(dead_end_counts.get(tid, 0)) + 1

			if selected.size() >= int(search_state.dead_end_depth):
				search_state.dead_end_depth = selected.size()
				search_state.dead_end_transition = tid
				search_state.best_order = (
					search_state.selected_order.duplicate()
				)

			return false

		var initial_count := int(
			search_state.candidate_counts.get(tid, candidates.size())
		)

		var should_select := (
			available_count < selected_available_count
			or (
				available_count == selected_available_count
				and initial_count < selected_initial_count
			)
			or (
				available_count == selected_available_count
				and initial_count == selected_initial_count
				and (
					selected_tid.is_empty()
					or tid < selected_tid
				)
			)
		)

		if should_select:
			selected_tid = tid
			selected_available_count = available_count
			selected_initial_count = initial_count

	if selected_tid.is_empty():
		return false

	var candidates: Array = candidate_map[selected_tid]

	for candidate_value: Variant in candidates:
		if bool(search_state.exhausted):
			return false

		if int(search_state.nodes) >= int(search_state.max_nodes):
			search_state.exhausted = true
			return false

		var candidate: Dictionary = candidate_value

		if not _portal_candidate_is_free(candidate, reservation):
			continue

		search_state.nodes = int(search_state.nodes) + 1

		var from_key := str(candidate.from_key)
		var to_key := str(candidate.to_key)

		var from_coordinate := float(
			candidate.get(
				"from_coordinate",
				candidate.get("port_coordinate", 0.0)
			)
		)

		var to_coordinate := float(
			candidate.get(
				"to_coordinate",
				candidate.get("port_coordinate", 0.0)
			)
		)

		var width := float(candidate.width)

		_reserve_port_value(
			reservation,
			from_key,
			from_coordinate,
			width
		)

		_reserve_port_value(
			reservation,
			to_key,
			to_coordinate,
			width
		)

		selected[selected_tid] = candidate

		var selected_order: Array = search_state.selected_order
		selected_order.append(selected_tid)

		if selected.size() > int(search_state.max_depth):
			search_state.max_depth = selected.size()
			search_state.best_order = selected_order.duplicate()

		var forward_valid := true

		for remaining_tid: String in transition_ids:
			if selected.has(remaining_tid):
				continue

			var remaining_candidates: Array = candidate_map[remaining_tid]

			var remaining_count := _count_available_portal_candidates(
				remaining_candidates,
				reservation
			)

			if remaining_count == 0:
				forward_valid = false

				search_state.forward_prunes = (
					int(search_state.forward_prunes) + 1
				)

				search_state.dead_ends = (
					int(search_state.dead_ends) + 1
				)

				var dead_end_counts: Dictionary = search_state.dead_end_counts
				dead_end_counts[remaining_tid] = (
					int(dead_end_counts.get(remaining_tid, 0)) + 1
				)

				if selected.size() >= int(search_state.dead_end_depth):
					search_state.dead_end_depth = selected.size()
					search_state.dead_end_transition = remaining_tid
					search_state.best_order = selected_order.duplicate()

				var block_report := _portal_candidate_block_report(
					remaining_candidates,
					reservation
				)

				var block_reports: Dictionary = (
					search_state.get("portal_block_reports", {})
				)

				block_reports[remaining_tid] = block_report

				search_state["portal_block_reports"] = block_reports
				search_state["last_portal_block_report"] = {
					"transition_id": remaining_tid,
					"report": block_report
				}

				# Старое поле сохраняется для совместимости
				# с существующими диагностическими потребителями.
				if remaining_tid == "transition_library_to_upper_level_corridor":
					search_state["library_block_report"] = block_report

				break

		if forward_valid:
			if _assign_portal_relations(
				transition_ids,
				candidate_map,
				index + 1,
				reservation,
				selected,
				search_state
			):
				return true

		selected.erase(selected_tid)
		selected_order.pop_back()

		_release_port_value(reservation, to_key)
		_release_port_value(reservation, from_key)

		search_state.backtracks = (
			int(search_state.backtracks) + 1
		)

		if bool(search_state.exhausted):
			return false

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
