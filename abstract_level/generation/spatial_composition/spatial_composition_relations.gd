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

		var geometry_mode := str(
			transition_demands.get(tid, {}).get("geometry_mode", "connector")
		).to_lower()

		if geometry_mode == "connector":
			return Config.DEFAULT_CORRIDOR_CLEARANCE

		if geometry_mode == "shared_wall":
			has_shared_wall = true

	return 0.0 if has_shared_wall else Config.DEFAULT_CORRIDOR_CLEARANCE
