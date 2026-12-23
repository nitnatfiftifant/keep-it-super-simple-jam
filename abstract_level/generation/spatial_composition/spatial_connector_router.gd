
extends RefCounted
class_name SpatialConnectorRouter

## Ищет маршрут между существующими порталами вокруг других пространств.
## Не меняет граф LevelDesign и не создаёт новых переходов.

const GRID_STEPS := [0.5, 0.35]
const GRID_MAX_AXIS := 180
const GRID_MAX_CELLS := 30000
const GRID_MARGIN := 4.0
const EPSILON := 0.001
const ConnectorGeometry = preload(
	"res://abstract_level/generation/spatial_composition/connector_geometry_validator.gd"
)


static func build_candidates(
	design: LevelDesignModel,
	layout: Dictionary,
	transition_id: String,
	connector: Dictionary,
	transition_layout: Dictionary,
	actor_profile: Dictionary
) -> Array[PackedVector3Array]:
	var result: Array[PackedVector3Array] = []

	var start_data: Array = connector.get("start", [])
	var end_data: Array = connector.get("end", [])

	if start_data.size() != 3 or end_data.size() != 3:
		return result

	var start := Vector3(
		float(start_data[0]),
		float(start_data[1]),
		float(start_data[2])
	)
	var finish := Vector3(
		float(end_data[0]),
		float(end_data[1]),
		float(end_data[2])
	)

	if absf(start.y - finish.y) > 0.05:
		return result

	var transition: Dictionary = design.transitions.get(
		transition_id,
		{}
	)

	if transition.is_empty():
		return result

	var from_id := str(transition.get("from_space_id", ""))
	var to_id := str(transition.get("to_space_id", ""))
	var width := float(connector.get("width", 1.8))

	var capsule_radius := maxf(
	0.0,
	float(actor_profile.get("capsule_radius_m", 0.0))
	)

	var side_clearance := maxf(
		0.0,
		float(actor_profile.get("side_clearance_m", 0.06))
	)

	var turning_radius := maxf(
		0.0,
		float(actor_profile.get("turning_radius_m", 0.0))
	)

	var clearance := maxf(
		width * 0.5,
		capsule_radius
	) + side_clearance

	var required_radius := maxf(
		maxf(turning_radius, capsule_radius),
		width * 0.5 + side_clearance
	)

	var obstacles := _collect_obstacles(
	design,
	layout,
	transition_id,
	from_id,
	to_id,
	start.y,
	transition_layout,
	actor_profile,
	clearance
	)

	var start_2d := Vector2(start.x, start.z)
	var finish_2d := Vector2(finish.x, finish.z)



	var start_normal := _side_outward(
		str(transition_layout.get("from_side", ""))
	)
	var finish_normal := _side_outward(
		str(transition_layout.get("to_side", ""))
	)

	if start_normal == Vector2.ZERO or finish_normal == Vector2.ZERO:
		return result

	var direct_delta := finish_2d - start_2d
	if direct_delta.length_squared() > EPSILON * EPSILON:
		var direct_direction := direct_delta.normalized()

		var direct_respects_portals := (
			direct_direction.dot(start_normal) >= 0.995
			and direct_direction.dot(-finish_normal) >= 0.995
		)

		if direct_respects_portals and _segment_is_clear(
			start_2d,
			finish_2d,
			obstacles,
			clearance,
			0.2
		):
			result.append(PackedVector3Array([start, finish]))
			return result

	# Для дуги радиуса R при повороте на 90 градусов
	# касательная занимает R на каждом соседнем сегменте.
	# Старый lead_length == R не позволял скруглить первый поворот:
	# ограничение _round_polyline требовало минимум R / 0.44.
	#
	# Пробуем несколько длин прямого выхода. Короткий вариант
	# полезен в тесных местах, длинные дают место для поворота.
	var lead_lengths: Array[float] = [
		maxf(required_radius * 2.5, clearance + 0.35),
		maxf(required_radius * 3.5, clearance + 0.35),
		maxf(required_radius * 5.0, clearance + 0.35)
	]

	for lead_length: float in lead_lengths:
		var route_start := start_2d + start_normal * lead_length
		var route_finish := finish_2d + finish_normal * lead_length

		# Проверяем прямые участки от порталов до начала маршрута.
		if not _segment_is_clear(
			start_2d,
			route_start,
			obstacles,
			clearance,
			0.15
		):
			continue

		if not _segment_is_clear(
			route_finish,
			finish_2d,
			obstacles,
			clearance,
			0.15
		):
			continue

		for requested_step: float in GRID_STEPS:
			var grid_path := _astar_route(
				route_start,
				route_finish,
				obstacles,
				clearance,
				requested_step
			)

			if grid_path.size() < 2:
				continue

			var simplified := _simplify_path(
				grid_path,
				obstacles,
				clearance,
				requested_step
			)

			if simplified.size() < 2:
				continue

			var complete_path := PackedVector2Array()
			complete_path.append(start_2d)
			complete_path.append(route_start)

			for point: Vector2 in simplified:
				if complete_path[-1].distance_to(point) > 0.02:
					complete_path.append(point)

			if complete_path[-1].distance_to(route_finish) > 0.02:
				complete_path.append(route_finish)

			if complete_path[-1].distance_to(finish_2d) > 0.02:
				complete_path.append(finish_2d)

			complete_path = _remove_duplicate_points(complete_path)

			if complete_path.size() < 2:
				continue

			var rounded := _round_polyline(
				complete_path,
				required_radius,
				requested_step
			)

			if rounded.size() < 2:
				continue

			if not _polyline_is_clear(
				rounded,
				obstacles,
				clearance,
				requested_step
			):
				continue

			var path_3d := PackedVector3Array()

			for point: Vector2 in rounded:
				path_3d.append(
					Vector3(point.x, start.y, point.y)
				)

			var duplicate := false

			for existing: PackedVector3Array in result:
				if _paths_nearly_equal(existing, path_3d):
					duplicate = true
					break

			if not duplicate:
				result.append(path_3d)

	return result



static func _collect_obstacles(
	design: LevelDesignModel,
	layout: Dictionary,
	transition_id: String,
	from_id: String,
	to_id: String,
	floor_y: float,
	transition_layout: Dictionary,
	actor_profile: Dictionary,
	clearance: float
) -> Array[PackedVector2Array]:
	var obstacles: Array[PackedVector2Array] = []

	var current_transition: Dictionary = design.transitions.get(
		transition_id,
		{}
	)

	var transition_layouts := ConnectorGeometry.build_transition_layout_lookup(
		layout
	)

	var spaces_by_id: Dictionary = {}

	for raw_space: Variant in layout.get("spaces", []):
		if typeof(raw_space) != TYPE_DICTIONARY:
			continue

		var space: Dictionary = raw_space
		var space_id := str(space.get("space_id", ""))

		if not space_id.is_empty():
			spaces_by_id[space_id] = space

	var wall_depth := maxf(
		float(layout.get("wall_thickness", 0.22)),
		EPSILON
	)

	var route_notch_depth := clearance + wall_depth
	var route_notch_half_width := clearance + EPSILON

	# Все помещения одного этажа остаются препятствиями.
	# У двух конечных помещений вырезается только узкий портал-подход,
	# необходимый для выхода центра маршрута из стартового портала.
	for raw_space: Variant in layout.get("spaces", []):
		if typeof(raw_space) != TYPE_DICTIONARY:
			continue

		var space: Dictionary = raw_space
		var space_id := str(space.get("space_id", ""))

		var center: Array = space.get("center", [])

		if center.size() != 3:
			continue

		if absf(float(center[1]) - floor_y) > 0.05:
			continue

		var polygon := _to_polygon(
			space.get("boundary", [])
		)

		if polygon.size() < 3:
			continue

		var allowed_portal_regions: Array[PackedVector2Array] = []

		if space_id == from_id or space_id == to_id:
			allowed_portal_regions = (
				ConnectorGeometry.get_endpoint_portal_approach_regions(
					space,
					current_transition,
					transition_layout,
					space_id,
					route_notch_half_width,
					route_notch_depth
				)
			)

		var room_obstacles := ConnectorGeometry.subtract_regions(
			polygon,
			allowed_portal_regions
		)

		for obstacle: PackedVector2Array in room_obstacles:
			if obstacle.size() >= 3:
				obstacles.append(obstacle)

	# Уже построенные соединители тоже являются препятствиями.
	# Исключение ограничено пересечением локальных подходов к общему порталу,
	# а не всей площадью общей комнаты.
	for raw_connector: Variant in layout.get("connectors", []):
		if typeof(raw_connector) != TYPE_DICTIONARY:
			continue

		var existing: Dictionary = raw_connector
		var existing_id := str(
			existing.get("transition_id", "")
		)

		if existing_id.is_empty() or existing_id == transition_id:
			continue

		var existing_start: Array = existing.get("start", [])

		if existing_start.size() != 3:
			continue

		if absf(float(existing_start[1]) - floor_y) > 0.05:
			continue

		var footprint := _to_polygon(
			existing.get("footprint", [])
		)

		if footprint.size() < 3:
			continue

		var existing_transition: Dictionary = design.transitions.get(
			existing_id,
			{}
		)

		var existing_layout: Dictionary = transition_layouts.get(
			existing_id,
			{}
		)

		var shared_ids: Array[String] = []

		if not current_transition.is_empty() and not existing_transition.is_empty():
			shared_ids = ConnectorGeometry.get_shared_endpoint_spaces(
				current_transition,
				existing_transition
			)

		var existing_width := maxf(
			0.0,
			float(existing.get(
				"width",
				existing_layout.get("width", 0.0)
			))
		)

		var capsule_radius := maxf(
			0.0,
			float(actor_profile.get("capsule_radius_m", 0.0))
		)

		var side_clearance := maxf(
			0.0,
			float(actor_profile.get("side_clearance_m", 0.06))
		)

		var existing_clearance := maxf(
			existing_width * 0.5,
			capsule_radius
		) + side_clearance

		var shared_portal_regions := (
			ConnectorGeometry.get_shared_portal_overlap_regions(
				shared_ids,
				current_transition,
				transition_layout,
				existing_transition,
				existing_layout,
				spaces_by_id,
				clearance + EPSILON,
				route_notch_depth,
				existing_clearance + EPSILON,
				existing_clearance + wall_depth
			)
		)

		var obstacle_parts := ConnectorGeometry.subtract_regions(
			footprint,
			shared_portal_regions
		)

		for obstacle: PackedVector2Array in obstacle_parts:
			if obstacle.size() >= 3:
				obstacles.append(obstacle)

	return obstacles


static func _astar_route(
	start: Vector2,
	finish: Vector2,
	obstacles: Array[PackedVector2Array],
	clearance: float,
	requested_step: float
) -> PackedVector2Array:
	var min_x := minf(start.x, finish.x)
	var min_y := minf(start.y, finish.y)
	var max_x := maxf(start.x, finish.x)
	var max_y := maxf(start.y, finish.y)

	for polygon: PackedVector2Array in obstacles:
		for point: Vector2 in polygon:
			min_x = minf(min_x, point.x)
			min_y = minf(min_y, point.y)
			max_x = maxf(max_x, point.x)
			max_y = maxf(max_y, point.y)

	var margin := GRID_MARGIN + clearance

	min_x -= margin
	min_y -= margin
	max_x += margin
	max_y += margin

	var extent := Vector2(
		max_x - min_x,
		max_y - min_y
	)

	var step := maxf(
		requested_step,
		maxf(
			extent.x / float(GRID_MAX_AXIS - 1),
			extent.y / float(GRID_MAX_AXIS - 1)
		)
	)

	var width := ceili(extent.x / step) + 1
	var height := ceili(extent.y / step) + 1

	if width < 3 or height < 3:
		return PackedVector2Array()

	if width > GRID_MAX_AXIS or height > GRID_MAX_AXIS:
		return PackedVector2Array()

	if width * height > GRID_MAX_CELLS:
		return PackedVector2Array()

	var origin := Vector2(min_x, min_y)
	var half_cell := Vector2.ONE * step * 0.5

	var grid := AStarGrid2D.new()

	grid.region = Rect2i(
		Vector2i.ZERO,
		Vector2i(width, height)
	)

	grid.cell_size = Vector2.ONE * step
	grid.offset = origin + half_cell

	grid.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	grid.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES

	grid.update()

	var raster_clearance := clearance + step * 0.71

	for y in range(height):
		for x in range(width):
			var cell_id := Vector2i(x, y)
			var cell_center := grid.get_point_position(cell_id)

			if not _point_is_clear(
				cell_center,
				obstacles,
				raster_clearance
			):
				grid.set_point_solid(cell_id, true)

	var start_id := _world_to_cell(
		start,
		grid.offset,
		step,
		width,
		height
	)

	var finish_id := _world_to_cell(
		finish,
		grid.offset,
		step,
		width,
		height
	)

	if grid.is_point_solid(start_id):
		return PackedVector2Array()

	if grid.is_point_solid(finish_id):
		return PackedVector2Array()

	var ids: Array = grid.get_id_path(
		start_id,
		finish_id,
		false
	)

	if ids.size() < 2:
		return PackedVector2Array()

	var path := PackedVector2Array()

	for id: Vector2i in ids:
		path.append(grid.get_point_position(id))

	# Проверяем соединение точных координат с крайними ячейками.
	if not _segment_is_clear(
		start,
		path[0],
		obstacles,
		clearance,
		step * 0.2
	):
		return PackedVector2Array()

	if not _segment_is_clear(
		path[-1],
		finish,
		obstacles,
		clearance,
		step * 0.2
	):
		return PackedVector2Array()

	# Убираем короткие технические сегменты между точными
	# координатами и центрами крайних ячеек.
	# Теперь скругление работает с полноценными участками маршрута.
	path[0] = start
	path[path.size() - 1] = finish

	return path



static func _world_to_cell(
	point: Vector2,
	offset: Vector2,
	step: float,
	width: int,
	height: int
) -> Vector2i:
	var x := clampi(
		roundi((point.x - offset.x) / step),
		0,
		width - 1
	)

	var y := clampi(
		roundi((point.y - offset.y) / step),
		0,
		height - 1
	)

	return Vector2i(x, y)


static func _simplify_path(
	path: PackedVector2Array,
	obstacles: Array[PackedVector2Array],
	clearance: float,
	step: float
) -> PackedVector2Array:
	if path.size() <= 2:
		return path

	var result := PackedVector2Array()
	var index := 0

	result.append(path[0])

	while index < path.size() - 1:
		var next_index := index + 1

		for candidate_index in range(
			path.size() - 1,
			index,
			-1
		):
			if _segment_is_clear(
				path[index],
				path[candidate_index],
				obstacles,
				clearance,
				minf(0.15, step * 0.25)
			):
				next_index = candidate_index
				break

		result.append(path[next_index])
		index = next_index

	return result


static func _round_polyline(
	path: PackedVector2Array,
	radius: float,
	step: float
) -> PackedVector2Array:
	if path.size() < 3 or radius <= 0.05:
		return path

	var result := PackedVector2Array()
	result.append(path[0])

	for i in range(1, path.size() - 1):
		var previous := path[i - 1]
		var corner := path[i]
		var next := path[i + 1]

		var incoming_vector := corner - previous
		var outgoing_vector := next - corner

		var incoming_length := incoming_vector.length()
		var outgoing_length := outgoing_vector.length()

		if incoming_length < EPSILON or outgoing_length < EPSILON:
			continue

		var incoming := incoming_vector / incoming_length
		var outgoing := outgoing_vector / outgoing_length

		var dot_value := clampf(
			incoming.dot(outgoing),
			-1.0,
			1.0
		)

		var turn_angle := acos(dot_value)

		if turn_angle < 0.08:
			continue

		if turn_angle > PI - 0.08:
			return PackedVector2Array()

		var tangent_distance := radius * tan(
			turn_angle * 0.5
		)

		if tangent_distance > minf(
			incoming_length,
			outgoing_length
		) * 0.44:
			return PackedVector2Array()

		var tangent_start := (
			corner - incoming * tangent_distance
		)

		var tangent_end := (
			corner + outgoing * tangent_distance
		)

		var turn_sign := signf(
			incoming.cross(outgoing)
		)

		if absf(turn_sign) < 0.5:
			continue

		var normal := Vector2(
			-incoming.y,
			incoming.x
		) * turn_sign

		var center := tangent_start + normal * radius

		var start_angle := (
			tangent_start - center
		).angle()

		var end_angle := (
			tangent_end - center
		).angle()

		var angle_delta := end_angle - start_angle

		if turn_sign > 0.0:
			while angle_delta < 0.0:
				angle_delta += TAU
		else:
			while angle_delta > 0.0:
				angle_delta -= TAU

		if result[-1].distance_to(tangent_start) > 0.02:
			result.append(tangent_start)

		var arc_length := absf(angle_delta) * radius

		var arc_steps := clampi(
			ceili(arc_length / maxf(0.12, step * 0.4)),
			3,
			32
		)

		for arc_index in range(1, arc_steps):
			var t := float(arc_index) / float(arc_steps)
			var angle := start_angle + angle_delta * t

			result.append(
				center + Vector2(cos(angle), sin(angle)) * radius
			)

		result.append(tangent_end)

	if result[-1].distance_to(path[-1]) > 0.02:
		result.append(path[-1])

	return result


static func _polyline_is_clear(
	path: PackedVector2Array,
	obstacles: Array[PackedVector2Array],
	clearance: float,
	step: float
) -> bool:
	if path.size() < 2:
		return false

	for i in range(path.size() - 1):
		if not _segment_is_clear(
			path[i],
			path[i + 1],
			obstacles,
			clearance,
			minf(0.12, step * 0.2)
		):
			return false

	return true


static func _segment_is_clear(
	a: Vector2,
	b: Vector2,
	obstacles: Array[PackedVector2Array],
	clearance: float,
	sample_step: float
) -> bool:
	var length := a.distance_to(b)

	var samples := maxi(
		2,
		ceili(length / maxf(0.05, sample_step))
	)

	for i in range(samples + 1):
		var point := a.lerp(
			b,
			float(i) / float(samples)
		)

		if not _point_is_clear(
			point,
			obstacles,
			clearance
		):
			return false

	return true


static func _point_is_clear(
	point: Vector2,
	obstacles: Array[PackedVector2Array],
	clearance: float
) -> bool:
	for polygon: PackedVector2Array in obstacles:
		if Geometry2D.is_point_in_polygon(point, polygon):
			return false

		for i in range(polygon.size()):
			var a := polygon[i]
			var b := polygon[(i + 1) % polygon.size()]

			if _distance_point_to_segment(point, a, b) < clearance:
				return false

	return true


static func _distance_point_to_segment(
	point: Vector2,
	a: Vector2,
	b: Vector2
) -> float:
	var segment := b - a
	var length_squared := segment.length_squared()

	if length_squared <= EPSILON:
		return point.distance_to(a)

	var t := clampf(
		(point - a).dot(segment) / length_squared,
		0.0,
		1.0
	)

	return point.distance_to(a + segment * t)


static func _side_outward(side: String) -> Vector2:
	match side:
		"north":
			return Vector2(0.0, -1.0)
		"south":
			return Vector2(0.0, 1.0)
		"east":
			return Vector2(1.0, 0.0)
		"west":
			return Vector2(-1.0, 0.0)

	return Vector2.ZERO


static func _remove_duplicate_points(
	path: PackedVector2Array
) -> PackedVector2Array:
	var result := PackedVector2Array()

	for point: Vector2 in path:
		if result.is_empty():
			result.append(point)
		elif result[-1].distance_to(point) > 0.02:
			result.append(point)

	return result


static func _paths_nearly_equal(
	a: PackedVector3Array,
	b: PackedVector3Array
) -> bool:
	if a.size() != b.size():
		return false

	for i in range(a.size()):
		if a[i].distance_to(b[i]) > 0.05:
			return false

	return true


static func _to_polygon(value: Variant) -> PackedVector2Array:
	var result := PackedVector2Array()

	if typeof(value) != TYPE_ARRAY:
		return result

	for raw_point: Variant in value:
		if typeof(raw_point) == TYPE_ARRAY and raw_point.size() == 2:
			result.append(
				Vector2(
					float(raw_point[0]),
					float(raw_point[1])
				)
			)
		elif raw_point is Vector2:
			result.append(raw_point)

	return result
