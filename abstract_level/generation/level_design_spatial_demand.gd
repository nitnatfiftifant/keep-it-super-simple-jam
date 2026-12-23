extends RefCounted
class_name LevelDesignSpatialDemand

## Converts semantic LevelDesignModel into explicit spatial requirements.
## Does not assign coordinates or modify mission topology.

const SCHEMA_VERSION := 1
const DEFAULT_CIRCULATION_RATIO := 0.18

const DEFAULT_CONNECTOR_MIN_LENGTH := 2.0
const DEFAULT_CONNECTOR_PREFERRED_LENGTH := 3.0


static func build(
	design: LevelDesignModel,
	options: Dictionary = {}
) -> Dictionary:
	var result := {
		"schema_version": SCHEMA_VERSION,
		"level_id": "",
		"start_space_id": str(options.get("start_space_id", "")),
		"spaces": {},
		"transitions": {},
		"source_issues": []
	}

	if design == null:
		_add_issue(
			result,
			"ERROR",
			"SOURCE_MODEL_MISSING",
			"LevelDesignModel отсутствует."
		)
		return result

	result.level_id = design.level_id

	if design.spaces.is_empty():
		_add_issue(
			result,
			"ERROR",
			"SPACES_EMPTY",
			"LevelDesignModel не содержит LevelSpace."
		)
		return result

	# ---------------------------------------------------------
	# 1. Room spatial demands
	# ---------------------------------------------------------

	var space_ids: Array = design.spaces.keys()
	space_ids.sort()

	for space_id_value: Variant in space_ids:
		var space_id := str(space_id_value)
		var source: Dictionary = design.spaces[space_id]

		var role := str(
			source.get("spatial_role", source.get("role", ""))
		).strip_edges().to_lower()

		var preset := _role_preset(role)
		var properties: Variant = source.get("target_properties", {})

		if typeof(properties) != TYPE_DICTIONARY:
			_add_issue(
				result,
				"ERROR",
				"TARGET_PROPERTIES_INVALID",
				"target_properties пространства %s должен быть Dictionary." % space_id
			)
			properties = {}

		var explicit: Variant = properties.get("spatial_demand", {})

		if typeof(explicit) != TYPE_DICTIONARY:
			_add_issue(
				result,
				"ERROR",
				"SPATIAL_DEMAND_INVALID",
				"spatial_demand пространства %s должен быть Dictionary." % space_id
			)
			explicit = {}

		# Explicit requirements override role-based defaults.
		for key: Variant in explicit:
			preset[str(key)] = explicit[key]

		var minimum := float(preset.get("min_area_m2", 25.0))
		var preferred := float(preset.get("target_area_m2", 45.0))
		var maximum := float(preset.get("max_area_m2", 80.0))

		var min_width := float(preset.get("min_width_m", 4.5))
		var min_depth := float(preset.get("min_depth_m", 4.5))

		var clear_height := float(
			preset.get("clear_height_m", 3.0)
		)

		var max_aspect := float(
			preset.get("max_aspect_ratio", 2.5)
		)

		if minimum <= 0.0 or preferred <= 0.0 or maximum <= 0.0:
			_add_issue(
				result,
				"ERROR",
				"AREA_INVALID",
				"Площади пространства %s должны быть положительными." % space_id
			)

		if minimum > preferred or preferred > maximum:
			_add_issue(
				result,
				"ERROR",
				"AREA_RANGE_INVALID",
				"Требуется min_area <= target_area <= max_area для %s." % space_id
			)

		if min_width <= 0.0 or min_depth <= 0.0:
			_add_issue(
				result,
				"ERROR",
				"DIMENSIONS_INVALID",
				"Минимальные размеры пространства %s должны быть положительными." % space_id
			)

		if clear_height < 2.0:
			_add_issue(
				result,
				"ERROR",
				"CLEAR_HEIGHT_INVALID",
				"Высота пространства %s меньше допустимых 2 метров." % space_id
			)

		if max_aspect < 1.0:
			_add_issue(
				result,
				"ERROR",
				"ASPECT_RATIO_INVALID",
				"max_aspect_ratio пространства %s должен быть >= 1." % space_id
			)

		if min_width * min_depth > minimum:
			_add_issue(
				result,
				"WARNING",
				"AREA_BELOW_DIMENSION_BOUND",
				"Минимальная площадь %s меньше произведения минимальных габаритов." % space_id
			)

		var affordances: Array = source.get("affordances", [])

		result.spaces[space_id] = {
			"id": space_id,
			"name": str(source.get("name", space_id)),
			"role": role,
			"quest_location_id": str(
				source.get("quest_location_id", "")
			),
			"place_ids": source.get("place_ids", []).duplicate(true),
			"subplace_ids": source.get("subplace_ids", []).duplicate(true),

			"min_area_m2": minimum,
			"target_area_m2": preferred,
			"max_area_m2": maximum,

			"min_width_m": min_width,
			"min_depth_m": min_depth,
			"clear_height_m": clear_height,
			"max_aspect_ratio": max_aspect,

			"capacity": int(preset.get("capacity", 0)),
			"min_entry_count": int(
				preset.get("min_entry_count", 0)
			),
			"preferred_entry_count": int(
				preset.get("preferred_entry_count", 0)
			),

			"vertical_clearance_m": float(
				preset.get("vertical_clearance_m", clear_height)
			),
			"floor_relation": str(
				preset.get("floor_relation", "any")
			),

			"affordances": affordances.duplicate(true),
			"source_properties": properties.duplicate(true)
		}

	# ---------------------------------------------------------
	# 2. Transition spatial demands
	# ---------------------------------------------------------

	var transition_ids: Array = design.transitions.keys()
	transition_ids.sort()

	for transition_id_value: Variant in transition_ids:
		var transition_id := str(transition_id_value)
		var source: Dictionary = design.transitions[transition_id]

		var from_id := str(source.get("from_space_id", ""))
		var to_id := str(source.get("to_space_id", ""))

		if not result.spaces.has(from_id) or not result.spaces.has(to_id):
			_add_issue(
				result,
				"ERROR",
				"TRANSITION_ENDPOINT_MISSING",
				"Transition %s ссылается на отсутствующее пространство." % transition_id
			)
			continue

		var kind := str(
			source.get("kind", "connection")
		).to_lower()

		var preset := _transition_preset(kind)

		var explicit: Variant = source.get("spatial_demand", {})

		if typeof(explicit) != TYPE_DICTIONARY:
			_add_issue(
				result,
				"ERROR",
				"TRANSITION_SPATIAL_DEMAND_INVALID",
				"spatial_demand Transition %s должен быть Dictionary." % transition_id
			)
			explicit = {}

		# Transition-specific values override kind defaults.
		for key: Variant in explicit:
			preset[str(key)] = explicit[key]

		var geometry_mode := str(
			preset.get("geometry_mode", "connector")
		).to_lower()

		var min_connector_length := float(
			preset.get(
				"min_connector_length_m",
				DEFAULT_CONNECTOR_MIN_LENGTH
			)
		)

		var preferred_connector_length := float(
			preset.get(
				"preferred_connector_length_m",
				DEFAULT_CONNECTOR_PREFERRED_LENGTH
			)
		)

		var transition_demand := {
			"id": transition_id,
			"from_space_id": from_id,
			"to_space_id": to_id,
			"kind": kind,

			"directionality": str(
				source.get("directionality", "bidirectional")
			),

			"route_roles": source.get(
				"route_roles", []
			).duplicate(true),

			"min_width_m": float(
				preset.get("min_width_m", 1.2)
			),

			"preferred_width_m": float(
				preset.get("preferred_width_m", 2.0)
			),

			"min_clear_height_m": float(
				preset.get("min_clear_height_m", 2.4)
			),

			"vertical": bool(
				preset.get("vertical", false)
			),

			"min_vertical_rise_m": float(
				preset.get("min_vertical_rise_m", 0.0)
			),

			"preferred_vertical_rise_m": float(
				preset.get("preferred_vertical_rise_m", 0.0)
			),

			"geometry_mode": geometry_mode,

			"min_connector_length_m": min_connector_length,

			"preferred_connector_length_m": preferred_connector_length
		}

		if transition_demand.min_width_m <= 0.0:
			_add_issue(
				result,
				"ERROR",
				"TRANSITION_WIDTH_INVALID",
				"Некорректная минимальная ширина Transition %s." % transition_id
			)

		if transition_demand.preferred_width_m < transition_demand.min_width_m:
			_add_issue(
				result,
				"ERROR",
				"TRANSITION_WIDTH_RANGE_INVALID",
				"preferred_width меньше min_width у %s." % transition_id
			)

		if transition_demand.min_width_m > 6.0:
			_add_issue(
				result,
				"ERROR",
				"TRANSITION_WIDTH_UNSUPPORTED",
				"Composer пока поддерживает горизонтальные проёмы шириной не более 6 метров: %s." % transition_id
			)

		if transition_demand.preferred_width_m > 6.0:
			_add_issue(
				result,
				"ERROR",
				"TRANSITION_PREFERRED_WIDTH_UNSUPPORTED",
				"preferred_width Transition %s превышает 6 метров." % transition_id
			)

		if not ["connector", "shared_wall"].has(geometry_mode):
			_add_issue(
				result,
				"ERROR",
				"TRANSITION_GEOMETRY_MODE_INVALID",
				"geometry_mode Transition %s должен быть connector или shared_wall." % transition_id
			)

		if not transition_demand.vertical and geometry_mode == "connector":
			if min_connector_length < 1.0:
				_add_issue(
					result,
					"ERROR",
					"CONNECTOR_MIN_LENGTH_INVALID",
					"Минимальная длина соединителя %s должна быть не меньше 1 метра." % transition_id
				)

			if preferred_connector_length < min_connector_length:
				_add_issue(
					result,
					"ERROR",
					"CONNECTOR_LENGTH_RANGE_INVALID",
					"Предпочтительная длина соединителя %s меньше минимальной." % transition_id
				)

		result.transitions[transition_id] = transition_demand

	# ---------------------------------------------------------
	# 3. Topological entry counts and bootstrap portal dimensions
	# ---------------------------------------------------------

	var entry_counts: Dictionary = {}

	for space_id: String in result.spaces:
		entry_counts[space_id] = 0

	for transition: Dictionary in result.transitions.values():
		var from_id := str(transition.get("from_space_id", ""))
		var to_id := str(transition.get("to_space_id", ""))

		if entry_counts.has(from_id):
			entry_counts[from_id] += 1

		if entry_counts.has(to_id):
			entry_counts[to_id] += 1

	# Only provisional QuestLocation macro-spaces receive topology-based
	# dimension expansion. Authored LevelDesign spaces remain unchanged.
	for space_id: String in result.spaces:
		var space_demand: Dictionary = result.spaces[space_id]
		var source_properties: Dictionary = space_demand.get(
			"source_properties",
			{}
		)

		var bootstrap_value: Variant = source_properties.get(
			"bootstrap",
			{}
		)

		if typeof(bootstrap_value) != TYPE_DICTIONARY:
			continue

		var bootstrap: Dictionary = bootstrap_value

		if not bool(bootstrap.get("provisional", false)):
			continue

		if str(bootstrap.get("source", "")) != "quest_location":
			continue

		if str(bootstrap.get("resolution", "")) != "macro_space":
			continue

		# Collect the actual horizontal portal widths incident to this space.
		var portal_widths: Array[float] = []

		for transition_id: String in result.transitions:
			var transition: Dictionary = result.transitions[transition_id]

			if bool(transition.get("vertical", false)):
				continue

			var from_id := str(transition.get("from_space_id", ""))
			var to_id := str(transition.get("to_space_id", ""))

			if from_id != space_id and to_id != space_id:
				continue

			var min_width := float(
				transition.get("min_width_m", 1.2)
			)

			var preferred_width := float(
				transition.get("preferred_width_m", 2.0)
			)

			# Match the supported Composer portal width range.
			var portal_width := clampf(
				preferred_width,
				min_width,
				6.0
			)

			portal_widths.append(portal_width)

		portal_widths.sort()
		portal_widths.reverse()

		if portal_widths.is_empty():
			continue

		# Estimate a feasible distribution over four room walls.
		# Largest portals are assigned first to the currently least-loaded wall.
		var wall_loads: Array[float] = [0.0, 0.0, 0.0, 0.0]
		var wall_counts: Array[int] = [0, 0, 0, 0]

		for portal_width: float in portal_widths:
			var target_wall := 0
			var smallest_load := INF

			for wall_index: int in range(4):
				var current_load := wall_loads[wall_index]

				if wall_counts[wall_index] > 0:
					current_load += 0.35 * wall_counts[wall_index]
					current_load += 0.36

				if current_load < smallest_load:
					smallest_load = current_load
					target_wall = wall_index

			wall_loads[target_wall] += portal_width
			wall_counts[target_wall] += 1

		# V3 requires:
		# - 0.35m between portal centers beyond half-widths;
		# - 0.18m clearance at each end of the available wall segment.
		var required_wall_length := 0.0

		for wall_index: int in range(4):
			var portal_count := wall_counts[wall_index]

			if portal_count == 0:
				continue

			var spacing_length := float(
				maxi(0, portal_count - 1)
			) * 0.35

			var edge_clearance := 0.36

			var wall_length := (
				wall_loads[wall_index]
				+ spacing_length
				+ edge_clearance
			)

			required_wall_length = maxf(
				required_wall_length,
				wall_length
			)

		var old_min_width := float(
			space_demand.get("min_width_m", 0.0)
		)

		var old_min_depth := float(
			space_demand.get("min_depth_m", 0.0)
		)

		var old_min_area := float(
			space_demand.get("min_area_m2", 0.0)
		)

		var old_target_area := float(
			space_demand.get("target_area_m2", 0.0)
		)

		var old_max_area := float(
			space_demand.get("max_area_m2", 0.0)
		)

		# Either pair of opposite walls may receive multiple portals.
		# Without knowing their final orientation, reserve the required
		# wall length on both room axes.
		var adjusted_width := maxf(
			old_min_width,
			required_wall_length
		)

		var adjusted_depth := maxf(
			old_min_depth,
			required_wall_length
		)

		var dimension_area_floor := (
			adjusted_width * adjusted_depth
		)

		var adjusted_min_area := maxf(
			old_min_area,
			dimension_area_floor
		)

		var adjusted_target_area := maxf(
			old_target_area,
			adjusted_min_area
		)

		# Bootstrap role presets are provisional. Their area ceiling must
		# not contradict the topology-derived minimum dimensions.
		var adjusted_max_area := maxf(
			old_max_area,
			adjusted_target_area
		)

		space_demand["min_width_m"] = adjusted_width
		space_demand["min_depth_m"] = adjusted_depth

		space_demand["min_area_m2"] = adjusted_min_area
		space_demand["target_area_m2"] = adjusted_target_area
		space_demand["max_area_m2"] = adjusted_max_area

		space_demand["topological_entry_count"] = entry_counts[space_id]
		space_demand["horizontal_portal_count"] = portal_widths.size()

		space_demand["required_portal_wall_length_m"] = (
			required_wall_length
		)

		space_demand["estimated_portal_wall_loads_m"] = (
			wall_loads.duplicate()
		)

		space_demand["portal_widths_m"] = (
			portal_widths.duplicate()
		)

		space_demand["bootstrap_original_max_area_m2"] = old_max_area

		var dimensions_changed := (
			adjusted_width > old_min_width
			or adjusted_depth > old_min_depth
			or adjusted_min_area > old_min_area
			or adjusted_max_area > old_max_area
		)

		space_demand["bootstrap_dimension_adjusted"] = dimensions_changed

		if dimensions_changed:
			_add_issue(
				result,
				"WARNING",
				"BOOTSTRAP_PORTAL_DIMENSIONS_EXPANDED",
				"Bootstrap-пространство %s: минимальные габариты %.2f x %.2f м, горизонтальных порталов: %d. Размер увеличен по оценке размещения порталов." % [
					space_id,
					adjusted_width,
					adjusted_depth,
					portal_widths.size()
				]
			)

		result.spaces[space_id] = space_demand
	return result


static func analyze(
	demand: Dictionary,
	options: Dictionary = {}
) -> Dictionary:
	var report := {
		"status": "NOT_ANALYZED",
		"space_count": 0,
		"transition_count": 0,
		"vertical_transition_count": 0,

		"minimum_room_area_m2": 0.0,
		"preferred_room_area_m2": 0.0,
		"estimated_circulation_area_m2": 0.0,

		"estimated_minimum_total_area_m2": 0.0,
		"estimated_preferred_total_area_m2": 0.0,

		"floor_area_budget_m2": 0.0,
		"available_floor_count": 0,
		"estimated_required_floor_count": 0,

		"reachable_space_count": 0,
		"unreachable_space_ids": [],

		"errors": [],
		"warnings": [],

		"limitations": [
			"Оценка не является физическим размещением помещений.",
			"Оценка не доказывает геометрическую проходимость переходов.",
			"Площадь циркуляции рассчитывается как приближение, а не сумма геометрии коридоров.",
			"Количество этажей является нижней оценкой по вертикальным требованиям."
		]
	}

	if int(demand.get("schema_version", 0)) != SCHEMA_VERSION:
		report.errors.append(
			"Неподдерживаемая версия Spatial Demand."
		)
		report.status = "INFEASIBLE"
		return report

	var spaces: Dictionary = demand.get("spaces", {})
	var transitions: Dictionary = demand.get("transitions", {})

	report.space_count = spaces.size()
	report.transition_count = transitions.size()

	if spaces.is_empty():
		report.errors.append("Нет пространственных требований.")
		report.status = "INFEASIBLE"
		return report

	for issue_value: Variant in demand.get("source_issues", []):
		if typeof(issue_value) != TYPE_DICTIONARY:
			continue

		var issue: Dictionary = issue_value
		var message := str(
			issue.get("message", "Unknown issue")
		)

		if str(issue.get("severity", "ERROR")) == "ERROR":
			report.errors.append(message)
		else:
			report.warnings.append(message)

	# ---------------------------------------------------------
	# Connectivity
	# ---------------------------------------------------------

	var adjacency: Dictionary = {}

	for space_id: String in spaces:
		adjacency[space_id] = []

	for transition_id: String in transitions:
		var transition: Dictionary = transitions[transition_id]

		var from_id := str(
			transition.get("from_space_id", "")
		)

		var to_id := str(
			transition.get("to_space_id", "")
		)

		if not adjacency.has(from_id) or not adjacency.has(to_id):
			report.errors.append(
				"Transition %s имеет некорректные концы." % transition_id
			)
			continue

		adjacency[from_id].append(to_id)

		if str(
			transition.get("directionality", "bidirectional")
		) == "bidirectional":
			adjacency[to_id].append(from_id)

		if bool(transition.get("vertical", false)):
			report.vertical_transition_count += 1

	# ---------------------------------------------------------
	# Area requirements
	# ---------------------------------------------------------

	var minimum_area := 0.0
	var preferred_area := 0.0

	for space_id: String in spaces:
		var space: Dictionary = spaces[space_id]

		var min_value := float(
			space.get("min_area_m2", 0.0)
		)

		var preferred_value := float(
			space.get("target_area_m2", 0.0)
		)

		var max_value := float(
			space.get("max_area_m2", 0.0)
		)

		if min_value <= 0.0 or preferred_value <= 0.0 or max_value <= 0.0:
			report.errors.append(
				"Некорректные площади пространства %s." % space_id
			)
			continue

		if min_value > preferred_value or preferred_value > max_value:
			report.errors.append(
				"Нарушен диапазон площадей пространства %s." % space_id
			)
			continue

		minimum_area += min_value
		preferred_area += preferred_value

	report.minimum_room_area_m2 = minimum_area
	report.preferred_room_area_m2 = preferred_area

	# Circulation remains a broad area estimate.
	var circulation_ratio := maxf(
		0.0,
		float(
			options.get(
				"circulation_ratio",
				DEFAULT_CIRCULATION_RATIO
			)
		)
	)

	var minimum_circulation := minimum_area * circulation_ratio
	var preferred_circulation := preferred_area * circulation_ratio

	report.estimated_circulation_area_m2 = preferred_circulation

	report.estimated_minimum_total_area_m2 = (
		minimum_area + minimum_circulation
	)

	report.estimated_preferred_total_area_m2 = (
		preferred_area + preferred_circulation
	)

	# ---------------------------------------------------------
	# Reachability
	# ---------------------------------------------------------

	var start_id := str(
		options.get(
			"start_space_id",
			demand.get("start_space_id", "")
		)
	)

	if not adjacency.has(start_id):
		report.errors.append(
			"Не задана корректная стартовая область."
		)
	else:
		var visited: Dictionary = {
			start_id: true
		}

		var queue: Array[String] = [start_id]
		var cursor := 0

		while cursor < queue.size():
			var current := queue[cursor]
			cursor += 1

			for neighbor: String in adjacency[current]:
				if visited.has(neighbor):
					continue

				visited[neighbor] = true
				queue.append(neighbor)

		report.reachable_space_count = visited.size()

		for space_id: String in spaces:
			if not visited.has(space_id):
				report.unreachable_space_ids.append(space_id)

		if not report.unreachable_space_ids.is_empty():
			report.errors.append(
				"Из стартового пространства недостижимы: %s." % str(
					report.unreachable_space_ids
				)
			)

	# ---------------------------------------------------------
	# Minimum floor estimate
	# ---------------------------------------------------------

	var minimum_vertical_floors := 1

	for transition_id: String in transitions:
		var transition: Dictionary = transitions[transition_id]
		var kind := str(
			transition.get("kind", "")
		).to_lower()

		if (
			kind.contains("stair")
			or kind.contains("elevator")
			or kind.contains("lift")
			or bool(transition.get("vertical", false))
		):
			minimum_vertical_floors = 2
			break

	if minimum_vertical_floors == 1:
		for space_id: String in spaces:
			var space: Dictionary = spaces[space_id]

			var floor_relation := str(
				space.get("floor_relation", "")
			).to_lower()

			if floor_relation == "elevated":
				minimum_vertical_floors = 2
				break

	var floor_budget := float(
		options.get("floor_area_budget_m2", 0.0)
	)

	var available_floors := int(
		options.get("available_floor_count", 1)
	)

	report.floor_area_budget_m2 = floor_budget
	report.available_floor_count = available_floors

	var area_required_floors := 1

	if floor_budget > 0.0:
		if available_floors <= 0:
			report.errors.append(
				"available_floor_count должен быть положительным."
			)
		else:
			area_required_floors = ceili(
				report.estimated_minimum_total_area_m2 / floor_budget
			)
	else:
		report.warnings.append(
			"Бюджет площади не задан. Оценка вместимости не ограничена."
		)

	report.estimated_required_floor_count = maxi(
		minimum_vertical_floors,
		area_required_floors
	)

	if (
		floor_budget > 0.0
		and available_floors > 0
		and report.estimated_required_floor_count > available_floors
	):
		report.errors.append(
			"Пространственные требования превышают доступный бюджет этажей или площади."
		)

	if not report.errors.is_empty():
		report.status = "INFEASIBLE"
	elif not report.warnings.is_empty():
		report.status = "FEASIBLE_WITH_WARNINGS"
	else:
		report.status = "FEASIBLE"

	return report


static func _role_preset(role: String) -> Dictionary:
	if role.contains("atrium") or role.contains("main_hall") or role.contains("hub"):
		return {
			"min_area_m2": 90.0,
			"target_area_m2": 150.0,
			"max_area_m2": 260.0,
			"min_width_m": 9.0,
			"min_depth_m": 8.0,
			"clear_height_m": 5.5,
			"max_aspect_ratio": 2.0,
			"capacity": 20,
			"min_entry_count": 2,
			"preferred_entry_count": 3,
			"floor_relation": "potentially_multilevel"
		}

	if role.contains("combat") or role.contains("arena"):
		return {
			"min_area_m2": 70.0,
			"target_area_m2": 110.0,
			"max_area_m2": 190.0,
			"min_width_m": 8.0,
			"min_depth_m": 8.0,
			"clear_height_m": 4.0,
			"max_aspect_ratio": 1.8,
			"capacity": 12,
			"min_entry_count": 2,
			"preferred_entry_count": 3,
			"floor_relation": "any"
		}

	if role.contains("gallery") or role.contains("overlook"):
		return {
			"min_area_m2": 25.0,
			"target_area_m2": 50.0,
			"max_area_m2": 100.0,
			"min_width_m": 5.0,
			"min_depth_m": 5.0,
			"clear_height_m": 3.2,
			"max_aspect_ratio": 3.0,
			"capacity": 6,
			"min_entry_count": 1,
			"preferred_entry_count": 2,
			"floor_relation": "elevated"
		}

	if role.contains("corridor") or role.contains("passage"):
		return {
			"min_area_m2": 12.0,
			"target_area_m2": 20.0,
			"max_area_m2": 45.0,
			"min_width_m": 2.4,
			"min_depth_m": 4.0,
			"clear_height_m": 2.8,
			"max_aspect_ratio": 8.0,
			"capacity": 4,
			"min_entry_count": 2,
			"preferred_entry_count": 2,
			"floor_relation": "any"
		}

	if role.contains("objective") or role.contains("control") or role.contains("laboratory"):
		return {
			"min_area_m2": 35.0,
			"target_area_m2": 60.0,
			"max_area_m2": 110.0,
			"min_width_m": 5.5,
			"min_depth_m": 5.5,
			"clear_height_m": 3.2,
			"max_aspect_ratio": 2.0,
			"capacity": 8,
			"min_entry_count": 1,
			"preferred_entry_count": 2,
			"floor_relation": "any"
		}

	return {
		"min_area_m2": 25.0,
		"target_area_m2": 45.0,
		"max_area_m2": 85.0,
		"min_width_m": 4.5,
		"min_depth_m": 4.5,
		"clear_height_m": 3.0,
		"max_aspect_ratio": 2.5,
		"capacity": 6,
		"min_entry_count": 1,
		"preferred_entry_count": 2,
		"floor_relation": "any"
	}


static func _transition_preset(kind: String) -> Dictionary:
	var common := {
		"geometry_mode": "connector",
		"min_connector_length_m": DEFAULT_CONNECTOR_MIN_LENGTH,
		"preferred_connector_length_m": DEFAULT_CONNECTOR_PREFERRED_LENGTH
	}

	if kind.contains("stair") or kind.contains("ladder"):
		common.merge({
			"min_width_m": 1.2,
			"preferred_width_m": 1.8,
			"min_clear_height_m": 2.2,
			"vertical": true,
			"min_vertical_rise_m": 2.4,
			"preferred_vertical_rise_m": 3.6
		}, true)
		return common

	if kind.contains("elevator") or kind.contains("lift"):
		common.merge({
			"min_width_m": 1.6,
			"preferred_width_m": 2.2,
			"min_clear_height_m": 2.4,
			"vertical": true,
			"min_vertical_rise_m": 2.4,
			"preferred_vertical_rise_m": 4.0
		}, true)
		return common

	if kind.contains("ramp"):
		common.merge({
			"min_width_m": 1.5,
			"preferred_width_m": 2.0,
			"min_clear_height_m": 2.4,
			"vertical": true,
			"min_vertical_rise_m": 0.3,
			"preferred_vertical_rise_m": 1.0
		}, true)
		return common

	if kind.contains("open_passage"):
		common.merge({
			"min_width_m": 2.0,
			"preferred_width_m": 3.0,
			"min_clear_height_m": 2.6,
			"vertical": false
		}, true)
		return common

	if kind.contains("corridor"):
		common.merge({
			"min_width_m": 1.8,
			"preferred_width_m": 2.4,
			"min_clear_height_m": 2.4,
			"vertical": false
		}, true)
		return common

	common.merge({
		"min_width_m": 1.2,
		"preferred_width_m": 1.8,
		"min_clear_height_m": 2.4,
		"vertical": false
	}, true)

	return common


static func _add_issue(
	target: Dictionary,
	severity: String,
	code: String,
	message: String
) -> void:
	target.source_issues.append({
		"severity": severity,
		"code": code,
		"message": message
	})
