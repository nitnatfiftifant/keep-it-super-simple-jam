extends RefCounted
class_name PolygonalConnectorSeamValidator

const POSITION_EPSILON := 0.08
const WIDTH_EPSILON := 0.08
const EDGE_EPSILON := 0.025
const AREA_EPSILON := 0.02
const ConnectorGeometry = preload(
	"res://abstract_level/generation/spatial_composition/connector_geometry_validator.gd"
)

static func validate(
	design: LevelDesignModel,
	layout: Dictionary
) -> Array[String]:
	var issues: Array[String] = []
	var spaces := _build_space_lookup(layout)

	_validate_connector_endpoints(design, layout, spaces, issues)
	_validate_connector_space_intersections(design, layout, spaces, issues)
	_validate_shared_space_intersections(design, layout, spaces, issues)

	return issues

static func _validate_connector_space_intersections(
	design: LevelDesignModel,
	layout: Dictionary,
	spaces: Dictionary,
	issues: Array[String]
) -> void:
	var transition_layouts := ConnectorGeometry.build_transition_layout_lookup(
		layout
	)

	var wall_depth := maxf(
		float(layout.get("wall_thickness", 0.22)),
		EDGE_EPSILON
	)

	for raw_connector: Variant in layout.get("connectors", []):
		if typeof(raw_connector) != TYPE_DICTIONARY:
			continue

		var connector: Dictionary = raw_connector
		var transition_id := str(connector.get("transition_id", ""))

		if not design.transitions.has(transition_id):
			continue

		var transition: Dictionary = design.transitions[transition_id]
		var transition_layout: Dictionary = transition_layouts.get(
			transition_id,
			{}
		)

		var footprint := _read_polygon(
			connector.get("footprint", [])
		)

		if footprint.size() < 3:
			continue

		var start := _read_vector3(
			connector.get("start", [])
		)

		var from_id := str(transition.get("from_space_id", ""))
		var to_id := str(transition.get("to_space_id", ""))

		var portal_width := float(
			transition_layout.get("width", 0.0)
		)

		for space_key: Variant in spaces.keys():
			var space_id := str(space_key)
			var space: Dictionary = spaces[space_key]

			var center := _read_vector3(
				space.get("center", [])
			)

			if absf(center.y - start.y) > 0.05:
				continue

			var boundary := _read_polygon(
				space.get("boundary", [])
			)

			if boundary.size() < 3:
				continue

			var allowed_regions: Array[PackedVector2Array] = []

			if (
				space_id == from_id
				or space_id == to_id
			) and portal_width > 0.0:
				allowed_regions = (
					ConnectorGeometry.get_endpoint_portal_approach_regions(
						space,
						transition,
						transition_layout,
						space_id,
						portal_width * 0.5 + EDGE_EPSILON,
						wall_depth
					)
				)

			var outside_area := (
				ConnectorGeometry.get_intersection_outside_shared_area(
					footprint,
					boundary,
					allowed_regions
				)
			)

			if outside_area <= AREA_EPSILON:
				continue

			issues.append(
				"Соединитель %s входит в пространство %s вне локальной зоны портала: %.3f м²." % [
					str(connector.get("connector_id", transition_id)),
					space_id,
					outside_area
				]
			)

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

	var transition_layouts := ConnectorGeometry.build_transition_layout_lookup(
		layout
	)

	var wall_depth := maxf(
		float(layout.get("wall_thickness", 0.22)),
		EDGE_EPSILON
	)

	for raw_connector: Variant in layout.get("connectors", []):
		if typeof(raw_connector) != TYPE_DICTIONARY:
			continue

		var connector: Dictionary = raw_connector
		var transition_id := str(connector.get("transition_id", ""))

		if not design.transitions.has(transition_id):
			continue

		var footprint := _read_polygon(
			connector.get("footprint", [])
		)

		if footprint.size() < 3:
			continue

		var start := _read_vector3(
			connector.get("start", [])
		)

		connectors.append({
			"id": str(connector.get("connector_id", transition_id)),
			"transition_id": transition_id,
			"polygon": footprint,
			"floor_y": start.y
		})

	for i in range(connectors.size()):
		var a: Dictionary = connectors[i]
		var a_id := str(a.get("transition_id", ""))
		var a_transition: Dictionary = design.transitions[a_id]
		var a_layout: Dictionary = transition_layouts.get(a_id, {})
		var a_width := float(a_layout.get("width", 0.0))

		for j in range(i + 1, connectors.size()):
			var b: Dictionary = connectors[j]

			if absf(float(a.floor_y) - float(b.floor_y)) > 0.05:
				continue

			var b_id := str(b.get("transition_id", ""))
			var b_transition: Dictionary = design.transitions[b_id]
			var b_layout: Dictionary = transition_layouts.get(b_id, {})
			var b_width := float(b_layout.get("width", 0.0))

			var shared_ids := ConnectorGeometry.get_shared_endpoint_spaces(
				a_transition,
				b_transition
			)

			var allowed_regions := (
				ConnectorGeometry.get_shared_portal_overlap_regions(
					shared_ids,
					a_transition,
					a_layout,
					b_transition,
					b_layout,
					spaces,
					a_width * 0.5 + EDGE_EPSILON,
					wall_depth,
					b_width * 0.5 + EDGE_EPSILON,
					wall_depth
				)
			)

			var outside_area := (
				ConnectorGeometry.get_intersection_outside_shared_area(
					a.polygon,
					b.polygon,
					allowed_regions
				)
			)

			if outside_area <= AREA_EPSILON:
				continue

			var shared_description := (
				", общие пространства: " + ", ".join(shared_ids)
				if not shared_ids.is_empty()
				else ", общих пространств нет"
			)

			issues.append(
				"Соединители %s и %s пересекаются за пределами общих портальных подходов: %.3f м²%s." % [
					a.get("id", "?"),
					b.get("id", "?"),
					outside_area,
					shared_description
				]
			)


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
