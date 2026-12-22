
extends RefCounted
class_name LevelDesignSpatialComposer

## First architectural composer.
## Converts a tree-shaped LevelDesignModel into Architectural Layout v1.
##
## Horizontal transitions become shared-wall openings.
## Vertical transitions become staircases and floor openings.
##
## Cyclic graphs are rejected explicitly for now. They must not silently
## lose connections or produce fake geometry.

const SCHEMA_VERSION := 1
const FLOOR_HEIGHT_MIN := 4.0
const WALL_THICKNESS := 0.22
const FLOOR_THICKNESS := 0.28
const WALL_HEIGHT_DEFAULT := 3.2
const MIN_ROOM_SIZE := 3.0
const STAIR_WIDTH_DEFAULT := 1.8

const SIDES := ["east", "north", "west", "south"]


static func compose(
	design: LevelDesignModel,
	demand: Dictionary,
	options: Dictionary = {}
) -> Dictionary:
	var result := {
		"success": false,
		"layout": {},
		"issues": [],
		"floor_count": 0
	}

	if design == null:
		_error(result, "LevelDesignModel отсутствует.")
		return result

	if int(demand.get("schema_version", 0)) != 1:
		_error(result, "Некорректная версия Spatial Demand.")
		return result

	var demands: Dictionary = demand.get("spaces", {})
	var transition_demands: Dictionary = demand.get("transitions", {})

	if design.spaces.is_empty():
		_error(result, "LevelDesignModel не содержит пространств.")
		return result

	if demands.size() != design.spaces.size():
		_error(result, "Количество Spatial Demand не совпадает с LevelDesignModel.")
		return result

	for space_id: String in design.spaces:
		if not demands.has(space_id):
			_error(result, "Отсутствует Spatial Demand для %s." % space_id)

	for transition_id: String in design.transitions:
		if not transition_demands.has(transition_id):
			_error(result, "Отсутствует Spatial Demand для Transition %s." % transition_id)

	if not result.issues.is_empty():
		return result

	var start_id := str(options.get(
		"start_space_id",
		demand.get("start_space_id", "")
	))

	if not design.spaces.has(start_id):
		_error(result, "Стартовое пространство не найдено.")
		return result

	# Build adjacency from semantic transitions.
	var adjacency: Dictionary = {}

	for space_id: String in design.spaces:
		adjacency[space_id] = []

	var transition_ids: Array = design.transitions.keys()
	transition_ids.sort()

	for transition_id_value: Variant in transition_ids:
		var transition_id := str(transition_id_value)
		var transition: Dictionary = design.transitions[transition_id]

		var from_id := str(transition.get("from_space_id", ""))
		var to_id := str(transition.get("to_space_id", ""))

		if not adjacency.has(from_id) or not adjacency.has(to_id):
			_error(result, "Transition %s имеет неизвестные концы." % transition_id)
			continue

		if str(transition.get("directionality", "bidirectional")) != "bidirectional":
			_error(result, "Односторонний Transition %s пока не поддерживается." % transition_id)
			continue

		adjacency[from_id].append(transition_id)
		adjacency[to_id].append(transition_id)

	if not result.issues.is_empty():
		return result

	# Calculate room dimensions before graph embedding.
	var room_sizes: Dictionary = {}

	for space_id: String in design.spaces:
		room_sizes[space_id] = _calculate_room_size(demands[space_id])

	# BFS creates a deterministic spanning tree.
	var visited: Dictionary = {start_id: true}
	var queue: Array[String] = [start_id]
	var parent_by_space: Dictionary = {}
	var children_by_space: Dictionary = {}
	var parent_side_by_space: Dictionary = {}
	var tree_edges: Dictionary = {}
	var floor_by_space: Dictionary = {start_id: 0}
	var incoming_vertical: Dictionary = {}

	for space_id: String in design.spaces:
		children_by_space[space_id] = []

	var cursor := 0

	while cursor < queue.size():
		var current := queue[cursor]
		cursor += 1

		var connected: Array = adjacency[current]
		connected.sort()

		for transition_id_value: Variant in connected:
			var transition_id := str(transition_id_value)
			var transition: Dictionary = design.transitions[transition_id]

			var from_id := str(transition.get("from_space_id", ""))
			var to_id := str(transition.get("to_space_id", ""))

			var neighbor := to_id if from_id == current else from_id

			if visited.has(neighbor):
				continue

			var td: Dictionary = transition_demands[transition_id]
			var vertical := bool(td.get("vertical", false))

			visited[neighbor] = true
			parent_by_space[neighbor] = current
			tree_edges[transition_id] = true

			floor_by_space[neighbor] = (
				int(floor_by_space[current]) + 1
				if vertical
				else int(floor_by_space[current])
			)

			incoming_vertical[neighbor] = vertical

			children_by_space[current].append({
				"space_id": neighbor,
				"transition_id": transition_id,
				"vertical": vertical
			})

			queue.append(neighbor)

	if visited.size() != design.spaces.size():
		_error(result, "Топология несвязна. Не все пространства достижимы.")
		return result

	if tree_edges.size() != design.transitions.size():
		_error(
			result,
			"Обнаружен цикл или дополнительная связь. "
			+ "Первая версия Spatial Composer поддерживает только дерево. "
			+ "Связи не будут молча отброшены."
		)
		return result

	# Calculate floor spacing from actual room clearance requirements.
	var maximum_clear_height := 0.0

	for space_id: String in demands:
		maximum_clear_height = maxf(
			maximum_clear_height,
			float(demands[space_id].get("clear_height_m", WALL_HEIGHT_DEFAULT))
		)

	var floor_height := maxf(
		FLOOR_HEIGHT_MIN,
		float(options.get(
			"floor_height_m",
			maximum_clear_height + 0.6
		))
	)

	var floor_count := 1

	for space_id: String in floor_by_space:
		floor_count = maxi(
			floor_count,
			int(floor_by_space[space_id]) + 1
		)

	# Place the root.
	var centers: Dictionary = {
		start_id: Vector3.ZERO
	}

	# Embed the tree. Horizontal children occupy free sides.
	for parent_id: String in queue:
		var parent_center: Vector3 = centers[parent_id]
		var parent_size: Vector2 = room_sizes[parent_id]

		var used_sides: Array[String] = []

		if parent_side_by_space.has(parent_id):
			used_sides.append(str(parent_side_by_space[parent_id]))

		var side_cursor := 0

		for child_entry: Dictionary in children_by_space[parent_id]:
			var child_id := str(child_entry.space_id)
			var vertical := bool(child_entry.vertical)
			var child_size: Vector2 = room_sizes[child_id]
			var child_floor := int(floor_by_space[child_id])

			if vertical:
				centers[child_id] = Vector3(
					parent_center.x,
					float(child_floor) * floor_height,
					parent_center.z
				)
				continue

			var chosen_side := ""

			while side_cursor < SIDES.size():
				var candidate := str(SIDES[side_cursor])
				side_cursor += 1

				if not used_sides.has(candidate):
					chosen_side = candidate
					break

			if chosen_side.is_empty():
				_error(
					result,
					"Пространство %s имеет слишком много горизонтальных ответвлений."
					% parent_id
				)
				continue

			used_sides.append(chosen_side)

			var child_center := _adjacent_center(
				parent_center,
				parent_size,
				child_size,
				chosen_side
			)

			child_center.y = float(child_floor) * floor_height
			centers[child_id] = child_center
			parent_side_by_space[child_id] = _opposite(chosen_side)

	if not result.issues.is_empty():
		return result

	# Create the actual Architectural Layout.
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

	for space_id: String in design.spaces:
		var center: Vector3 = centers[space_id]
		var size: Vector2 = room_sizes[space_id]
		var demand_entry: Dictionary = demands[space_id]

		layout.spaces.append({
			"space_id": space_id,
			"center": [center.x, center.y, center.z],
			"size": [size.x, size.y]
		})

		layout.wall_height_by_space[space_id] = maxf(
			WALL_HEIGHT_DEFAULT,
			float(demand_entry.get("clear_height_m", WALL_HEIGHT_DEFAULT))
		)

	var edge_layout: Dictionary = {}

	for parent_id: String in children_by_space:
		for child_entry: Dictionary in children_by_space[parent_id]:
			var child_id := str(child_entry.space_id)
			var transition_id := str(child_entry.transition_id)
			var vertical := bool(child_entry.vertical)

			var transition: Dictionary = design.transitions[transition_id]
			var td: Dictionary = transition_demands[transition_id]

			if vertical:
				var from_id := str(transition.from_space_id)
				var to_id := str(transition.to_space_id)

				var from_center: Vector3 = centers[from_id]
				var to_center: Vector3 = centers[to_id]

				var from_size: Vector2 = room_sizes[from_id]
				var to_size: Vector2 = room_sizes[to_id]

				var run := minf(
					6.0,
					minf(from_size.x, to_size.x) - 1.0
				)

				if run < 2.0:
					_error(
						result,
						"Недостаточно места для лестницы %s." % transition_id
					)
					continue

				var stair_width := clampf(
					float(td.get("preferred_width_m", STAIR_WIDTH_DEFAULT)),
					1.2,
					2.4
				)

				var start := Vector3(
					from_center.x - run * 0.5,
					from_center.y,
					from_center.z
				)

				var finish := Vector3(
					to_center.x + run * 0.5,
					to_center.y,
					to_center.z
				)

				var rise := absf(finish.y - start.y)
				var steps := maxi(3, ceili(rise / 0.19))

				layout.vertical_transitions.append({
					"transition_id": transition_id,
					"start": [start.x, start.y, start.z],
					"end": [finish.x, finish.y, finish.z],
					"width": stair_width,
					"steps": steps
				})

				# The upper floor must contain the stair opening.
				var upper_id := from_id if from_center.y > to_center.y else to_id
				var upper_center: Vector3 = centers[upper_id]

				layout.floor_openings.append({
					"opening_id": "stairwell_%s" % transition_id,
					"space_id": upper_id,
					"center_xz": [
						upper_center.x,
						upper_center.z
					],
					"size": [
						run + 0.4,
						stair_width + 0.4
					],
					"transition_id": transition_id
				})

			else:
				# parent_side_by_space stores the side of the CHILD room.
				var child_side := str(parent_side_by_space[child_id])
				var parent_side := _opposite(child_side)

				var from_id := str(transition.from_space_id)
				var parent_is_from := from_id == parent_id

				var from_side := parent_side if parent_is_from else child_side
				var to_side := child_side if parent_is_from else parent_side

				var width := clampf(
					float(td.get("preferred_width_m", 2.0)),
					1.2,
					6.0
				)

				edge_layout[transition_id] = {
					"transition_id": transition_id,
					"from_side": from_side,
					"to_side": to_side,
					"from_offset": 0.0,
					"to_offset": 0.0,
					"width": width,
					"height": 2.5
				}

	# Add horizontal transitions in stable ID order.
	for transition_id_value: Variant in transition_ids:
		var transition_id := str(transition_id_value)

		if edge_layout.has(transition_id):
			layout.transitions.append(edge_layout[transition_id])

	# Generate an atrium void on an elevated gallery above a hub.
	for space_id: String in design.spaces:
		if int(floor_by_space[space_id]) <= 0:
			continue

		var source_space: Dictionary = design.spaces[space_id]
		var role := str(source_space.get("role", "")).to_lower()

		if not role.contains("gallery"):
			continue

		var parent_id := str(parent_by_space.get(space_id, ""))
		if parent_id.is_empty():
			continue

		var parent_role := str(
			design.spaces[parent_id].get("role", "")
		).to_lower()

		if not (
			parent_role.contains("atrium")
			or parent_role.contains("main_hall")
			or parent_role.contains("hub")
		):
			continue

		var center: Vector3 = centers[space_id]
		var size: Vector2 = room_sizes[space_id]

		if size.y >= 5.5:
			layout.floor_openings.append({
				"opening_id": "atrium_void",
				"space_id": space_id,
				"center_xz": [
					center.x,
					center.z + minf(2.5, size.y * 0.28)
				],
				"size": [1.6, 1.6]
			})

	var spawn_center: Vector3 = centers[start_id]

	layout.player_spawn = [
		spawn_center.x,
		spawn_center.y + 0.1,
		spawn_center.z
	]

	# Preserve existing landmark and anchor IDs.
	for landmark_id: String in design.landmarks:
		var landmark: Dictionary = design.landmarks[landmark_id]
		var space_id := str(landmark.get("space_id", ""))

		if centers.has(space_id):
			var p: Vector3 = centers[space_id]
			layout.landmark_positions[landmark_id] = [
				p.x, p.y + 1.5, p.z
			]

	for placement_id: String in design.event_placements:
		var placement: Dictionary = design.event_placements[placement_id]
		var anchor_id := str(placement.get("anchor_id", ""))
		var space_id := str(placement.get("space_id", ""))

		if anchor_id.is_empty() or not centers.has(space_id):
			continue

		var p: Vector3 = centers[space_id]
		layout.anchor_positions[anchor_id] = {
			"position": [p.x, p.y + 1.0, p.z]
		}

	result.layout = layout
	result.floor_count = floor_count
	result.success = true

	return result


static func _calculate_room_size(demand: Dictionary) -> Vector2:
	var min_area := maxf(9.0, float(demand.get("min_area_m2", 25.0)))
	var target_area := clampf(
		float(demand.get("target_area_m2", 45.0)),
		min_area,
		float(demand.get("max_area_m2", 85.0))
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

	var width := maxf(min_width, sqrt(target_area))
	var depth := maxf(min_depth, target_area / width)

	if width / depth > max_aspect:
		depth = width / max_aspect

	if width * depth < target_area:
		width = target_area / depth

	return Vector2(width, depth)


static func _adjacent_center(
	parent: Vector3,
	parent_size: Vector2,
	child_size: Vector2,
	side: String
) -> Vector3:
	match side:
		"east":
			return parent + Vector3(
				(parent_size.x + child_size.x) * 0.5,
				0.0,
				0.0
			)
		"west":
			return parent + Vector3(
				-(parent_size.x + child_size.x) * 0.5,
				0.0,
				0.0
			)
		"north":
			return parent + Vector3(
				0.0,
				0.0,
				-(parent_size.y + child_size.y) * 0.5
			)
		"south":
			return parent + Vector3(
				0.0,
				0.0,
				(parent_size.y + child_size.y) * 0.5
			)

	return parent


static func _opposite(side: String) -> String:
	match side:
		"east": return "west"
		"west": return "east"
		"north": return "south"
		"south": return "north"

	return ""


static func _error(result: Dictionary, message: String) -> void:
	result.issues.append(message)
