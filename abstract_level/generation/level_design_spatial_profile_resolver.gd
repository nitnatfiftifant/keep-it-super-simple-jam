extends RefCounted
class_name LevelDesignSpatialProfileResolver

## Adds character-aware, gameplay-driven metric profiles to the existing
## Spatial Demand dictionary. It does not change mission topology or place geometry.

const PROFILE_SCHEMA_VERSION := 1

const DEFAULT_ACTOR_PROFILE := {
	"capsule_radius_m": 0.32,
	"height_m": 1.8,
	"turning_radius_m": 0.48,
	"side_clearance_m": 0.10,
	"overhead_clearance_m": 0.15,
	"step_height_m": 0.30,
	"max_slope_degrees": 38.0
}


static func apply(
	design: LevelDesignModel,
	demand: Dictionary,
	options: Dictionary = {}
) -> Dictionary:
	var result: Dictionary = demand.duplicate(true)
	result["profile_schema_version"] = PROFILE_SCHEMA_VERSION
	result["actor_profile"] = _resolve_actor_profile(
		options.get("actor_profile", {})
	)
	result["spaces"] = result.get("spaces", {}).duplicate(true)
	result["transitions"] = result.get("transitions", {}).duplicate(true)

	if design == null or int(result.get("schema_version", 0)) != 1:
		return result

	var actor: Dictionary = result.actor_profile
	var level_profile: Dictionary = {}
	var authored_level_profile: Variant = options.get(
		"level_profile",
		options.get("gameplay_profile", {})
	)
	if typeof(authored_level_profile) == TYPE_DICTIONARY:
		level_profile = authored_level_profile.duplicate(true)
	var actor_clear_width := (
		float(actor.capsule_radius_m) * 2.0
		+ float(actor.side_clearance_m) * 2.0
	)
	var actor_clear_height := (
		float(actor.height_m)
		+ float(actor.overhead_clearance_m)
	)
	var actor_turning_diameter := (
		float(actor.turning_radius_m) * 2.0
		+ float(actor.side_clearance_m) * 2.0
	)

	for space_id: String in result.spaces:
		if not design.spaces.has(space_id):
			continue

		var source: Dictionary = design.spaces[space_id]
		var space_demand: Dictionary = result.spaces[space_id].duplicate(true)
		var explicit := _read_space_profile(source)
		var role := str(space_demand.get("role", ""))
		var space_profile := _default_space_profile(role)
		_deep_merge(space_profile, level_profile)
		_deep_merge(space_profile, explicit)

		# Legacy room envelope dimensions and navigable clearance are distinct
		# requirements. A 4.5 m minimum room span must not become a 4.5 m-wide
		# required passage through every part of its polygon.
		var minimum_room_width := maxf(
			float(space_demand.get("min_width_m", 3.0)),
			actor_turning_diameter
		)
		var minimum_passage_width := actor_clear_width
		var minimum_height := maxf(
			float(space_demand.get("clear_height_m", 2.4)),
			actor_clear_height
		)
		var minimum_area := float(space_demand.get("min_area_m2", 9.0))
		var target_area := float(space_demand.get("target_area_m2", 25.0))
		var maximum_area := float(space_demand.get("max_area_m2", 80.0))
		var maximum_aspect := float(space_demand.get("max_aspect_ratio", 3.0))

		var metrics: Dictionary = {
			"floor_area_m2": _metric(
				minimum_area, target_area, maximum_area, "hard", 1.0, "m2"
			),
			"clear_width_m": _metric(
				minimum_passage_width, minimum_passage_width, INF,
				"hard", 1.0, "m"
			),
			"clear_height_m": _metric(
				minimum_height, minimum_height, INF, "hard", 1.0, "m"
			),
			"turning_diameter_m": _metric(
				actor_turning_diameter, actor_turning_diameter, INF,
				"hard", 1.0, "m"
			),
			"aspect_ratio": _metric(
				1.0, minf(maximum_aspect, 1.8), maximum_aspect,
				"target", 0.65, "ratio"
			),
			"compactness": _metric(
				0.0, float(space_profile.get("target_compactness", 0.72)), 1.0,
				"preference", float(space_profile.get("compactness_weight", 0.35)), "ratio"
			),
			"perimeter_m": _metric(
				0.0, float(space_profile.get("target_perimeter_m", 0.0)), INF,
				"preference", 0.2, "m"
			)
		}

		var explicit_metrics: Variant = space_profile.get("metrics", {})
		if typeof(explicit_metrics) == TYPE_DICTIONARY:
			for metric_name: Variant in explicit_metrics:
				var metric_value: Variant = explicit_metrics[metric_name]
				if typeof(metric_value) == TYPE_DICTIONARY:
					var normalized := _normalize_metric(
						metric_value,
						metrics.get(str(metric_name), {})
					)
					metrics[str(metric_name)] = normalized

		# Actor clearance is a physical floor. Gameplay profiles may tighten it,
		# but may never relax it below the actor's actual movement envelope.
		var width_metric: Dictionary = metrics.get("clear_width_m", {}).duplicate(true)
		width_metric["min"] = maxf(minimum_passage_width, float(width_metric.get("min", minimum_passage_width)))
		metrics["clear_width_m"] = width_metric
		var height_metric: Dictionary = metrics.get("clear_height_m", {}).duplicate(true)
		height_metric["min"] = maxf(minimum_height, float(height_metric.get("min", minimum_height)))
		metrics["clear_height_m"] = height_metric
		var turning_metric: Dictionary = metrics.get("turning_diameter_m", {}).duplicate(true)
		turning_metric["min"] = maxf(actor_turning_diameter, float(turning_metric.get("min", actor_turning_diameter)))
		metrics["turning_diameter_m"] = turning_metric

		# Keep legacy demand fields available for V2/V3 and older consumers.
		var area_metric: Dictionary = metrics.get("floor_area_m2", {})
		var area_mode := str(area_metric.get("mode", "hard"))
		if area_metric.has("target"):
			space_demand["target_area_m2"] = maxf(0.1, float(area_metric.target))
		if area_mode == "hard":
			if area_metric.has("min"):
				space_demand["min_area_m2"] = maxf(0.1, float(area_metric.min))
			if area_metric.has("max") and is_finite(float(area_metric.max)):
				space_demand["max_area_m2"] = maxf(0.1, float(area_metric.max))
		else:
			# V2 requires a sizing interval, but soft metrics must not become
			# hidden hard constraints before V4 can evaluate their score.
			space_demand["min_area_m2"] = 0.1
			space_demand["max_area_m2"] = INF
		width_metric = metrics.get("clear_width_m", {})
		if width_metric.has("min") and str(width_metric.get("mode", "hard")) == "hard":
			minimum_passage_width = maxf(minimum_passage_width, float(width_metric.min))
		height_metric = metrics.get("clear_height_m", {})
		if height_metric.has("min"):
			minimum_height = maxf(minimum_height, float(height_metric.min))
			space_demand["clear_height_m"] = minimum_height
		var aspect_metric: Dictionary = metrics.get("aspect_ratio", {})
		var authored_metrics: Dictionary = explicit_metrics if typeof(explicit_metrics) == TYPE_DICTIONARY else {}
		if authored_metrics.has("aspect_ratio"):
			if str(aspect_metric.get("mode", "preference")) == "hard":
				space_demand["max_aspect_ratio"] = maxf(1.0, float(aspect_metric.get("max", 20.0)))
			else:
				space_demand["max_aspect_ratio"] = 20.0

		var shape_value: Variant = space_profile.get("shape", {})
		var shape: Dictionary = shape_value.duplicate(true) if typeof(shape_value) == TYPE_DICTIONARY else {}
		shape["family"] = str(shape.get("family", "polygonal"))
		shape["irregularity"] = clampf(
			float(shape.get("irregularity", 0.25)), 0.0, 1.0
		)
		shape["feature_spacing_m"] = maxf(
			1.2, float(shape.get("feature_spacing_m", 3.0))
		)
		shape["corner_style"] = str(shape.get("corner_style", "sharp"))
		shape["rounding_m"] = maxf(0.0, float(shape.get("rounding_m", 0.0)))
		shape["rounding_ratio"] = clampf(float(shape.get(
			"rounding_ratio",
			0.36 if shape.family == "elliptic" else (0.10 if shape.family == "organic" else 0.0)
		)), 0.0, 0.48)
		shape["minimum_clear_width_m"] = minimum_passage_width

		var environment_value: Variant = space_profile.get("environment", {})
		var environment: Dictionary = environment_value.duplicate(true) if typeof(environment_value) == TYPE_DICTIONARY else {}
		environment["boundary_mode"] = str(
			environment.get("boundary_mode", "architectural")
		)
		environment["ceiling_mode"] = str(
			environment.get("ceiling_mode", "enclosed")
		)

		space_demand["min_width_m"] = minimum_room_width
		space_demand["clear_height_m"] = minimum_height
		space_demand["metric_profile"] = {
			"schema_version": PROFILE_SCHEMA_VERSION,
			"role": role,
			"gameplay_intent": str(space_profile.get("gameplay_intent", "")),
			"tension": clampf(float(space_profile.get("tension", 0.5)), 0.0, 1.0),
			"actor_profile": actor.duplicate(true),
			"metrics": metrics,
			"shape": shape,
			"environment": environment
		}
		result.spaces[space_id] = space_demand

	for transition_id: String in result.transitions:
		var transition_demand: Dictionary = result.transitions[transition_id].duplicate(true)
		var width_min := maxf(
			float(transition_demand.get("min_width_m", 1.2)),
			actor_clear_width
		)
		var width_target := maxf(
			float(transition_demand.get("preferred_width_m", 2.0)),
			width_min
		)
		var height_min := maxf(
			float(transition_demand.get("min_clear_height_m", 2.4)),
			actor_clear_height
		)
		var transition_source: Dictionary = design.transitions.get(transition_id, {})
		var from_space_id := str(transition_source.get("from_space_id", ""))
		var to_space_id := str(transition_source.get("to_space_id", ""))
		var from_role := str(design.spaces.get(from_space_id, {}).get("spatial_role", ""))
		var to_role := str(design.spaces.get(to_space_id, {}).get("spatial_role", ""))
		var transition_context := "%s %s %s" % [
			str(transition_source.get("kind", "connection")),
			from_role,
			to_role
		]
		var explicit_transition := _read_transition_profile(transition_source)
		var transition_profile := _default_transition_profile(transition_context)
		_deep_merge(transition_profile, explicit_transition)

		var transition_metrics: Dictionary = {
			"clear_width_m": _metric(
				width_min, width_target, INF, "hard", 1.0, "m"
			),
			"clear_height_m": _metric(
				height_min, height_min, INF, "hard", 1.0, "m"
			),
			"path_length_m": _metric(
				float(transition_demand.get("min_connector_length_m", 0.0)),
				float(transition_demand.get("preferred_connector_length_m", 0.0)),
				INF, "target", 0.5, "m"
			)
		}
		var profile_metrics: Variant = transition_profile.get("metrics", {})
		if typeof(profile_metrics) == TYPE_DICTIONARY:
			for metric_name: Variant in profile_metrics:
				if typeof(profile_metrics[metric_name]) == TYPE_DICTIONARY:
					transition_metrics[str(metric_name)] = _normalize_metric(
						profile_metrics[metric_name],
						transition_metrics.get(str(metric_name), {})
					)

		var transition_width_metric: Dictionary = transition_metrics.get("clear_width_m", {}).duplicate(true)
		transition_width_metric["min"] = maxf(width_min, float(transition_width_metric.get("min", width_min)))
		if str(transition_width_metric.get("mode", "hard")) == "hard":
			width_min = float(transition_width_metric["min"])
			var hard_width_max := float(transition_width_metric.get("max", INF))
			if hard_width_max < width_min:
				_add_issue(result, "ERROR", "TRANSITION_WIDTH_PROFILE_INVALID", "Hard clear_width_m range is impossible for Transition %s." % transition_id)
			else:
				width_target = clampf(width_target, width_min, hard_width_max)
		elif str(transition_width_metric.get("mode", "hard")) == "target":
			width_target = maxf(width_min, float(transition_width_metric.get("target", width_target)))
		transition_metrics["clear_width_m"] = transition_width_metric
		var transition_height_metric: Dictionary = transition_metrics.get("clear_height_m", {}).duplicate(true)
		transition_height_metric["min"] = maxf(height_min, float(transition_height_metric.get("min", height_min)))
		if str(transition_height_metric.get("mode", "hard")) == "hard":
			height_min = float(transition_height_metric["min"])
			if float(transition_height_metric.get("max", INF)) < height_min:
				_add_issue(result, "ERROR", "TRANSITION_HEIGHT_PROFILE_INVALID", "Hard clear_height_m range is impossible for Transition %s." % transition_id)
		transition_metrics["clear_height_m"] = transition_height_metric
		var path_metric: Dictionary = transition_metrics.get("path_length_m", {})
		if str(path_metric.get("mode", "target")) == "hard":
			var path_min := maxf(1.0, float(path_metric.get("min", 1.0)))
			var path_max := float(path_metric.get("max", INF))
			if path_max < path_min:
				_add_issue(result, "ERROR", "TRANSITION_PATH_PROFILE_INVALID", "Hard path_length_m range is impossible for Transition %s." % transition_id)
			else:
				transition_demand["min_connector_length_m"] = path_min
				if float(transition_demand["min_connector_length_m"]) > path_max:
					_add_issue(result, "ERROR", "TRANSITION_PATH_PROFILE_INVALID", "Hard path_length_m minimum conflicts with the maximum for Transition %s." % transition_id)
				else:
					transition_demand["preferred_connector_length_m"] = clampf(
						float(transition_demand.get("preferred_connector_length_m", path_min)),
						path_min,
						path_max
					)
		elif str(path_metric.get("mode", "target")) == "target":
			transition_demand["preferred_connector_length_m"] = maxf(
				float(transition_demand.get("min_connector_length_m", 0.0)),
				float(path_metric.get("target", transition_demand.get("preferred_connector_length_m", 3.0)))
			)
		transition_profile["metrics"] = transition_metrics
		transition_profile["actor_profile"] = actor.duplicate(true)
		transition_profile["curvature_m"] = maxf(0.0, float(transition_profile.get("curvature_m", 0.0)))
		transition_profile["width_variation"] = clampf(
			float(transition_profile.get("width_variation", 0.0)), 0.0, 0.75
		)
		transition_profile["path_family"] = str(transition_profile.get("path_family", "bent"))
		transition_profile["boundary_mode"] = str(transition_profile.get("boundary_mode", "architectural"))
		transition_profile["ceiling_mode"] = str(transition_profile.get("ceiling_mode", "enclosed"))
		transition_demand["min_width_m"] = width_min
		transition_demand["preferred_width_m"] = width_target
		transition_demand["min_clear_height_m"] = height_min
		transition_demand["metric_profile"] = transition_profile
		result.transitions[transition_id] = transition_demand

	return result


static func _resolve_actor_profile(value: Variant) -> Dictionary:
	var result: Dictionary = DEFAULT_ACTOR_PROFILE.duplicate(true)
	if typeof(value) == TYPE_DICTIONARY:
		_deep_merge(result, value)
	for key: String in [
		"capsule_radius_m", "height_m", "turning_radius_m",
		"side_clearance_m", "overhead_clearance_m", "step_height_m"
	]:
		result[key] = maxf(0.01, float(result.get(key, DEFAULT_ACTOR_PROFILE[key])))
	result["max_slope_degrees"] = clampf(
		float(result.get("max_slope_degrees", 38.0)), 1.0, 89.0
	)
	return result


static func _read_space_profile(source: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	var direct: Variant = source.get("spatial_character_profile", {})
	if typeof(direct) == TYPE_DICTIONARY:
		_deep_merge(result, direct)
	var properties: Variant = source.get("target_properties", {})
	if typeof(properties) == TYPE_DICTIONARY:
		var nested: Variant = properties.get(
			"spatial_character_profile",
			properties.get("spatial_profile", {})
		)
		if typeof(nested) == TYPE_DICTIONARY:
			_deep_merge(result, nested)
	return result


static func _read_transition_profile(source: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	var direct: Variant = source.get("spatial_character_profile", {})
	if typeof(direct) == TYPE_DICTIONARY:
		_deep_merge(result, direct)
	var nested: Variant = source.get("spatial_profile", {})
	if typeof(nested) == TYPE_DICTIONARY:
		_deep_merge(result, nested)
	return result


static func _default_space_profile(role: String) -> Dictionary:
	var normalized := role.to_lower()
	var family := "polygonal"
	var irregularity := 0.22
	var boundary_mode := "architectural"
	var ceiling_mode := "enclosed"
	var compactness := 0.72
	var feature_spacing := 3.0

	if normalized.contains("cave") or normalized.contains("cavern") or normalized.contains("organic") or normalized.contains("tunnel"):
		family = "organic"
		irregularity = 0.55
		boundary_mode = "natural"
		ceiling_mode = "enclosed"
		compactness = 0.58
		feature_spacing = 2.2
	elif normalized.contains("forest") or normalized.contains("outdoor") or normalized.contains("open"):
		family = "organic"
		irregularity = 0.48
		boundary_mode = "vegetation"
		ceiling_mode = "open"
		compactness = 0.55
		feature_spacing = 2.6
	elif normalized.contains("corridor") or normalized.contains("passage"):
		family = "angular"
		irregularity = 0.12
		compactness = 0.42
		feature_spacing = 4.0
	elif normalized.contains("square") or normalized.contains("rect"):
		family = "rectangle"
		irregularity = 0.0
		compactness = 0.78
	elif normalized.contains("round") or normalized.contains("circular"):
		family = "elliptic"
		irregularity = 0.12
		compactness = 0.90
	elif normalized.contains("triangle"):
		family = "triangular"
		irregularity = 0.18
		compactness = 0.58
	elif normalized.contains("hall") or normalized.contains("atrium") or normalized.contains("arena"):
		family = "angular"
		irregularity = 0.30
		compactness = 0.76

	return {
		"shape": {
			"family": family,
			"irregularity": irregularity,
			"feature_spacing_m": feature_spacing,
			"corner_style": "rounded" if family == "elliptic" else ("mixed" if irregularity > 0.3 else "sharp"),
			"rounding_m": 0.85 if family == "elliptic" else (0.25 if family == "organic" else 0.0)
		},
		"environment": {
			"boundary_mode": boundary_mode,
			"ceiling_mode": ceiling_mode
		},
		"target_compactness": compactness,
		"compactness_weight": 0.35
	}


static func _default_transition_profile(kind: String) -> Dictionary:
	var normalized := kind.to_lower()
	var result := {
		"path_family": "straight",
		"curvature_m": 0.0,
		"width_variation": 0.0,
		"corner_style": "sharp",
		"boundary_mode": "architectural",
		"ceiling_mode": "enclosed",
		"metrics": {}
	}
	if normalized.contains("cave") or normalized.contains("organic") or normalized.contains("tunnel") or normalized.contains("winding"):
		result["path_family"] = "bent"
		result["curvature_m"] = 0.35
		result["boundary_mode"] = "natural"
		result["width_variation"] = 0.12
	elif normalized.contains("forest") or normalized.contains("outdoor") or normalized.contains("open"):
		result["path_family"] = "bent"
		result["curvature_m"] = 0.45
		result["boundary_mode"] = "vegetation"
		result["ceiling_mode"] = "open"
		result["width_variation"] = 0.08
	return result


static func _metric(
	minimum: float,
	target: float,
	maximum: float,
	mode: String,
	weight: float,
	unit: String
) -> Dictionary:
	return {
		"min": minimum,
		"target": target,
		"max": maximum,
		"mode": mode,
		"weight": weight,
		"unit": unit
	}


static func _normalize_metric(value: Dictionary, fallback: Dictionary) -> Dictionary:
	var result: Dictionary = fallback.duplicate(true)
	_deep_merge(result, value)
	result["mode"] = str(result.get("mode", "preference"))
	result["weight"] = maxf(0.0, float(result.get("weight", 0.5)))
	return result


static func _add_issue(
	result: Dictionary,
	severity: String,
	code: String,
	message: String
) -> void:
	if not result.has("source_issues") or typeof(result.get("source_issues")) != TYPE_ARRAY:
		result["source_issues"] = []
	result["source_issues"].append({
		"severity": severity,
		"code": code,
		"message": message,
		"entity_ids": []
	})


static func _deep_merge(target: Dictionary, source: Dictionary) -> void:
	for raw_key: Variant in source:
		var key := str(raw_key)
		var value: Variant = source[raw_key]
		if typeof(value) == TYPE_DICTIONARY and typeof(target.get(key, null)) == TYPE_DICTIONARY:
			var nested: Dictionary = target[key].duplicate(true)
			_deep_merge(nested, value)
			target[key] = nested
		else:
			target[key] = value.duplicate(true) if typeof(value) == TYPE_ARRAY or typeof(value) == TYPE_DICTIONARY else value
