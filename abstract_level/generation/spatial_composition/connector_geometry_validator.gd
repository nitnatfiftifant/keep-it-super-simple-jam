extends RefCounted
class_name ConnectorGeometryValidator

const AREA_EPSILON := 0.01
const GEOMETRY_EPSILON := 0.002


static func build_transition_layout_lookup(layout: Dictionary) -> Dictionary:
	var result: Dictionary = {}

	for raw_entry: Variant in layout.get("transitions", []):
		if typeof(raw_entry) != TYPE_DICTIONARY:
			continue

		var entry: Dictionary = raw_entry
		var transition_id := str(entry.get("transition_id", ""))

		if not transition_id.is_empty():
			result[transition_id] = entry

	return result


static func get_shared_endpoint_spaces(
	a: Dictionary,
	b: Dictionary
) -> Array[String]:
	var result: Array[String] = []

	var a_from := str(a.get("from_space_id", ""))
	var a_to := str(a.get("to_space_id", ""))
	var b_from := str(b.get("from_space_id", ""))
	var b_to := str(b.get("to_space_id", ""))

	for space_id: String in [a_from, a_to]:
		if space_id.is_empty():
			continue

		if space_id in [b_from, b_to] and not result.has(space_id):
			result.append(space_id)

	return result


static func get_shared_space_polygons(
	shared_space_ids: Array[String],
	spaces: Dictionary
) -> Array[PackedVector2Array]:
	var result: Array[PackedVector2Array] = []

	for space_id: String in shared_space_ids:
		if not spaces.has(space_id):
			continue

		var space: Dictionary = spaces[space_id]
		var polygon := _to_polygon(space.get("boundary", []))

		if polygon.size() >= 3:
			result.append(polygon)

	return result


# Возвращает только ту часть помещения, которая непосредственно примыкает
# к порталу. Полная площадь помещения никогда не становится разрешённой зоной.
static func get_endpoint_portal_approach_regions(
	space: Dictionary,
	transition: Dictionary,
	transition_layout: Dictionary,
	space_id: String,
	half_width: float,
	depth: float
) -> Array[PackedVector2Array]:
	var result: Array[PackedVector2Array] = []

	if half_width <= 0.0 or depth <= 0.0:
		return result

	var boundary := _to_polygon(space.get("boundary", []))

	if boundary.size() < 3:
		return result

	var center_data: Array = space.get("center", [])
	var size_data: Array = space.get("size", [])

	if center_data.size() != 3 or size_data.size() != 2:
		return result

	var center := Vector3(
		float(center_data[0]),
		float(center_data[1]),
		float(center_data[2])
	)

	var size := Vector2(
		float(size_data[0]),
		float(size_data[1])
	)

	if size.x <= 0.0 or size.y <= 0.0:
		return result

	var from_id := str(transition.get("from_space_id", ""))
	var to_id := str(transition.get("to_space_id", ""))

	var endpoints: Array[Dictionary] = []

	if from_id == space_id:
		endpoints.append({
			"side": str(transition_layout.get("from_side", "")),
			"offset": float(transition_layout.get("from_offset", 0.0))
		})

	if to_id == space_id:
		endpoints.append({
			"side": str(transition_layout.get("to_side", "")),
			"offset": float(transition_layout.get("to_offset", 0.0))
		})

	for endpoint: Dictionary in endpoints:
		var notch := _portal_approach_rectangle(
			center,
			size,
			str(endpoint.get("side", "")),
			float(endpoint.get("offset", 0.0)),
			half_width,
			depth
		)

		if notch.size() < 3:
			continue

		var clipped := Geometry2D.intersect_polygons(
			boundary,
			notch
		)

		for region: PackedVector2Array in clipped:
			if region.size() >= 3 and absf(_signed_area(region)) > AREA_EPSILON * 0.1:
				result.append(region)

	return result


# Вычисляет допустимую общую область двух портальных подходов.
# В отличие от прежней логики это не вся общая комната, а только
# пересечение локальных областей у конкретных порталов обоих переходов.
static func get_shared_portal_overlap_regions(
	shared_space_ids: Array[String],
	transition_a: Dictionary,
	layout_a: Dictionary,
	transition_b: Dictionary,
	layout_b: Dictionary,
	spaces: Dictionary,
	half_width_a: float,
	depth_a: float,
	half_width_b: float,
	depth_b: float
) -> Array[PackedVector2Array]:
	var result: Array[PackedVector2Array] = []

	for space_id: String in shared_space_ids:
		if not spaces.has(space_id):
			continue

		var space: Dictionary = spaces[space_id]

		var regions_a := get_endpoint_portal_approach_regions(
			space,
			transition_a,
			layout_a,
			space_id,
			half_width_a,
			depth_a
		)

		var regions_b := get_endpoint_portal_approach_regions(
			space,
			transition_b,
			layout_b,
			space_id,
			half_width_b,
			depth_b
		)

		for region_a: PackedVector2Array in regions_a:
			for region_b: PackedVector2Array in regions_b:
				var intersections := Geometry2D.intersect_polygons(
					region_a,
					region_b
				)

				for overlap: PackedVector2Array in intersections:
					if (
						overlap.size() >= 3
						and absf(_signed_area(overlap)) > AREA_EPSILON * 0.1
					):
						result.append(overlap)

	return result


static func _portal_approach_rectangle(
	center: Vector3,
	size: Vector2,
	side: String,
	offset: float,
	half_width: float,
	depth: float
) -> PackedVector2Array:
	var polygon := PackedVector2Array()

	var half := maxf(half_width, GEOMETRY_EPSILON)
	var inward_depth := maxf(depth, GEOMETRY_EPSILON)

	match side:
		"north":
			var z := center.z - size.y * 0.5
			var x := center.x + offset

			polygon = PackedVector2Array([
				Vector2(x - half, z),
				Vector2(x + half, z),
				Vector2(x + half, z + inward_depth),
				Vector2(x - half, z + inward_depth)
			])

		"south":
			var z := center.z + size.y * 0.5
			var x := center.x + offset

			polygon = PackedVector2Array([
				Vector2(x - half, z - inward_depth),
				Vector2(x + half, z - inward_depth),
				Vector2(x + half, z),
				Vector2(x - half, z)
			])

		"east":
			var x := center.x + size.x * 0.5
			var z := center.z + offset

			polygon = PackedVector2Array([
				Vector2(x - inward_depth, z - half),
				Vector2(x, z - half),
				Vector2(x, z + half),
				Vector2(x - inward_depth, z + half)
			])

		"west":
			var x := center.x - size.x * 0.5
			var z := center.z + offset

			polygon = PackedVector2Array([
				Vector2(x, z - half),
				Vector2(x + inward_depth, z - half),
				Vector2(x + inward_depth, z + half),
				Vector2(x, z + half)
			])

	return polygon


# Вычитает последовательность разрешённых локальных областей из полигона.
static func subtract_regions(
	source: PackedVector2Array,
	regions: Array[PackedVector2Array]
) -> Array[PackedVector2Array]:
	var fragments: Array[PackedVector2Array] = []

	if source.size() < 3:
		return fragments

	fragments.append(source)

	for region: PackedVector2Array in regions:
		if region.size() < 3:
			continue

		var next_fragments: Array[PackedVector2Array] = []

		for fragment: PackedVector2Array in fragments:
			var difference := Geometry2D.clip_polygons(
				fragment,
				region
			)

			for part: PackedVector2Array in difference:
				if (
					part.size() >= 3
					and absf(_signed_area(part)) > AREA_EPSILON * 0.1
				):
					next_fragments.append(part)

		fragments = next_fragments

		if fragments.is_empty():
			break

	return fragments


static func get_intersection_outside_shared_spaces(
	footprint_a: PackedVector2Array,
	footprint_b: PackedVector2Array,
	allowed_regions: Array[PackedVector2Array]
) -> Array[PackedVector2Array]:
	var intersections := Geometry2D.intersect_polygons(
		footprint_a,
		footprint_b
	)

	var remaining: Array[PackedVector2Array] = []

	for intersection: PackedVector2Array in intersections:
		if intersection.size() < 3:
			continue

		var fragments := subtract_regions(
			intersection,
			allowed_regions
		)

		for fragment: PackedVector2Array in fragments:
			if absf(_signed_area(fragment)) > AREA_EPSILON:
				remaining.append(fragment)

	return remaining


static func get_intersection_outside_shared_area(
	footprint_a: PackedVector2Array,
	footprint_b: PackedVector2Array,
	allowed_regions: Array[PackedVector2Array]
) -> float:
	var outside := get_intersection_outside_shared_spaces(
		footprint_a,
		footprint_b,
		allowed_regions
	)

	var total_area := 0.0

	for polygon: PackedVector2Array in outside:
		total_area += absf(_signed_area(polygon))

	return total_area


static func has_invalid_intersection(
	footprint_a: PackedVector2Array,
	footprint_b: PackedVector2Array,
	allowed_regions: Array[PackedVector2Array],
	minimum_invalid_area: float = AREA_EPSILON
) -> bool:
	return get_intersection_outside_shared_area(
		footprint_a,
		footprint_b,
		allowed_regions
	) > minimum_invalid_area


# Старый API оставлен для совместимости с другими потребителями.
static func subtract_shared_spaces(
	footprint: PackedVector2Array,
	shared_space_polygons: Array[PackedVector2Array]
) -> Array[PackedVector2Array]:
	return subtract_regions(
		footprint,
		shared_space_polygons
	)


static func _to_polygon(value: Variant) -> PackedVector2Array:
	var result := PackedVector2Array()

	if typeof(value) != TYPE_ARRAY:
		return result

	for raw_point: Variant in value:
		if typeof(raw_point) == TYPE_ARRAY and raw_point.size() >= 2:
			result.append(Vector2(
				float(raw_point[0]),
				float(raw_point[1])
			))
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
