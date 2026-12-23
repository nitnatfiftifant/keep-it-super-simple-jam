extends RefCounted
class_name SpatialCompositionEmbedding

const Geometry = preload(
	"res://abstract_level/generation/spatial_composition/spatial_composition_geometry.gd"
)


static func assign_floors(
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
				delta = (
					1
					if str(transition.get("from_space_id", "")) == current
					else -1
				)

			var expected := int(floors[current]) + delta

			if floors.has(neighbor):
				if int(floors[neighbor]) != expected:
					return {
						"valid": false,
						"reason": (
							"Противоречивые этажи в цикле через Transition %s."
							% tid
						)
					}
			else:
				floors[neighbor] = expected
				queue.append(neighbor)

	if floors.size() != design.spaces.size():
		return {
			"valid": false,
			"reason": "Топология несвязна: часть LevelSpace недостижима от старта."
		}

	var minimum_floor := 0

	for sid: String in floors:
		minimum_floor = mini(minimum_floor, int(floors[sid]))

	for sid: String in floors:
		floors[sid] = int(floors[sid]) - minimum_floor

	var maximum_floor := 0

	for sid: String in floors:
		maximum_floor = maxi(maximum_floor, int(floors[sid]))

	return {
		"valid": true,
		"floors": floors,
		"floor_count": maximum_floor + 1
	}


static func build_vertical_groups(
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

	return {
		"groups": groups,
		"group_by_space": group_by_space
	}


static func initial_positions(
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
				Geometry.projected_extent(current_size, direction)
				+ Geometry.projected_extent(neighbor_size, direction)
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
	for group_id: String in unique_values(group_by_space):
		var members := group_members(group_by_space, group_id)

		if members.size() <= 1:
			continue

		var average := Vector2.ZERO

		for member: String in members:
			average += positions.get(member, Vector2.ZERO)

		average /= float(members.size())

		for member: String in members:
			positions[member] = average

	return positions


static func group_members(
	group_by_space: Dictionary,
	group_id: String
) -> Array[String]:
	var result: Array[String] = []

	for sid: String in group_by_space:
		if str(group_by_space[sid]) == group_id:
			result.append(sid)

	result.sort()
	return result


static func unique_values(source: Dictionary) -> Array[String]:
	var values: Dictionary = {}

	for sid: String in source:
		values[str(source[sid])] = true

	var result: Array[String] = []

	for value: String in values:
		result.append(value)

	result.sort()
	return result