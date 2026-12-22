extends RefCounted
class_name LevelDesignSpatialComposer

## Orthogonal room-graph embedding for Architectural Layout v1.
##
## Horizontal transitions may be represented as:
## - connector: two room ports joined by a separate corridor segment;
## - shared_wall: legacy direct adjacency with a shared wall opening.
##
## Vertical transitions become stair transitions.
## Cycles remain geometric constraints and are never silently discarded.

const SCHEMA_VERSION := 1

const FLOOR_HEIGHT_MIN := 4.0
const WALL_THICKNESS := 0.22
const FLOOR_THICKNESS := 0.28
const WALL_HEIGHT_DEFAULT := 3.2
const MIN_ROOM_SIZE := 3.0
const STAIR_WIDTH_DEFAULT := 1.8

const CONNECTOR_LENGTH_DEFAULT := 3.0
const CONNECTOR_MIN_LENGTH_DEFAULT := 2.0

const EPSILON := 0.05

const TANGENT_OFFSETS := [
	0.0,
	1.5,
	-1.5,
	3.0,
	-3.0,
	4.5,
	-4.5,
	6.0,
	-6.0
]


static func compose(
	design: LevelDesignModel,
	demand: Dictionary,
	options: Dictionary = {}
) -> Dictionary:
	var result := {
		"success": false,
		"layout": {},
		"issues": [],
		"floor_count": 0,
		"diagnostics": {}
	}

	if design == null:
		_error(result, "LevelDesignModel отсутствует.")
		return result

	if int(demand.get("schema_version", 0)) != 1:
		_error(result, "Некорректная версия Spatial Demand.")
		return result

	var demands: Dictionary = demand.get("spaces", {})
	var transition_demands: Dictionary = demand.get("transitions", {})

	if design.spaces.is_empty() or demands.size() != design.spaces.size():
		_error(
			result,
			"Spatial Demand не соответствует набору LevelSpace."
		)
		return result

	for issue_value: Variant in demand.get("source_issues", []):
		if typeof(issue_value) != TYPE_DICTIONARY:
			continue

		var issue: Dictionary = issue_value

		if str(issue.get("severity", "ERROR")).to_upper() == "ERROR":
			_error(
				result,
				str(issue.get("message", "Ошибка Spatial Demand."))
			)

	for sid: String in design.spaces:
		if not demands.has(sid):
			_error(
				result,
				"Отсутствует Spatial Demand для %s." % sid
			)

	for tid: String in design.transitions:
		if not transition_demands.has(tid):
			_error(
				result,
				"Отсутствует Spatial Demand для Transition %s." % tid
			)

	if not result.issues.is_empty():
		return result

	var start_id := str(
		options.get(
			"start_space_id",
			demand.get("start_space_id", "")
		)
	)

	if not design.spaces.has(start_id):
		_error(
			result,
			"Стартовое пространство не найдено: %s." % start_id
		)
		return result

	var transition_ids: Array = design.transitions.keys()
	transition_ids.sort()

	# ---------------------------------------------------------
	# Normalize transition demands.
	# ---------------------------------------------------------

	var normalized_transition_demands: Dictionary = {}

	for raw_tid: Variant in transition_ids:
		var tid := str(raw_tid)
		var td: Dictionary = transition_demands[tid].duplicate(true)

		td["geometry_mode"] = str(
			td.get("geometry_mode", "connector")
		).to_lower()

		td["min_connector_length_m"] = float(
			td.get(
				"min_connector_length_m",
				CONNECTOR_MIN_LENGTH_DEFAULT
			)
		)

		td["preferred_connector_length_m"] = float(
			td.get(
				"preferred_connector_length_m",
				CONNECTOR_LENGTH_DEFAULT
			)
		)

		if not ["connector", "shared_wall"].has(td.geometry_mode):
			_error(
				result,
				"Неизвестный geometry_mode у Transition %s." % tid
			)

		if float(td.get("min_width_m", 1.2)) > 6.0:
			_error(
				result,
				"Минимальная ширина Transition %s превышает лимит 6 м." % tid
			)

		if float(td.get("preferred_width_m", 2.0)) > 6.0:
			_error(
				result,
				"Предпочтительная ширина Transition %s превышает лимит 6 м." % tid
			)

		if (
			not bool(td.get("vertical", false))
			and str(td.geometry_mode) == "connector"
		):
			if float(td.min_connector_length_m) < 1.0:
				_error(
					result,
					"Минимальная длина Connector у %s меньше 1 м." % tid
				)

			if (
				float(td.preferred_connector_length_m)
				< float(td.min_connector_length_m)
			):
				_error(
					result,
					"Некорректный диапазон длины Connector у %s." % tid
				)

		normalized_transition_demands[tid] = td

	if not result.issues.is_empty():
		return result

	transition_demands = normalized_transition_demands

	# ---------------------------------------------------------
	# Build physical adjacency.
	#
	# Directionality is a gameplay/mission property.
	# Physical topology remains connected in both directions.
	# ---------------------------------------------------------

	var adjacency: Dictionary = {}

	var ordered_space_ids: Array = design.spaces.keys()
	ordered_space_ids.sort()

	for sid: String in ordered_space_ids:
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

		adjacency[a].append(tid)
		adjacency[b].append(tid)

	if not result.issues.is_empty():
		return result

	# ---------------------------------------------------------
	# Calculate room dimensions.
	# ---------------------------------------------------------

	var room_sizes: Dictionary = {}

	for sid: String in ordered_space_ids:
		var room_size := _calculate_room_size(demands[sid])

		if room_size == Vector2.ZERO:
			_error(
				result,
				"Невозможно подобрать размеры пространства %s: min_area=%s, target_area=%s, max_area=%s, min_width=%s, min_depth=%s, max_aspect=%s." % [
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

	# ---------------------------------------------------------
	# Assign floor indices.
	#
	# The declared from_space -> to_space direction is considered
	# upward for vertical transitions.
	# ---------------------------------------------------------

	var floor_by_space: Dictionary = {
		start_id: 0
	}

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

			var delta := 0

			if bool(td.get("vertical", false)):
				delta = 1 if a == current else -1

			var proposed := int(floor_by_space[current]) + delta

			if floor_by_space.has(neighbor):
				if int(floor_by_space[neighbor]) != proposed:
					_error(
						result,
						"Противоречивые этажи в цикле через Transition %s (%s -> %s)." % [
							tid,
							current,
							neighbor
						]
					)
			else:
				floor_by_space[neighbor] = proposed
				queue.append(neighbor)

	if floor_by_space.size() != design.spaces.size():
		_error(
			result,
			"Топология несвязна: часть LevelSpace недостижима от старта."
		)
		return result

	if not result.issues.is_empty():
		return result

	var min_floor := 0

	for sid: String in floor_by_space:
		min_floor = mini(
			min_floor,
			int(floor_by_space[sid])
		)

	for sid: String in floor_by_space:
		floor_by_space[sid] = (
			int(floor_by_space[sid]) - min_floor
		)

	# ---------------------------------------------------------
	# Floor height
	# ---------------------------------------------------------

	var max_clearance := WALL_HEIGHT_DEFAULT

	for sid: String in demands:
		max_clearance = maxf(
			max_clearance,
			float(
				demands[sid].get(
					"clear_height_m",
					WALL_HEIGHT_DEFAULT
				)
			)
		)

	var floor_height := maxf(
		FLOOR_HEIGHT_MIN,
		float(
			options.get(
				"floor_height_m",
				max_clearance + 0.6
			)
		)
	)

	# ---------------------------------------------------------
	# Spatial embedding with backtracking.
	# ---------------------------------------------------------

	var centers: Dictionary = {
		start_id: Vector3.ZERO
	}

	var placed: Dictionary = {
		start_id: true
	}

	var state := {
		"attempts": 0,
		"max_attempts": int(
			options.get("max_layout_attempts", 12000)
		),
		"rejection_counts": {
			"no_candidate_positions": 0,
			"room_overlap": 0,
			"vertical_alignment": 0,
			"connector_relation": 0,
			"connector_blocked_by_room": 0,
			"connector_crossing_existing": 0,
			"connector_crossing_candidate": 0,
			"shared_port": 0
		},
		"first_expansion": {}
	}

	var solved := _search_embedding(
		design,
		transition_demands,
		adjacency,
		room_sizes,
		floor_by_space,
		centers,
		placed,
		state
	)

	result.diagnostics = {
		"search_attempts": int(state.attempts),
		"search_limit": int(state.max_attempts),
		"placed_spaces": centers.size(),
		"rejection_counts": state.rejection_counts.duplicate(true),
		"first_expansion": state.first_expansion.duplicate(true)
	}

	if not solved:
		_error(
			result,
			"Не найдено ортогональное размещение без пересечений, сохраняющее все связи. Попыток: %d." % int(state.attempts)
		)
		return result

	# ---------------------------------------------------------
	# Construct layout model.
	# ---------------------------------------------------------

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
		"anchor_positions": {}
	}

	for sid: String in ordered_space_ids:
		var center: Vector3 = centers[sid]
		var size: Vector2 = room_sizes[sid]

		var floor_y := (
			float(floor_by_space[sid]) * floor_height
		)

		layout.spaces.append({
			"space_id": sid,
			"center": [
				center.x,
				floor_y,
				center.z
			],
			"size": [
				size.x,
				size.y
			]
		})

		layout.wall_height_by_space[sid] = maxf(
			WALL_HEIGHT_DEFAULT,
			float(
				demands[sid].get(
					"clear_height_m",
					WALL_HEIGHT_DEFAULT
				)
			)
		)

	# ---------------------------------------------------------
	# Convert transitions into physical geometry.
	# ---------------------------------------------------------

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
			var run := minf(
				6.0,
				minf(
					minf(from_size.x, from_size.y),
					minf(to_size.x, to_size.y)
				) - 1.0
			)

			if run < 2.0:
				_error(
					result,
					"Недостаточно места для лестницы %s." % tid
				)
				continue

			var stair_width := clampf(
				float(
					td.get(
						"preferred_width_m",
						STAIR_WIDTH_DEFAULT
					)
				),
				1.2,
				2.4
			)

			var low_to_high := to_floor > from_floor

			var start_x := (
				from_center.x - run * 0.5
				if low_to_high
				else from_center.x + run * 0.5
			)

			var end_x := (
				to_center.x + run * 0.5
				if low_to_high
				else to_center.x - run * 0.5
			)

			var start := Vector3(
				start_x,
				float(from_floor) * floor_height,
				from_center.z
			)

			var finish := Vector3(
				end_x,
				float(to_floor) * floor_height,
				to_center.z
			)

			var rise := absf(finish.y - start.y)

			var steps := maxi(
				3,
				ceili(rise / 0.19)
			)

			layout.vertical_transitions.append({
				"transition_id": tid,
				"start": [
					start.x,
					start.y,
					start.z
				],
				"end": [
					finish.x,
					finish.y,
					finish.z
				],
				"width": stair_width,
				"steps": steps
			})

			var upper_id := (
				from_id
				if from_floor > to_floor
				else to_id
			)

			var upper_center: Vector3 = centers[upper_id]

			layout.floor_openings.append({
				"opening_id": "stairwell_%s" % tid,
				"space_id": upper_id,
				"center_xz": [
					upper_center.x,
					upper_center.z
				],
				"size": [
					run + 0.4,
					stair_width + 0.4
				],
				"transition_id": tid
			})

			continue

		var width := _transition_width(td)

		var relation: Dictionary

		var geometry_mode := str(
			td.get("geometry_mode", "connector")
		)

		if geometry_mode == "connector":
			relation = _connector_relation(
				from_center,
				from_size,
				to_center,
				to_size,
				width,
				float(td.get("min_connector_length_m", 2.0)),
				float(
					td.get(
						"preferred_connector_length_m",
						CONNECTOR_LENGTH_DEFAULT
					)
				)
			)
		else:
			relation = _shared_port(
				from_center,
				from_size,
				to_center,
				to_size,
				width
			)

		if not bool(relation.get("valid", false)):
			_error(
				result,
				"Невозможно разместить горизонтальный Transition %s с заданными требованиями." % tid
			)
			continue

		var transition_layout := {
			"transition_id": tid,

			"from_side": str(relation.from_side),
			"to_side": str(relation.to_side),

			"from_offset": float(relation.from_offset),
			"to_offset": float(relation.to_offset),

			"width": width,
			"height": minf(2.5, WALL_HEIGHT_DEFAULT - 0.1)
		}

		if geometry_mode == "connector":
			var connector_id := "connector_%s" % tid

			var from_base_y := (
				float(from_floor) * floor_height
			)

			var to_base_y := (
				float(to_floor) * floor_height
			)

			var connector_start := _space_port(
				Vector3(
					from_center.x,
					from_base_y,
					from_center.z
				),
				from_size,
				str(relation.from_side),
				float(relation.from_offset)
			)

			var connector_end := _space_port(
				Vector3(
					to_center.x,
					to_base_y,
					to_center.z
				),
				to_size,
				str(relation.to_side),
				float(relation.to_offset)
			)

			var connector_wall_height := minf(
				float(layout.wall_height_by_space[from_id]),
				float(layout.wall_height_by_space[to_id])
			)

			layout.connectors.append({
				"connector_id": connector_id,
				"transition_id": tid,

				"start": [
					connector_start.x,
					connector_start.y,
					connector_start.z
				],

				"end": [
					connector_end.x,
					connector_end.y,
					connector_end.z
				],

				"width": width,
				"wall_height": connector_wall_height
			})

			transition_layout["connector_id"] = connector_id

		layout.transitions.append(transition_layout)

	if not result.issues.is_empty():
		return result

	# ---------------------------------------------------------
	# Atrium floor void
	# ---------------------------------------------------------

	for raw_tid: Variant in transition_ids:
		var tid := str(raw_tid)
		var td: Dictionary = transition_demands[tid]

		if not bool(td.get("vertical", false)):
			continue

		var tr: Dictionary = design.transitions[tid]

		var a := str(tr.from_space_id)
		var b := str(tr.to_space_id)

		var lower_id := (
			a
			if int(floor_by_space[a]) < int(floor_by_space[b])
			else b
		)

		var upper_id := b if lower_id == a else a

		var lower_role := str(
			design.spaces[lower_id].get(
				"spatial_role",
				design.spaces[lower_id].get("role", "")
			)
		).to_lower()

		var upper_role := str(
			design.spaces[upper_id].get(
				"spatial_role",
				design.spaces[upper_id].get("role", "")
			)
		).to_lower()

		if (
			(
				lower_role.contains("atrium")
				or lower_role.contains("main_hall")
				or lower_role.contains("hub")
			)
			and upper_role.contains("gallery")
		):
			var upper_center: Vector3 = centers[upper_id]
			var upper_size: Vector2 = room_sizes[upper_id]

			layout.floor_openings.append({
				"opening_id": "atrium_void",
				"space_id": upper_id,
				"center_xz": [
					upper_center.x,
					upper_center.z + minf(2.5, upper_size.y * 0.28)
				],
				"size": [1.8, 1.8]
			})

	# ---------------------------------------------------------
	# Spawn, landmarks and anchors
	# ---------------------------------------------------------

	var spawn: Vector3 = centers[start_id]

	layout.player_spawn = [
		spawn.x,
		float(floor_by_space[start_id]) * floor_height + 0.1,
		spawn.z
	]

	for landmark_id: String in design.landmarks:
		var sid := str(
			design.landmarks[landmark_id].get("space_id", "")
		)

		if centers.has(sid):
			var p: Vector3 = centers[sid]

			layout.landmark_positions[landmark_id] = [
				p.x,
				float(floor_by_space[sid]) * floor_height + 1.5,
				p.z
			]

	for placement_id: String in design.event_placements:
		var placement: Dictionary = design.event_placements[placement_id]

		var anchor_id := str(
			placement.get("anchor_id", "")
		)

		var sid := str(
			placement.get("space_id", "")
		)

		if not anchor_id.is_empty() and centers.has(sid):
			var p: Vector3 = centers[sid]

			layout.anchor_positions[anchor_id] = {
				"position": [
					p.x,
					float(floor_by_space[sid]) * floor_height + 1.0,
					p.z
				]
			}

	result.layout = layout

	result.floor_count = 1

	for sid: String in floor_by_space:
		result.floor_count = maxi(
			int(result.floor_count),
			int(floor_by_space[sid]) + 1
		)

	result.diagnostics["connector_count"] = layout.connectors.size()
	result.diagnostics["room_count"] = layout.spaces.size()

	result.success = true
	return result


# =============================================================
# BACKTRACKING EMBEDDING
# =============================================================

static func _search_embedding(
	design: LevelDesignModel,
	transition_demands: Dictionary,
	adjacency: Dictionary,
	room_sizes: Dictionary,
	floor_by_space: Dictionary,
	centers: Dictionary,
	placed: Dictionary,
	state: Dictionary
) -> bool:
	if placed.size() == design.spaces.size():
		return true

	if int(state.attempts) >= int(state.max_attempts):
		return false

	var ordered_ids: Array = design.spaces.keys()
	ordered_ids.sort()

	var chosen_id := ""
	var best_links := -1

	for sid: String in ordered_ids:
		if placed.has(sid):
			continue

		var linked := 0

		for raw_tid: Variant in adjacency[sid]:
			var tr: Dictionary = design.transitions[str(raw_tid)]

			var other := (
				str(tr.to_space_id)
				if str(tr.from_space_id) == sid
				else str(tr.from_space_id)
			)

			if placed.has(other):
				linked += 1

		if linked > best_links:
			best_links = linked
			chosen_id = sid

	if chosen_id.is_empty() or best_links <= 0:
		return false

	var candidates := _candidate_positions(
		chosen_id,
		design,
		transition_demands,
		adjacency,
		room_sizes,
		floor_by_space,
		centers,
		placed
	)

	if state.first_expansion.is_empty():
		var linked_transitions: Array[String] = []

		for raw_tid: Variant in adjacency[chosen_id]:
			var tid := str(raw_tid)
			var tr: Dictionary = design.transitions[tid]

			var other := (
				str(tr.to_space_id)
				if str(tr.from_space_id) == chosen_id
				else str(tr.from_space_id)
			)

			if placed.has(other):
				linked_transitions.append(tid)

		state.first_expansion = {
			"space_id": chosen_id,
			"linked_transitions": linked_transitions,
			"candidate_positions": candidates.size(),
			"room_size": [
				room_sizes[chosen_id].x,
				room_sizes[chosen_id].y
			]
		}

	if candidates.is_empty():
		_record_rejection(state, "no_candidate_positions")
		return false

	for candidate: Vector2 in candidates:
		state.attempts = int(state.attempts) + 1

		if int(state.attempts) > int(state.max_attempts):
			return false

		if not _candidate_valid(
			chosen_id,
			candidate,
			design,
			transition_demands,
			adjacency,
			room_sizes,
			floor_by_space,
			centers,
			placed,
			state
		):
			continue

		centers[chosen_id] = Vector3(
			candidate.x,
			0.0,
			candidate.y
		)

		placed[chosen_id] = true

		if _search_embedding(
			design,
			transition_demands,
			adjacency,
			room_sizes,
			floor_by_space,
			centers,
			placed,
			state
		):
			return true

		centers.erase(chosen_id)
		placed.erase(chosen_id)

	return false


static func _candidate_positions(
	sid: String,
	design: LevelDesignModel,
	transition_demands: Dictionary,
	adjacency: Dictionary,
	room_sizes: Dictionary,
	floor_by_space: Dictionary,
	centers: Dictionary,
	placed: Dictionary
) -> Array[Vector2]:
	var candidates: Array[Vector2] = []
	var seen: Dictionary = {}

	var own_size: Vector2 = room_sizes[sid]

	for raw_tid: Variant in adjacency[sid]:
		var tid := str(raw_tid)
		var tr: Dictionary = design.transitions[tid]

		var other := (
			str(tr.to_space_id)
			if str(tr.from_space_id) == sid
			else str(tr.from_space_id)
		)

		if not placed.has(other):
			continue

		var td: Dictionary = transition_demands[tid]

		var other_center: Vector3 = centers[other]
		var other_size: Vector2 = room_sizes[other]

		if bool(td.get("vertical", false)):
			var vertical_key := "%.3f|%.3f" % [
				other_center.x,
				other_center.z
			]

			if not seen.has(vertical_key):
				seen[vertical_key] = true
				candidates.append(
					Vector2(other_center.x, other_center.z)
				)

			continue

		if int(floor_by_space[sid]) != int(floor_by_space[other]):
			continue

		var uses_connector := _transition_uses_connector(td)

		var gap_values: Array = []

		if uses_connector:
			var min_length := float(
				td.get("min_connector_length_m", 2.0)
			)

			var preferred_length := float(
				td.get("preferred_connector_length_m", 3.0)
			)

			gap_values = [
				preferred_length,
				(min_length + preferred_length) * 0.5,
				min_length
			]
		else:
			gap_values = [0.0]

		var tangent_values: Array = TANGENT_OFFSETS

		for gap_value: Variant in gap_values:
			for side in ["east", "west", "north", "south"]:
				for tangent_value: Variant in tangent_values:
					var gap := float(gap_value)
					var tangent := float(tangent_value)

					var p := Vector2(
						other_center.x,
						other_center.z
					)

					match side:
						"east":
							p = Vector2(
								other_center.x
								+ (other_size.x + own_size.x) * 0.5
								+ gap,
								other_center.z + tangent
							)

						"west":
							p = Vector2(
								other_center.x
								- (other_size.x + own_size.x) * 0.5
								- gap,
								other_center.z + tangent
							)

						"north":
							p = Vector2(
								other_center.x + tangent,
								other_center.z
								- (other_size.y + own_size.y) * 0.5
								- gap
							)

						"south":
							p = Vector2(
								other_center.x + tangent,
								other_center.z
								+ (other_size.y + own_size.y) * 0.5
								+ gap
							)

					var key := "%.3f|%.3f" % [
						p.x,
						p.y
					]

					if not seen.has(key):
						seen[key] = true
						candidates.append(p)

	candidates.sort_custom(
		func(a: Vector2, b: Vector2) -> bool:
			return (
				_candidate_score(a, centers, placed)
				<
				_candidate_score(b, centers, placed)
			)
	)

	return candidates


static func _candidate_valid(
	sid: String,
	p: Vector2,
	design: LevelDesignModel,
	transition_demands: Dictionary,
	adjacency: Dictionary,
	room_sizes: Dictionary,
	floor_by_space: Dictionary,
	centers: Dictionary,
	placed: Dictionary,
	state: Dictionary
) -> bool:
	var own_size: Vector2 = room_sizes[sid]

	# Room-to-room collision.
	for other: String in placed:
		if int(floor_by_space[sid]) != int(floor_by_space[other]):
			continue

		var oc: Vector3 = centers[other]
		var os: Vector2 = room_sizes[other]

		if (
			absf(p.x - oc.x)
				< (own_size.x + os.x) * 0.5 - EPSILON
			and
			absf(p.y - oc.z)
				< (own_size.y + os.y) * 0.5 - EPSILON
		):
			_record_rejection(state, "room_overlap")
			return false

	var candidate_connector_rects: Array[Rect2] = []

	# Validate every transition to an already placed neighbor.
	for raw_tid: Variant in adjacency[sid]:
		var tid := str(raw_tid)
		var tr: Dictionary = design.transitions[tid]

		var other := (
			str(tr.to_space_id)
			if str(tr.from_space_id) == sid
			else str(tr.from_space_id)
		)

		if not placed.has(other):
			continue

		var td: Dictionary = transition_demands[tid]
		var oc: Vector3 = centers[other]

		if bool(td.get("vertical", false)):
			if (
				absf(p.x - oc.x) > EPSILON
				or absf(p.y - oc.z) > EPSILON
			):
				_record_rejection(state, "vertical_alignment")
				return false

			continue

		var current_center := Vector3(
			p.x,
			0.0,
			p.y
		)

		var other_size: Vector2 = room_sizes[other]
		var width := _transition_width(td)

		if _transition_uses_connector(td):
			var relation := _connector_relation(
				current_center,
				own_size,
				oc,
				other_size,
				width,
				float(td.get("min_connector_length_m", 2.0)),
				float(td.get("preferred_connector_length_m", 3.0))
			)

			if not bool(relation.get("valid", false)):
				_record_rejection(state, "connector_relation")
				return false

			var connector_rect := _connector_bounds(
				current_center,
				own_size,
				oc,
				other_size,
				width
			)

			if not _connector_clear(
				connector_rect,
				sid,
				other,
				tid,
				design,
				transition_demands,
				room_sizes,
				floor_by_space,
				centers,
				placed,
				state
			):
				return false

			for existing_rect: Rect2 in candidate_connector_rects:
				if _rects_overlap(
					connector_rect,
					existing_rect
				):
					_record_rejection(
						state,
						"connector_crossing_candidate"
					)
					return false

			candidate_connector_rects.append(connector_rect)

		else:
			var relation := _shared_port(
				current_center,
				own_size,
				oc,
				other_size,
				width
			)

			if not bool(relation.get("valid", false)):
				_record_rejection(state, "shared_port")
				return false

	return true


# =============================================================
# CONNECTOR GEOMETRY
# =============================================================

static func _transition_uses_connector(td: Dictionary) -> bool:
	return str(
		td.get("geometry_mode", "connector")
	).to_lower() == "connector"


static func _transition_width(td: Dictionary) -> float:
	var minimum := maxf(
		0.9,
		float(td.get("min_width_m", 1.2))
	)

	var preferred := float(
		td.get("preferred_width_m", 2.0)
	)

	return clampf(preferred, minimum, 6.0)


static func _connector_relation(
	a: Vector3,
	asize: Vector2,
	b: Vector3,
	bsize: Vector2,
	required_width: float,
	min_length: float,
	max_length: float
) -> Dictionary:
	var dx := b.x - a.x
	var dz := b.z - a.z

	var gap_x := (
		absf(dx)
		- (asize.x + bsize.x) * 0.5
	)

	var gap_z := (
		absf(dz)
		- (asize.y + bsize.y) * 0.5
	)

	# Выбираем ось соединения по величине свободного промежутка.
	# Вторая координата становится касательной.
	var use_east_west := gap_x >= gap_z

	if use_east_west:
		if (
			gap_x < min_length - EPSILON
			or gap_x > max_length + EPSILON
		):
			return {"valid": false}

		# Интервалы дверных проёмов на восточной/западной стенах.
		var a_min := a.z - asize.y * 0.5
		var a_max := a.z + asize.y * 0.5

		var b_min := b.z - bsize.y * 0.5
		var b_max := b.z + bsize.y * 0.5

		var overlap_min := maxf(a_min, b_min)
		var overlap_max := minf(a_max, b_max)
		var overlap := overlap_max - overlap_min

		if overlap < required_width + 0.1:
			return {"valid": false}

		# Общая координата дверного проёма.
		var port_z := (overlap_min + overlap_max) * 0.5

		return {
			"valid": true,

			"from_side": "east" if dx > 0.0 else "west",
			"to_side": "west" if dx > 0.0 else "east",

			"from_offset": port_z - a.z,
			"to_offset": port_z - b.z,

			"length": gap_x,
			"overlap": overlap,
			"axis": "x"
		}

	# Северное/южное соединение.
	if (
		gap_z < min_length - EPSILON
		or gap_z > max_length + EPSILON
	):
		return {"valid": false}

	var a_min := a.x - asize.x * 0.5
	var a_max := a.x + asize.x * 0.5

	var b_min := b.x - bsize.x * 0.5
	var b_max := b.x + bsize.x * 0.5

	var overlap_min := maxf(a_min, b_min)
	var overlap_max := minf(a_max, b_max)
	var overlap := overlap_max - overlap_min

	if overlap < required_width + 0.1:
		return {"valid": false}

	var port_x := (overlap_min + overlap_max) * 0.5

	return {
		"valid": true,

		"from_side": "north" if dz < 0.0 else "south",
		"to_side": "south" if dz < 0.0 else "north",

		"from_offset": port_x - a.x,
		"to_offset": port_x - b.x,

		"length": gap_z,
		"overlap": overlap,
		"axis": "z"
	}


static func _space_port(
	center: Vector3,
	size: Vector2,
	side: String,
	offset: float
) -> Vector3:
	match side:
		"north":
			return center + Vector3(
				offset,
				0.0,
				-size.y * 0.5
			)

		"south":
			return center + Vector3(
				offset,
				0.0,
				size.y * 0.5
			)

		"east":
			return center + Vector3(
				size.x * 0.5,
				0.0,
				offset
			)

		"west":
			return center + Vector3(
				-size.x * 0.5,
				0.0,
				offset
			)

	return center


static func _connector_bounds(
	a: Vector3,
	asize: Vector2,
	b: Vector3,
	bsize: Vector2,
	width: float
) -> Rect2:
	var relation := _connector_relation(
		a,
		asize,
		b,
		bsize,
		width,
		0.0,
		INF
	)

	if not bool(relation.get("valid", false)):
		return Rect2()

	var from_port := _space_port(
		a,
		asize,
		str(relation.from_side),
		float(relation.from_offset)
	)

	var to_port := _space_port(
		b,
		bsize,
		str(relation.to_side),
		float(relation.to_offset)
	)

	var total_width := width + WALL_THICKNESS * 2.0

	# Проверяем, что порты действительно лежат на одной оси.
	if str(relation.axis) == "x":
		if absf(from_port.z - to_port.z) > EPSILON:
			return Rect2()

		return Rect2(
			Vector2(
				minf(from_port.x, to_port.x),
				from_port.z - total_width * 0.5
			),
			Vector2(
				absf(to_port.x - from_port.x),
				total_width
			)
		)

	if absf(from_port.x - to_port.x) > EPSILON:
		return Rect2()

	return Rect2(
		Vector2(
			from_port.x - total_width * 0.5,
			minf(from_port.z, to_port.z)
		),
		Vector2(
			total_width,
			absf(to_port.z - from_port.z)
		)
	)


static func _rects_overlap(a: Rect2, b: Rect2) -> bool:
	return (
		a.position.x < b.end.x - EPSILON
		and b.position.x < a.end.x - EPSILON
		and a.position.y < b.end.y - EPSILON
		and b.position.y < a.end.y - EPSILON
	)


static func _connector_clear(
	candidate_rect: Rect2,
	current_space_id: String,
	other_space_id: String,
	current_transition_id: String,
	design: LevelDesignModel,
	transition_demands: Dictionary,
	room_sizes: Dictionary,
	floor_by_space: Dictionary,
	centers: Dictionary,
	placed: Dictionary,
	state: Dictionary
) -> bool:
	# A corridor cannot pass through an unrelated room.
	for room_id: String in placed:
		if (
			room_id == current_space_id
			or room_id == other_space_id
		):
			continue

		if (
			int(floor_by_space[room_id])
			!= int(floor_by_space[current_space_id])
		):
			continue

		var center: Vector3 = centers[room_id]
		var size: Vector2 = room_sizes[room_id]

		var room_rect := Rect2(
			Vector2(
				center.x - size.x * 0.5,
				center.z - size.y * 0.5
			),
			Vector2(size.x, size.y)
		)

		if _rects_overlap(candidate_rect, room_rect):
			_record_rejection(
				state,
				"connector_blocked_by_room"
			)
			return false

	# A corridor cannot cross an already placed corridor.
	var ordered_ids: Array = design.transitions.keys()
	ordered_ids.sort()

	for raw_tid: Variant in ordered_ids:
		var tid := str(raw_tid)

		if tid == current_transition_id:
			continue

		var td: Dictionary = transition_demands[tid]

		if bool(td.get("vertical", false)):
			continue

		if not _transition_uses_connector(td):
			continue

		var tr: Dictionary = design.transitions[tid]

		var a_id := str(tr.from_space_id)
		var b_id := str(tr.to_space_id)

		if not placed.has(a_id) or not placed.has(b_id):
			continue

		if (
			int(floor_by_space[a_id])
			!= int(floor_by_space[current_space_id])
		):
			continue

		var a: Vector3 = centers[a_id]
		var b: Vector3 = centers[b_id]

		var existing_rect := _connector_bounds(
			a,
			room_sizes[a_id],
			b,
			room_sizes[b_id],
			_transition_width(td)
		)

		if _rects_overlap(candidate_rect, existing_rect):
			_record_rejection(
				state,
				"connector_crossing_existing"
			)
			return false

	return true


# =============================================================
# LEGACY SHARED-WALL GEOMETRY
# =============================================================

static func _shared_port(
	a: Vector3,
	asize: Vector2,
	b: Vector3,
	bsize: Vector2,
	required_width: float
) -> Dictionary:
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
		overlap = minf(
			a.z + half_a_z,
			b.z + half_b_z
		) - maxf(
			a.z - half_a_z,
			b.z - half_b_z
		)

		port = (
			maxf(a.z - half_a_z, b.z - half_b_z)
			+ minf(a.z + half_a_z, b.z + half_b_z)
		) * 0.5

		side_a = "east"
		side_b = "west"

		offset_a = port - a.z
		offset_b = port - b.z

	elif absf((a.x - half_a_x) - (b.x + half_b_x)) <= EPSILON:
		overlap = minf(
			a.z + half_a_z,
			b.z + half_b_z
		) - maxf(
			a.z - half_a_z,
			b.z - half_b_z
		)

		port = (
			maxf(a.z - half_a_z, b.z - half_b_z)
			+ minf(a.z + half_a_z, b.z + half_b_z)
		) * 0.5

		side_a = "west"
		side_b = "east"

		offset_a = port - a.z
		offset_b = port - b.z

	elif absf((a.z - half_a_z) - (b.z + half_b_z)) <= EPSILON:
		overlap = minf(
			a.x + half_a_x,
			b.x + half_b_x
		) - maxf(
			a.x - half_a_x,
			b.x - half_b_x
		)

		port = (
			maxf(a.x - half_a_x, b.x - half_b_x)
			+ minf(a.x + half_a_x, b.x + half_b_x)
		) * 0.5

		side_a = "north"
		side_b = "south"

		offset_a = port - a.x
		offset_b = port - b.x

	elif absf((a.z + half_a_z) - (b.z - half_b_z)) <= EPSILON:
		overlap = minf(
			a.x + half_a_x,
			b.x + half_b_x
		) - maxf(
			a.x - half_a_x,
			b.x - half_b_x
		)

		port = (
			maxf(a.x - half_a_x, b.x - half_b_x)
			+ minf(a.x + half_a_x, b.x + half_b_x)
		) * 0.5

		side_a = "south"
		side_b = "north"

		offset_a = port - a.x
		offset_b = port - b.x

	return {
		"valid": (
			not side_a.is_empty()
			and overlap >= required_width + 0.1
		),
		"from_side": side_a,
		"to_side": side_b,
		"from_offset": offset_a,
		"to_offset": offset_b,
		"overlap": overlap
	}


# =============================================================
# ROOM SIZING
# =============================================================

static func _calculate_room_size(demand: Dictionary) -> Vector2:
	var min_area := float(
		demand.get("min_area_m2", 25.0)
	)

	var target_area := float(
		demand.get("target_area_m2", 45.0)
	)

	var max_area := float(
		demand.get("max_area_m2", 85.0)
	)

	var min_width := maxf(
		MIN_ROOM_SIZE,
		float(demand.get("min_width_m", 4.5))
	)

	var min_depth := maxf(
		MIN_ROOM_SIZE,
		float(demand.get("min_depth_m", 4.5))
	)

	var max_aspect := maxf(
		1.0,
		float(demand.get("max_aspect_ratio", 2.5))
	)

	if min_area <= 0.0 or target_area <= 0.0 or max_area <= 0.0:
		return Vector2.ZERO

	if min_area > target_area or target_area > max_area:
		return Vector2.ZERO

	# Minimum area that satisfies both minimum dimensions
	# and the maximum aspect ratio.
	var dimension_area := maxf(
		min_width * min_depth,
		maxf(
			min_width * min_width / max_aspect,
			min_depth * min_depth / max_aspect
		)
	)

	var feasible_min_area := maxf(
		min_area,
		dimension_area
	)

	if feasible_min_area > max_area:
		return Vector2.ZERO

	var chosen_area := clampf(
		target_area,
		feasible_min_area,
		max_area
	)

	# For depth = area / width:
	#
	# width / depth <= max_aspect
	# depth / width <= max_aspect
	#
	# This produces an exact admissible width interval.
	var lower_width := maxf(
		min_width,
		sqrt(chosen_area / max_aspect)
	)

	var upper_width := minf(
		chosen_area / min_depth,
		sqrt(chosen_area * max_aspect)
	)

	if lower_width > upper_width + 0.001:
		return Vector2.ZERO

	var width := clampf(
		sqrt(chosen_area),
		lower_width,
		upper_width
	)

	var depth := chosen_area / width

	var result := Vector2(width, depth)

	var actual_area := result.x * result.y
	var actual_aspect := maxf(
		result.x / result.y,
		result.y / result.x
	)

	if actual_area < min_area - 0.001:
		return Vector2.ZERO

	if actual_area > max_area + 0.001:
		return Vector2.ZERO

	if actual_aspect > max_aspect + 0.001:
		return Vector2.ZERO

	if result.x < min_width - 0.001:
		return Vector2.ZERO

	if result.y < min_depth - 0.001:
		return Vector2.ZERO

	return result


static func _candidate_score(
	p: Vector2,
	centers: Dictionary,
	placed: Dictionary
) -> float:
	var score := 0.0

	for sid: String in placed:
		var center: Vector3 = centers[sid]

		score += p.distance_to(
			Vector2(center.x, center.z)
		)

	return score


static func _error(
	result: Dictionary,
	message: String
) -> void:
	result.issues.append(message)


static func _record_rejection(
	state: Dictionary,
	reason: String
) -> void:
	var counts: Dictionary = state.get(
		"rejection_counts",
		{}
	)

	counts[reason] = int(counts.get(reason, 0)) + 1
	state["rejection_counts"] = counts
