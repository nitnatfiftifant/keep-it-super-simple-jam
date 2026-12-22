extends RefCounted
class_name SpatialSemanticFieldGenerator

## Derives semantic scalar fields from topology semantics and applies openness
## to region geometry before the spatial layout refinement pass.

const PROFILES := ["balanced", "high_tension", "open_exploration"]
const MIN_GEOMETRY_SCALE := 0.72
const MAX_GEOMETRY_SCALE := 1.38


static func apply(model: SpatialCompositionModel, topology: Dictionary, profile_id: String = "balanced") -> Dictionary:
	if model == null or model.regions.is_empty():
		return {"profile_id": profile_id, "region_count": 0, "average_tension": 0.0, "average_openness": 0.0}

	var safe_profile := profile_id if PROFILES.has(profile_id) else "balanced"
	var node_by_id: Dictionary = {}
	for node_value: Variant in topology.get("nodes", []):
		if typeof(node_value) == TYPE_DICTIONARY:
			var node: Dictionary = node_value
			node_by_id[str(node.get("id", ""))] = node

	var progress_field: Dictionary = model.fields.get("backbone_progress", {})
	var optional_field: Dictionary = model.fields.get("optional_branch", {})
	var progress_values: Dictionary = progress_field.get("values", {})
	var optional_values: Dictionary = optional_field.get("values", {})
	var tension_values: Dictionary = {}
	var openness_values: Dictionary = {}
	var total_tension := 0.0
	var total_openness := 0.0

	for region_id_value: Variant in model.regions.keys():
		var region_id := str(region_id_value)
		var region: Dictionary = model.regions[region_id]
		var node_id := str(region.get("source_node_id", ""))
		var node: Dictionary = node_by_id.get(node_id, {})
		var role := str(node.get("role", region.get("source_role", "")))
		var progress := clampf(float(progress_values.get(region_id, 0.0)), 0.0, 1.0)
		var is_optional := float(optional_values.get(region_id, 0.0)) > 0.5

		var tension := 0.18 + progress * 0.62
		if is_optional:
			tension += 0.08
		match role:
			"entry": tension -= 0.12
			"landmark": tension += 0.06
			"exit": tension += 0.12
		tension = clampf(tension, 0.0, 1.0)

		var openness := 0.62
		match role:
			"entry": openness = 0.86
			"exit": openness = 0.72
			"landmark": openness = 0.94
			"junction": openness = 0.70
			"service_area": openness = 0.54
			"functional_area": openness = 0.63
			"optional_area": openness = 0.78

		match safe_profile:
			"high_tension":
				tension = clampf(tension * 1.12 + 0.08, 0.0, 1.0)
				openness -= 0.20 * tension
			"open_exploration":
				tension = clampf(tension * 0.68, 0.0, 1.0)
				openness += 0.18
			"balanced":
				openness -= 0.08 * tension

		openness = clampf(openness, 0.0, 1.0)
		var geometry_scale := lerpf(0.78, 1.28, openness)
		geometry_scale = clampf(geometry_scale, MIN_GEOMETRY_SCALE, MAX_GEOMETRY_SCALE)
		_apply_region_scale(region, geometry_scale)
		var base_radius := Vector2(4.4, 3.5) if str(region.get("region_type", "")) == "backbone_region" else Vector2(3.9, 3.1)
		region["geometry_radius"] = [base_radius.x * geometry_scale, base_radius.y * geometry_scale]
		region["semantic_tension"] = tension
		region["semantic_openness"] = openness
		region["geometry_scale"] = geometry_scale
		model.regions[region_id] = region

		tension_values[region_id] = tension
		openness_values[region_id] = openness
		total_tension += tension
		total_openness += openness

	var count := model.regions.size()
	model.fields["tension"] = {
		"id": "tension",
		"field_type": "semantic_scalar",
		"range": [0.0, 1.0],
		"profile_id": safe_profile,
		"values": tension_values
	}
	model.fields["openness"] = {
		"id": "openness",
		"field_type": "semantic_scalar",
		"range": [0.0, 1.0],
		"profile_id": safe_profile,
		"values": openness_values
	}

	# Propagate regional tension onto the connecting passages. Higher tension
	# produces narrower passages; the physical realization can later turn this
	# into actual corridor dimensions and encounter constraints.
	var connector_tension_values: Dictionary = {}
	var total_connector_width := 0.0
	for connector_id_value: Variant in model.connectors.keys():
		var connector_id := str(connector_id_value)
		var connector: Dictionary = model.connectors[connector_id]
		var from_port: Dictionary = model.ports.get(str(connector.get("from_port_id", "")), {})
		var to_port: Dictionary = model.ports.get(str(connector.get("to_port_id", "")), {})
		var from_region_id := str(from_port.get("region_id", ""))
		var to_region_id := str(to_port.get("region_id", ""))
		var edge_tension := 0.0
		if tension_values.has(from_region_id) and tension_values.has(to_region_id):
			edge_tension = (float(tension_values[from_region_id]) + float(tension_values[to_region_id])) * 0.5
		var base_width := float(connector.get("base_width", connector.get("width", 2.0)))
		var width_factor := lerpf(1.0, 0.58, edge_tension)
		connector["base_width"] = base_width
		connector["semantic_tension"] = edge_tension
		connector["width"] = base_width * width_factor
		model.connectors[connector_id] = connector
		connector_tension_values[connector_id] = edge_tension
		total_connector_width += float(connector["width"])

	model.fields["connector_tension"] = {
		"id": "connector_tension",
		"field_type": "semantic_scalar",
		"range": [0.0, 1.0],
		"profile_id": safe_profile,
		"values": connector_tension_values
	}

	return {
		"profile_id": safe_profile,
		"region_count": count,
		"average_tension": total_tension / float(count),
		"average_openness": total_openness / float(count),
		"average_connector_width": total_connector_width / float(maxi(1, model.connectors.size()))
	}


static func _apply_region_scale(region: Dictionary, scale: float) -> void:
	var center_value: Variant = region.get("center", [0.0, 0.0])
	if typeof(center_value) != TYPE_ARRAY or center_value.size() < 2:
		return
	var center := Vector2(float(center_value[0]), float(center_value[1]))
	var polygon_value: Variant = region.get("polygon", [])
	if typeof(polygon_value) != TYPE_ARRAY or polygon_value.size() < 3:
		return
	var scaled: Array = []
	for point_value: Variant in polygon_value:
		if typeof(point_value) != TYPE_ARRAY or point_value.size() < 2:
			return
		var point := Vector2(float(point_value[0]), float(point_value[1]))
		point = center + (point - center) * scale
		scaled.append([point.x, point.y])
	region["polygon"] = scaled
