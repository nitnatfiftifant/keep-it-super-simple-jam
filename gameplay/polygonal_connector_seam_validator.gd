extends RefCounted
class_name PolygonalConnectorSeamValidator

const POSITION_EPSILON := 0.08
const SeamValidator = preload(
	"res://gameplay/polygonal_connector_seam_validator.gd"
)
const WIDTH_EPSILON := 0.08
const EDGE_EPSILON := 0.025
const AREA_EPSILON := 0.02


static func validate(
	design: LevelDesignModel,
	layout: Dictionary
) -> Array[String]:
	var issues: Array[String] = []
	var spaces := _build_space_lookup(layout)

	_validate_connector_endpoints(design, layout, spaces, issues)
	_validate_shared_space_intersections(design, layout, spaces, issues)
	issues.append_array(
		SeamValidator.validate(design, layout)
	)
	return issues


static func _build_space_lookup(layout: Dictionary) -> Dictionary:
	var result: Dictionary = {}

	for raw_space: Variant in layout.get("spaces", []):
		if typeof(raw_space) != TYPE_DICTIONARY:
			continue

		var space: Dictionary = raw_space
		var space_id := str(space.get("space_id", ""))

		if not space_id.is_empty():
			result[space_id] = space

	return result


static func _validate_connector_endpoints(
	design: LevelDesignModel,
	layout: Dictionary,
	spaces: Dictionary,
	issues: Array[String]
) -> void:
	var connectors_by_transition: Dictionary = {}

	for raw_connector: Variant in layout.get("connectors", []):
		if typeof(raw_connector) != TYPE_DICTIONARY:
			continue

		var connector: Dictionary = raw_connector
		var transition_id := str(connector.get("transition_id", ""))

		if transition_id.is_empty():
			continue

		connectors_by_transition[transition_id] = connector

	for raw_transition: Variant in layout.get("transitions", []):
		if typeof(raw_transition) != TYPE_DICTIONARY:
			continue

		var transition_layout: Dictionary = raw_transition
		var transition_id := str(
			transition_layout.get("transition_id", "")
		)

		if not design.transitions.has(transition_id):
			continue

		if not connectors_by_transition.has(transition_id):
			continue

		var transition: Dictionary = design.transitions[transition_id]
		var connector: Dictionary = connectors_by_transition[transition_id]

		var from_id := str(transition.get("from_space_id", ""))
		var to_id := str(transition.get("to_space_id", ""))

		if not spaces.has(from_id) or not spaces.has(to_id):
			continue

		var from_space: Dictionary = spaces[from_id]
		var to_space: Dictionary = spaces[to_id]

		var width := float(transition_layout.get("width", 0.0))

		if width <= 0.0:
			issues.append(
				"Переход %s имеет некорректную ширину портала." % transition_id
			)
			continue

		var start := _read_vector3(connector.get("start", []))
		var finish := _read_vector3(connector.get("end", []))

		var left := _read_polygon(connector.get("left_boundary", []))
		var right := _read_polygon(connector.get("right_boundary", []))

		if left.size() < 2 or right.size() < 2:
			issues.append(
				"Соединитель %s не содержит корректных боковых границ." % transition_id
			)
			continue

		var from_side := str(transition_layout.get("from_side", ""))
		var to_side := str(transition_layout.get("to_side", ""))

		var from_offset := float(
			transition_layout.get("from_offset", 0.0)
		)
		var to_offset := float(
			transition_layout.get("to_offset", 0.0)
		)

		_validate_endpoint(
			transition_id,
			"from",
			from_space,
			from_side,
			from_offset,
			width,
			start,
			left[0],
			right[0],
			issues
		)

		_validate_endpoint(
			transition_id,
			"to",
			to_space,
			to_side,
			to_offset,
			width,
			finish,
			left[left.size() - 1],
			right[right.size() - 1],
			issues
		)


static func _validate_endpoint(
	transition_id: String,
	endpoint_name: String,
	space: Dictionary,
	side: String,
	offset: float,
	width: float,
	connector_point: Vector3,
	boundary_a: Vector2,
	boundary_b: Vector2,
	issues: Array[String]
) -> void:
	var center := _read_vector3(space.get("center", []))
	var size := _read_vector2(space.get("size", []))

	if size.x <= 0.0 or size.y <= 0.0:
		issues.append(
			"Переход %s: пространство на конце %s имеет некорректный размер." % [
				transition_id,
				endpoint_name
			]
		)
		return

	var expected := _portal_center(center, size, side, offset)

	if expected == Vector3.INF:
		issues.append(
			"Переход %s: неизвестная сторона портала %s." % [
				transition_id,
				side
			]
		)
		return

	if connector_point.distance_to(expected) > POSITION_EPSILON:
		issues.append(
			"Переход %s: конец соединителя %s смещён от центра портала на %.3f м." % [
				transition_id,
				endpoint_name,
				connector_point.distance_to(expected)
			]
		)

	var midpoint := (boundary_a + boundary_b) * 0.5
	var expected_midpoint := Vector2(expected.x, expected.z)

	if midpoint.distance_to(expected_midpoint) > POSITION_EPSILON:
		issues.append(
			"Переход %s: боковые границы соединителя не центрированы относительно портала %s." % [
				transition_id,
				endpoint_name
			]
		)

	var actual_width := boundary_a.distance_to(boundary_b)

	if absf(actual_width - width) > WIDTH_EPSILON:
		issues.append(
			"Переход %s: ширина входа соединителя %s равна %.3f м вместо %.3f м." % [
				transition_id,
				endpoint_name,
				actual_width,
				width
			]
		)

	var expected_a: Vector2
	var expected_b: Vector2

	match side:
		"north", "south":
			expected_a = expected_midpoint + Vector2(-width * 0.5, 0.0)
			expected_b = expected_midpoint + Vector2(width * 0.5, 0.0)
		"east", "west":
			expected_a = expected_midpoint + Vector2(0.0, -width * 0.5)
			expected_b = expected_midpoint + Vector2(0.0, width * 0.5)
		_:
			return

	var direct_error := (
		boundary_a.distance_to(expected_a)
		+ boundary_b.distance_to(expected_b)
	)

	var reverse_error := (
		boundary_a.distance_to(expected_b)
		+ boundary_b.distance_to(expected_a)
	)

	if minf(direct_error, reverse_error) > WIDTH_EPSILON * 2.0:
		issues.append(
			"Переход %s: поперечное сечение соединителя %s не совпадает с порталом." % [
				transition_id,
				endpoint_name
			]
		)

	if not _portal_fits_boundary(space, side, offset, width):
		issues.append(
			"Переход %s: портал %s не лежит на осевом ребре контура пространства. Стена может перекрывать проход." % [
				transition_id,
				endpoint_name
			]
		)


static func _portal_center(
	center: Vector3,
	size: Vector2,
	side: String,
	offset: float
) -> Vector3:
	match side:
		"north":
			return center + Vector3(offset, 0.0, -size.y * 0.5)
		"south":
			return center + Vector3(offset, 0.0, size.y * 0.5)
		"east":
			return center + Vector3(size.x * 0.5, 0.0, offset)
		"west":
			return center + Vector3(-size.x * 0.5, 0.0, offset)

	return Vector3.INF


static func _portal_fits_boundary(
	space: Dictionary,
	side: String,
	offset: float,
	width: float
) -> bool:
	var center := _read_vector3(space.get("center", []))
	var size := _read_vector2(space.get("size", []))
	var boundary := _read_polygon(space.get("boundary", []))

	if boundary.size() < 3:
		return false

	var portal_center: float
	var fixed_axis: float
	var low: float
	var high: float

	match side:
		"north":
			portal_center = center.x + offset
			fixed_axis = center.z - size.y * 0.5
		"south":
			portal_center = center.x + offset
			fixed_axis = center.z + size.y * 0.5
		"east":
			portal_center = center.z + offset
			fixed_axis = center.x + size.x * 0.5
		"west":
			portal_center = center.z + offset
			fixed_axis = center.x - size.x * 0.5
		_:
			return false

	low = portal_center - width * 0.5
	high = portal_center + width * 0.5

	var intervals: Array[Vector2] = []

	for i in range(boundary.size()):
		var a := boundary[i]
		var b := boundary[(i + 1) % boundary.size()]

		var is_matching_edge := false
		var axis_a := 0.0
		var axis_b := 0.0

		match side:
			"north", "south":
				is_matching_edge = (
					absf(a.y - fixed_axis) <= EDGE_EPSILON
					and absf(b.y - fixed_axis) <= EDGE_EPSILON
				)
				axis_a = a.x
				axis_b = b.x

			"east", "west":
				is_matching_edge = (
					absf(a.x - fixed_axis) <= EDGE_EPSILON
					and absf(b.x - fixed_axis) <= EDGE_EPSILON
				)
				axis_a = a.y
				axis_b = b.y

		if not is_matching_edge:
			continue

		var edge_low := minf(axis_a, axis_b)
		var edge_high := maxf(axis_a, axis_b)

		if edge_high - edge_low <= EDGE_EPSILON:
			continue

		intervals.append(Vector2(edge_low, edge_high))

	intervals.sort_custom(
		func(a: Vector2, b: Vector2) -> bool:
			return a.x < b.x
	)

	var cursor := low

	for interval: Vector2 in intervals:
		if interval.y < cursor - EDGE_EPSILON:
			continue

		if interval.x > cursor + EDGE_EPSILON:
			return false

		cursor = maxf(cursor, interval.y)

		if cursor >= high - EDGE_EPSILON:
			return true

	return false


static func _validate_shared_space_intersections(
	design: LevelDesignModel,
	layout: Dictionary,
	spaces: Dictionary,
	issues: Array[String]
) -> void:
	var connectors: Array[Dictionary] = []

	for raw_connector: Variant in layout.get("connectors", []):
		if typeof(raw_connector) != TYPE_DICTIONARY:
			continue

		var connector: Dictionary = raw_connector
		var transition_id := str(connector.get("transition_id", ""))

		if not design.transitions.has(transition_id):
			continue

		var footprint := _read_polygon(connector.get("footprint", []))

		if footprint.size() < 3:
			continue

		var start := _read_vector3(connector.get("start", []))

		connectors.append({
			"id": str(connector.get("connector_id", transition_id)),
			"transition_id": transition_id,
			"polygon": footprint,
			"floor_y": start.y
		})

	for i in range(connectors.size()):
		var a: Dictionary = connectors[i]
		var a_transition: Dictionary = design.transitions[a.transition_id]

		for j in range(i + 1, connectors.size()):
			var b: Dictionary = connectors[j]

			if absf(float(a.floor_y) - float(b.floor_y)) > 0.05:
				continue

			var b_transition: Dictionary = design.transitions[b.transition_id]

			var shared_space_id := _shared_endpoint_space(
				a_transition,
				b_transition
			)

			if shared_space_id.is_empty():
				continue

			if not spaces.has(shared_space_id):
				continue

			var intersections := Geometry2D.intersect_polygons(
				a.polygon,
				b.polygon
			)

			if intersections.is_empty():
				continue

			var shared_boundary := _read_polygon(
				spaces[shared_space_id].get("boundary", [])
			)

			if shared_boundary.size() < 3:
				issues.append(
					"Не удалось проверить общую область соединителей %s и %s: отсутствует контур пространства %s." % [
						a.id,
						b.id,
						shared_space_id
					]
				)
				continue

			for intersection: PackedVector2Array in intersections:
				# The overlap inside the shared room is intentional:
				# both connectors must physically reach their doorway.
				# Only the part outside that room is a collision.
				var outside_parts := Geometry2D.clip_polygons(
					intersection,
					shared_boundary
				)

				for outside: PackedVector2Array in outside_parts:
					if outside.size() < 3:
						continue

					if absf(_signed_area(outside)) <= AREA_EPSILON:
						continue

					issues.append(
						"Соединители %s и %s пересекаются за пределами общей комнаты %s." % [
							a.id,
							b.id,
							shared_space_id
						]
					)
					break


static func _shared_endpoint_space(
	a: Dictionary,
	b: Dictionary
) -> String:
	var a_from := str(a.get("from_space_id", ""))
	var a_to := str(a.get("to_space_id", ""))
	var b_from := str(b.get("from_space_id", ""))
	var b_to := str(b.get("to_space_id", ""))

	if a_from == b_from or a_from == b_to:
		return a_from

	if a_to == b_from or a_to == b_to:
		return a_to

	return ""


static func _read_vector2(value: Variant) -> Vector2:
	if typeof(value) == TYPE_ARRAY and value.size() >= 2:
		return Vector2(float(value[0]), float(value[1]))

	return Vector2.ZERO


static func _read_vector3(value: Variant) -> Vector3:
	if typeof(value) == TYPE_ARRAY and value.size() >= 3:
		return Vector3(
			float(value[0]),
			float(value[1]),
			float(value[2])
		)

	return Vector3.ZERO


static func _read_polygon(value: Variant) -> PackedVector2Array:
	var result := PackedVector2Array()

	if typeof(value) != TYPE_ARRAY:
		return result

	for raw_point: Variant in value:
		if typeof(raw_point) == TYPE_ARRAY and raw_point.size() >= 2:
			result.append(
				Vector2(
					float(raw_point[0]),
					float(raw_point[1])
				)
			)
		elif raw_point is Vector2:
			result.append(raw_point)

	return result


static func _signed_area(polygon: PackedVector2Array) -> float:
	var area := 0.0

	for i in range(polygon.size()):
		var a := polygon[i]
		var b := polygon[(i + 1) % polygon.size()]
		area += a.x * b.y - b.x * a.y

	return area * 0.5
