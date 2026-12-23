extends RefCounted
class_name SpatialCompositionGeometry

const Config = preload(
	"res://abstract_level/generation/spatial_composition/spatial_composition_config.gd"
)


static func projected_extent(size: Vector2, direction: Vector2) -> float:
	return (
		absf(direction.x) * size.x * 0.5
		+ absf(direction.y) * size.y * 0.5
	)


static func space_port(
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

	return center


static func rects_overlap(a: Rect2, b: Rect2) -> bool:
	return (
		a.position.x < b.end.x - Config.EPSILON
		and b.position.x < a.end.x - Config.EPSILON
		and a.position.y < b.end.y - Config.EPSILON
		and b.position.y < a.end.y - Config.EPSILON
	)


static func portal_coordinate_candidates(
	minimum: float,
	maximum: float,
	desired: float
) -> Array[float]:
	var result: Array[float] = []

	if maximum < minimum:
		return result

	var span := maximum - minimum
	var step_count := clampi(ceili(span / 0.05), 1, 256)

	result.append(clampf(desired, minimum, maximum))

	for i in range(step_count + 1):
		var coordinate := lerpf(
			minimum,
			maximum,
			float(i) / float(step_count)
		)

		var duplicate := false

		for existing: float in result:
			if absf(existing - coordinate) < 0.001:
				duplicate = true
				break

		if not duplicate:
			result.append(coordinate)

	result.sort_custom(
		func(a: float, b: float) -> bool:
			return absf(a - desired) < absf(b - desired)
	)

	return result