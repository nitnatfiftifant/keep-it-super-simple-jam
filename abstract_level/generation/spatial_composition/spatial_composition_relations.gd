
extends RefCounted
class_name SpatialCompositionRelations

const Config = preload(
	"res://abstract_level/generation/spatial_composition/spatial_composition_config.gd"
)


static func space_pair_key(a: String, b: String) -> String:
	return a + "::" + b if a < b else b + "::" + a


static func pair_clearance(
	design: LevelDesignModel,
	transition_demands: Dictionary,
	a: String,
	b: String
) -> float:
	var has_shared_wall := false
	var connector_clearance := 0.0

	var transition_ids: Array = design.transitions.keys()
	transition_ids.sort()

	for tid_value: Variant in transition_ids:
		var tid := str(tid_value)
		var tr: Dictionary = design.transitions[tid]

		var endpoints_match := (
			(str(tr.get("from_space_id", "")) == a and str(tr.get("to_space_id", "")) == b)
			or (str(tr.get("from_space_id", "")) == b and str(tr.get("to_space_id", "")) == a)
		)

		if not endpoints_match:
			continue

		var demand: Dictionary = transition_demands.get(tid, {})

		if bool(demand.get("vertical", false)):
			continue

		var geometry_mode := str(
			demand.get("geometry_mode", "connector")
		).to_lower()

		if geometry_mode == "connector":
			var minimum_length := maxf(
				1.0,
				float(demand.get("min_connector_length_m", 2.0))
			)

			connector_clearance = maxf(
				connector_clearance,
				minimum_length
			)

		elif geometry_mode == "shared_wall":
			has_shared_wall = true

	if connector_clearance > 0.0:
		return connector_clearance

	if has_shared_wall:
		return 0.0

	return Config.DEFAULT_CORRIDOR_CLEARANCE
