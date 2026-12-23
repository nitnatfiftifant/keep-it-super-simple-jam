extends RefCounted
class_name ConnectorGeometryValidator

const AREA_EPSILON := 0.01


static func get_shared_endpoint_spaces(
	a: Dictionary,
	b: Dictionary
) -> Array[String]:
	var result: Array[String] = []

	var a_from := str(a.get("from_space_id", ""))
	var a_to := str(a.get("to_space_id", ""))
	var b_from := str(b.get("from_space_id", ""))
	var b_to := str(b.get("to_space_id", ""))

	for space_id in [a_from, a_to]:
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

	for space_id in shared_space_ids:
		if not spaces.has(space_id):
			continue

		var space: Dictionary = spaces[space_id]
		var polygon := _to_polygon(space.get("boundary", []))

		if polygon.size() >= 3:
			result.append(polygon)

	return result


static func get_intersection_outside_shared_spaces(
	footprint_a: PackedVector2Array,
	footprint_b: PackedVector2Array,
	shared_space_polygons: Array[PackedVector2Array]
) -> Array[PackedVector2Array]:
	var intersections := Geometry2D.intersect_polygons(
		footprint_a,
		footprint_b
	)

	var remaining: Array[PackedVector2Array] = []

	for intersection: PackedVector2Array in intersections:
		if intersection.size() < 3:
			continue

		var fragments: Array[PackedVector2Array] = [intersection]

		# Sequential difference implements subtraction of the union
		# of all shared endpoint spaces.
		for shared_polygon: PackedVector2Array in shared_space_polygons:
			if shared_polygon.size() < 3:
				continue

			var next_fragments: Array[PackedVector2Array] = []

			for fragment: PackedVector2Array in fragments:
				var difference := Geometry2D.clip_polygons(
					fragment,
					shared_polygon
				)

				for part: PackedVector2Array in difference:
					if part.size() >= 3:
						next_fragments.append(part)

			fragments = next_fragments

			if fragments.is_empty():
				break

		for fragment: PackedVector2Array in fragments:
			if absf(_signed_area(fragment)) > AREA_EPSILON:
				remaining.append(fragment)

	return remaining


static func get_intersection_outside_shared_area(
	footprint_a: PackedVector2Array,
	footprint_b: PackedVector2Array,
	shared_space_polygons: Array[PackedVector2Array]
) -> float:
	var outside := get_intersection_outside_shared_spaces(
		footprint_a,
		footprint_b,
		shared_space_polygons
	)

	var total_area := 0.0

	for polygon: PackedVector2Array in outside:
		total_area += absf(_signed_area(polygon))

	return total_area


static func has_invalid_intersection(
	footprint_a: PackedVector2Array,
	footprint_b: PackedVector2Array,
	shared_space_polygons: Array[PackedVector2Array],
	minimum_invalid_area: float = AREA_EPSILON
) -> bool:
	return get_intersection_outside_shared_area(
		footprint_a,
		footprint_b,
		shared_space_polygons
	) > minimum_invalid_area


static func subtract_shared_spaces(
	footprint: PackedVector2Array,
	shared_space_polygons: Array[PackedVector2Array]
) -> Array[PackedVector2Array]:
	var fragments: Array[PackedVector2Array] = []

	if footprint.size() >= 3:
		fragments.append(footprint)

	for shared_polygon: PackedVector2Array in shared_space_polygons:
		if shared_polygon.size() < 3:
			continue

		var next_fragments: Array[PackedVector2Array] = []

		for fragment: PackedVector2Array in fragments:
			var difference := Geometry2D.clip_polygons(
				fragment,
				shared_polygon
			)

			for part: PackedVector2Array in difference:
				if part.size() >= 3:
					next_fragments.append(part)

		fragments = next_fragments

		if fragments.is_empty():
			break

	return fragments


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
