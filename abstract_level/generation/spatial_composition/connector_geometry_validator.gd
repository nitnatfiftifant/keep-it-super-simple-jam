extends Node


static func get_shared_endpoint_spaces(
	design: LevelDesignModel,
	transition_a: Dictionary,
	transition_b: Dictionary
) -> Array[String]:
	return []

static func get_intersection_outside_shared_spaces(
	footprint_a: PackedVector2Array,
	footprint_b: PackedVector2Array,
	shared_space_polygons: Array[PackedVector2Array]
) -> Array[PackedVector2Array]:
	return []

static func has_invalid_intersection(
	footprint_a: PackedVector2Array,
	footprint_b: PackedVector2Array,
	shared_space_polygons: Array[PackedVector2Array],
	minimum_invalid_area: float = 0.01
) -> bool:
	return false
	
