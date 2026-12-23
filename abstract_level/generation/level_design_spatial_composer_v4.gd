extends RefCounted
class_name LevelDesignSpatialComposerV4

## Polygon-aware geometric refinement for the existing LevelDesign graph.
## V3 performs continuous macro-space embedding with collision and corridor constraints.
## V4 adds metric polygon boundaries and can route connector centerlines around
## unrelated spaces without creating or removing graph edges.

const BaseComposer = preload(
	"res://abstract_level/generation/level_design_spatial_composer_v3.gd"
)
const ConnectorRouter = preload(
	"res://abstract_level/generation/spatial_composition/spatial_connector_router.gd"
)
const ConnectorGeometry = preload(
	"res://abstract_level/generation/spatial_composition/connector_geometry_validator.gd"
)
const GEOMETRY_SCHEMA_VERSION := 2
const EPSILON := 0.001
const POLYGON_INTERSECTION_EPSILON := 0.0001
const MAX_MACRO_LAYOUT_RETRIES := 3

static func compose_candidates(
	design: LevelDesignModel,
	demand: Dictionary,
	options: Dictionary = {}
) -> Dictionary:
	var requested := clampi(
		int(options.get("candidate_count", 8)),
		1,
		16
	)
	var base_seed := int(options.get("seed", 0))

	var all_summaries: Array[Dictionary] = []
	var attempt_failures: Array[Dictionary] = []
	var last_failure: Dictionary = {}

	# Каждый seed теперь проходит полный V4 refinement.
	# Набор seed совпадает с прежней схемой:
	# seed + macro_attempt * 104729 + candidate_index * 7919.
	for macro_attempt in range(MAX_MACRO_LAYOUT_RETRIES + 1):
		var batch_best_result: Dictionary = {}
		var batch_best_score := INF
		var batch_best_index := -1
		var batch_success_count := 0

		for candidate_index in range(requested):
			var candidate_seed := (
				base_seed
				+ macro_attempt * 104729
				+ candidate_index * 7919
			)

			var candidate_options := options.duplicate(true)
			candidate_options["candidate_count"] = 1
			candidate_options["seed"] = candidate_seed
			candidate_options["_v4_macro_retry_index"] = macro_attempt
			candidate_options["_v4_disable_retry"] = true
			candidate_options["_v4_allow_legacy_fallback"] = false
			candidate_options["_v4_candidate_pool_index"] = candidate_index

			var candidate_result := _compose_single_candidate(
				design,
				demand,
				candidate_options
			)

			var candidate_diagnostics: Dictionary = (
				candidate_result.get("diagnostics", {})
			)
			var candidate_success := bool(
				candidate_result.get("success", false)
			)
			var candidate_score := float(
				candidate_diagnostics.get("selected_score", INF)
			)

			all_summaries.append({
				"macro_attempt": macro_attempt,
				"candidate_index": candidate_index,
				"seed": candidate_seed,
				"success": candidate_success,
				"score": candidate_score,
				"issues": candidate_result.get(
					"issues",
					[]
				).duplicate(true)
			})

			if not candidate_success:
				last_failure = candidate_result
				continue

			batch_success_count += 1

			if (
				batch_best_result.is_empty()
				or candidate_score < batch_best_score
			):
				batch_best_result = candidate_result
				batch_best_score = candidate_score
				batch_best_index = candidate_index

		if not batch_best_result.is_empty():
			var selected_diagnostics: Dictionary = (
				batch_best_result.get("diagnostics", {}).duplicate(true)
			)

			selected_diagnostics["v4_candidate_pool"] = {
				"candidates_per_attempt": requested,
				"macro_attempts_tested": macro_attempt + 1,
				"candidates_tested": all_summaries.size(),
				"successful_candidates": (
					all_summaries.filter(
						func(entry: Dictionary) -> bool:
							return bool(entry.get("success", false))).size()
				),
				"selected_macro_attempt": macro_attempt,
				"selected_candidate_index": batch_best_index,
				"selected_score": batch_best_score,
				"summaries": all_summaries.duplicate(true)
			}

			selected_diagnostics["macro_layout_retry_count"] = macro_attempt
			selected_diagnostics["macro_layout_retry_failures"] = (
				attempt_failures.duplicate(true)
			)

			batch_best_result["diagnostics"] = selected_diagnostics

			print(
				"[SPATIAL COMPOSITION] V4 candidate pool: "
				+ "attempt=%d/%d tested=%d valid=%d selected=%d score=%.3f"
				% [
					macro_attempt + 1,
					MAX_MACRO_LAYOUT_RETRIES + 1,
					requested,
					batch_success_count,
					batch_best_index,
					batch_best_score
				]
			)

			return batch_best_result

		attempt_failures.append({
			"attempt": macro_attempt + 1,
			"seed": base_seed + macro_attempt * 104729,
			"candidate_count": requested,
			"success_count": 0
		})

	# Непрерывная композиция не прошла ни на одном seed.
	# Только теперь разрешаем прежний legacy fallback.
	var fallback_options := options.duplicate(true)
	fallback_options["candidate_count"] = 1
	fallback_options["seed"] = base_seed
	fallback_options["_v4_macro_retry_index"] = MAX_MACRO_LAYOUT_RETRIES
	fallback_options["_v4_disable_retry"] = true
	fallback_options["_v4_allow_legacy_fallback"] = true

	var fallback_result := _compose_single_candidate(
		design,
		demand,
		fallback_options
	)

	var fallback_diagnostics: Dictionary = (
		fallback_result.get("diagnostics", {}).duplicate(true)
	)

	fallback_diagnostics["v4_candidate_pool"] = {
		"candidates_per_attempt": requested,
		"macro_attempts_tested": MAX_MACRO_LAYOUT_RETRIES + 1,
		"candidates_tested": all_summaries.size(),
		"successful_candidates": 0,
		"selected_candidate_index": -1,
		"summaries": all_summaries.duplicate(true),
		"fallback_attempted": true,
		"fallback_succeeded": bool(fallback_result.get("success", false))
	}
	fallback_diagnostics["macro_layout_retry_count"] = (
		MAX_MACRO_LAYOUT_RETRIES
	)
	fallback_diagnostics["macro_layout_retry_failures"] = (
		attempt_failures.duplicate(true)
	)

	fallback_result["diagnostics"] = fallback_diagnostics

	if not bool(fallback_result.get("success", false)) and not last_failure.is_empty():
		# Сохраняем наиболее подробную ошибку непрерывной композиции,
		# если fallback не смог дать пригодный результат.
		var failure_diagnostics: Dictionary = (
			last_failure.get("diagnostics", {}).duplicate(true)
		)
		failure_diagnostics["v4_candidate_pool"] = (
			fallback_diagnostics["v4_candidate_pool"]
		)
		failure_diagnostics["macro_layout_retry_count"] = (
			MAX_MACRO_LAYOUT_RETRIES
		)
		failure_diagnostics["macro_layout_retry_failures"] = (
			attempt_failures.duplicate(true)
		)
		last_failure["diagnostics"] = failure_diagnostics
		return last_failure

	return fallback_result


static func _compose_single_candidate(
	design: LevelDesignModel,
	demand: Dictionary,
	options: Dictionary = {}
) -> Dictionary:
	# V3 solves continuous axis-aligned room envelopes. Convert aspect targets
	# into temporary dimension hints so its room sizing respects the profile.
	# If those hints make the graph impossible to embed, retry with untouched
	# dimensions because a preference must never become a hard topology lock.
	var hinted_demand_result := _apply_aspect_sizing_hints(demand)
	var compose_demand: Dictionary = hinted_demand_result.demand
	var base_options := options.duplicate(true)
	base_options["allow_legacy_fallback"] = bool(options.get("_v4_allow_legacy_fallback", false))
	var result: Dictionary = BaseComposer.compose_candidates(
		design,
		compose_demand,
		base_options
	)
	var aspect_hint_fallback := false
	if not bool(result.get("success", false)) and bool(hinted_demand_result.changed):
		result = BaseComposer.compose_candidates(
			design,
			demand,
			base_options
		)
		aspect_hint_fallback = bool(result.get("success", false))
	if not bool(result.get("success", false)):
		return _retry_macro_layout_after_refinement_failure(
			result, design, demand, options, "macro_embedding"
		)

	var layout: Dictionary = result.layout.duplicate(true)
	print(
		"[SPATIAL COMPOSITION] embedding=%s legacy_fallback=%s macro_attempt=%d/%d candidates=%d distinct=%d seed=%d" % [
			str(layout.get("embedding_method", "unknown")),
			str(result.get("diagnostics", {}).get("legacy_fallback", false)),
			int(options.get("_v4_macro_retry_index", 0)) + 1,
			MAX_MACRO_LAYOUT_RETRIES + 1,
			int(result.get("diagnostics", {}).get("candidate_count_tested", 0)),
			int(result.get("diagnostics", {}).get("distinct_layouts", 0)),
			int(options.get("seed", 0))
		]
	)
	var space_demands: Dictionary = demand.get("spaces", {})
	var transition_demands: Dictionary = demand.get("transitions", {})
	var seed := int(options.get("seed", 0))
	var ports_by_space := _build_port_map(design, layout, transition_demands)
	var shape_diagnostics: Array[Dictionary] = []
	var fallback_count := 0

	for index in range(layout.get("spaces", []).size()):
		var entry: Dictionary = layout.spaces[index].duplicate(true)
		var space_id := str(entry.get("space_id", ""))
		if not space_demands.has(space_id):
			result.success = false
			result.issues.append("Spatial Demand не содержит профиль пространства %s." % space_id)
			return result

		var profile: Dictionary = space_demands[space_id].get("metric_profile", {})
		var shape: Dictionary = profile.get("shape", {})
		var actor_profile: Dictionary = profile.get("actor_profile", {})
		var boundary_result := _compose_boundary(
			entry,
			shape,
			profile.get("metrics", {}),
			actor_profile,
			ports_by_space.get(space_id, []),
			seed + int(space_id.hash())
		)

		if not bool(boundary_result.get("valid", false)):
			result.success = false
			result.issues.append(
				"Не удалось построить корректный контур пространства %s: %s." % [
					space_id,
					str(boundary_result.get("reason", "unknown"))
				]
			)
			return _retry_macro_layout_after_refinement_failure(
				result, design, demand, options, "boundary:%s" % space_id
			)

		entry["boundary"] = boundary_result.boundary
		entry["boundary_mode"] = str(
			profile.get("environment", {}).get("boundary_mode", "architectural")
		)
		entry["ceiling_mode"] = str(
			profile.get("environment", {}).get("ceiling_mode", "enclosed")
		)
		entry["shape_family"] = str(boundary_result.get("family", "polygonal"))
		entry["geometry_metrics"] = boundary_result.metrics
		layout.spaces[index] = entry

		if bool(boundary_result.get("fallback", false)):
			fallback_count += 1
		shape_diagnostics.append({
			"space_id": space_id,
			"family": str(boundary_result.get("family", "polygonal")),
			"vertex_count": int(boundary_result.metrics.get("vertex_count", 0)),
			"area_m2": float(boundary_result.metrics.get("area_m2", 0.0)),
			"compactness": float(boundary_result.metrics.get("compactness", 0.0)),
			"fallback": bool(boundary_result.get("fallback", false))
		})

	var transition_index: Dictionary = {}
	for raw_entry: Variant in layout.get("transitions", []):
		if typeof(raw_entry) == TYPE_DICTIONARY:
			transition_index[str(raw_entry.get("transition_id", ""))] = raw_entry

	var connector_diagnostics: Array[Dictionary] = []
	var curved_connector_count := 0
	for connector_index in range(layout.get("connectors", []).size()):
		var connector: Dictionary = layout.connectors[connector_index].duplicate(true)
		var transition_id := str(connector.get("transition_id", ""))
		var transition_demand: Dictionary = transition_demands.get(transition_id, {})
		var metric_profile: Dictionary = transition_demand.get("metric_profile", {})
		var curvature := float(metric_profile.get("curvature_m", 0.0))
		var width_variation := float(metric_profile.get("width_variation", 0.0))
		var connector_actor_profile: Dictionary = metric_profile.get("actor_profile", {})
		var transition_layout: Dictionary = transition_index.get(transition_id, {}).duplicate(true)
		transition_layout["path_family"] = str(metric_profile.get("path_family", "bent"))

		var transition_metrics: Dictionary = metric_profile.get("metrics", {})
		var path_metric: Dictionary = transition_metrics.get("path_length_m", {})
		var width_metric: Dictionary = transition_metrics.get("clear_width_m", {})
		var height_metric: Dictionary = transition_metrics.get("clear_height_m", {})
		var actual_width := float(connector.get("width", 0.0))
		var actual_height := float(connector.get("wall_height", 0.0))
		if str(width_metric.get("mode", "hard")) == "hard":
			if actual_width < float(width_metric.get("min", 0.0)) - 0.01 or actual_width > float(width_metric.get("max", INF)) + 0.01:
				result.success = false
				result.issues.append("Ширина Transition %s выходит за жёсткий метрический диапазон." % transition_id)
				return result
		if str(height_metric.get("mode", "hard")) == "hard":
			if actual_height < float(height_metric.get("min", 0.0)) - 0.01 or actual_height > float(height_metric.get("max", INF)) + 0.01:
				result.success = false
				result.issues.append("Высота Transition %s выходит за жёсткий метрический диапазон." % transition_id)
				return result

		var best_path := PackedVector3Array()
		var best_outline: Dictionary = {}
		var best_path_length := 0.0
		var best_path_score := INF
		var candidate_paths: Array[PackedVector3Array] = []

		# Сначала пробуем obstacle-aware маршрутизацию.
		var routed_paths := ConnectorRouter.build_candidates(
			design,
			layout,
			transition_id,
			connector,
			transition_layout,
			connector_actor_profile
			)

		for routed_path: PackedVector3Array in routed_paths:
			candidate_paths.append(routed_path)

		# Старый генератор остаётся резервным источником вариантов.
		# Он по-прежнему проходит через все прежние проверки V4.
		var legacy_paths := _connector_path_candidates(
			connector,
			transition_layout,
			curvature,
			seed + int(transition_id.hash())
		)

		for legacy_path: PackedVector3Array in legacy_paths:
			candidate_paths.append(legacy_path)
		for candidate_path: PackedVector3Array in candidate_paths:
			if candidate_path.size() < 2:
				if not _connector_path_respects_portal_normals(
					candidate_path,
					transition_layout):
					continue
			var candidate_length := _polyline_length(candidate_path)
			var candidate_turn_radius := _minimum_polyline_turn_radius(candidate_path)
			var required_turn_radius := maxf(
				maxf(
					float(connector_actor_profile.get("turning_radius_m", 0.0)),
					float(connector_actor_profile.get("capsule_radius_m", 0.0))
				),
				actual_width * 0.5 + 0.15
			)
			if required_turn_radius > 0.01 and candidate_turn_radius + 0.01 < required_turn_radius:
				continue
			if str(path_metric.get("mode", "target")) == "hard":
				if candidate_length < float(path_metric.get("min", 0.0)) - 0.05 or candidate_length > float(path_metric.get("max", INF)) + 0.05:
					continue
			var candidate_outline := _polyline_outline(
				candidate_path,
				actual_width,
				width_variation
			)
			if not bool(candidate_outline.get("valid", false)):
				continue
			if not _connector_candidate_clear(
				design,
				layout,
				transition_id,
				candidate_outline.footprint,
				candidate_path[0].y
			):
				continue
			var candidate_score := _metric_profile_score(
				{"path_length_m": candidate_length},
				{"path_length_m": path_metric}
			)
			if candidate_score < best_path_score:
				best_path_score = candidate_score
				best_path = candidate_path
				best_outline = candidate_outline
				best_path_length = candidate_length

		if best_path.is_empty():
			result.success = false
			result.issues.append("Не удалось построить проходимую геометрию Transition %s, удовлетворяющую метрическим требованиям и не пересекающую соседние области." % transition_id)
			return _retry_macro_layout_after_refinement_failure(
				result, design, demand, options, "connector:%s" % transition_id
			)
		var path := best_path
		var outline := best_outline
		var path_length := best_path_length

		connector["centerline"] = _vectors_to_arrays_3d(path)
		connector["boundary_mode"] = str(metric_profile.get("boundary_mode", "architectural"))
		connector["ceiling_mode"] = str(metric_profile.get("ceiling_mode", "enclosed"))
		connector["left_boundary"] = _vectors_to_arrays(outline.left)
		connector["right_boundary"] = _vectors_to_arrays(outline.right)
		connector["footprint"] = _vectors_to_arrays(outline.footprint)
		connector["path_length_m"] = path_length
		layout.connectors[connector_index] = connector
		var is_curved := path.size() > 2
		if is_curved:
			curved_connector_count += 1
		connector_diagnostics.append({
			"transition_id": transition_id,
			"path_length_m": float(connector.path_length_m),
			"curvature_m": curvature,
			"curved": is_curved,
			"width_variation": width_variation
		})

	layout["geometry_mode"] = "polygonal"
	layout["geometry_schema_version"] = GEOMETRY_SCHEMA_VERSION
	layout["polygonal_geometry"] = true
	layout["composition_contract"] = "level_design_metric_polygon_v2"

	result.layout = layout
	result.diagnostics["geometry_schema_version"] = GEOMETRY_SCHEMA_VERSION
	result.diagnostics["aspect_sizing_hints_applied"] = bool(hinted_demand_result.changed) and not aspect_hint_fallback
	result.diagnostics["aspect_sizing_hint_fallback"] = aspect_hint_fallback
	result.diagnostics["polygonal_space_count"] = shape_diagnostics.size()
	result.diagnostics["polygon_fallback_count"] = fallback_count
	result.diagnostics["polygon_metrics"] = shape_diagnostics
	result.diagnostics["curved_connector_count"] = curved_connector_count
	result.diagnostics["connector_metrics"] = connector_diagnostics
	return result


static func _connector_path_respects_portal_normals(
	path: PackedVector3Array,
	transition_layout: Dictionary
) -> bool:
	if path.size() < 2:
		return false

	var from_normal := _portal_outward_normal(
		str(transition_layout.get("from_side", ""))
	)

	var to_normal := _portal_outward_normal(
		str(transition_layout.get("to_side", ""))
	)

	if from_normal == Vector2.ZERO or to_normal == Vector2.ZERO:
		return false

	var first_segment := Vector2(
		path[1].x - path[0].x,
		path[1].z - path[0].z
	)

	var last_segment := Vector2(
		path[-1].x - path[-2].x,
		path[-1].z - path[-2].z
	)

	if (
		first_segment.length_squared() <= EPSILON * EPSILON
		or last_segment.length_squared() <= EPSILON * EPSILON
	):
		return false

	var first_direction := first_segment.normalized()
	var last_direction := last_segment.normalized()

	return (
		first_direction.dot(from_normal) >= 0.995
		and last_direction.dot(-to_normal) >= 0.995
	)


static func _portal_outward_normal(side: String) -> Vector2:
	match side:
		"north":
			return Vector2(0.0, -1.0)
		"south":
			return Vector2(0.0, 1.0)
		"east":
			return Vector2(1.0, 0.0)
		"west":
			return Vector2(-1.0, 0.0)

	return Vector2.ZERO


static func _retry_macro_layout_after_refinement_failure(
	failed_result: Dictionary,
	design: LevelDesignModel,
	demand: Dictionary,
	options: Dictionary,
	failure_context: String
) -> Dictionary:
	if bool(options.get("_v4_disable_retry", false)):
		return failed_result
	var failed_diagnostics: Dictionary = failed_result.get("diagnostics", {})
	# A legacy layout is a terminal compatibility result. Never retry it as if
	# it were a continuous embedding failure.
	if bool(failed_diagnostics.get("legacy_fallback", false)):
		return failed_result

	var retry_index := int(options.get("_v4_macro_retry_index", 0))
	var retry_history: Array = options.get("_v4_macro_retry_history", []).duplicate(true)
	retry_history.append({
		"attempt": retry_index + 1,
		"seed": int(options.get("seed", 0)),
		"context": failure_context,
		"issues": failed_result.get("issues", []).duplicate(true),
		"candidate_count_tested": int(failed_diagnostics.get("candidate_count_tested", 0)),
		"distinct_layouts": int(failed_diagnostics.get("distinct_layouts", 0)),
		"continuous_failure_details": failed_diagnostics.get("continuous_failure_details", []).duplicate(true)
	})
	if retry_index >= MAX_MACRO_LAYOUT_RETRIES:
		failed_result.diagnostics["macro_layout_retry_count"] = retry_history.size() - 1
		failed_result.diagnostics["macro_layout_retry_failures"] = retry_history
		# Keep existing playable compatibility, but only after all continuous
		# attempts have failed. The result remains explicitly marked as legacy.
		if not bool(options.get("_v4_allow_legacy_fallback", false)):
			var fallback_options := options.duplicate(true)
			fallback_options["_v4_allow_legacy_fallback"] = true
			fallback_options["_v4_macro_retry_history"] = retry_history
			var fallback_result: Dictionary = compose_candidates(
				design, demand, fallback_options
			)
			if bool(fallback_result.get("success", false)):
				fallback_result.diagnostics["macro_layout_retry_count"] = retry_history.size() - 1
				fallback_result.diagnostics["macro_layout_retry_failures"] = retry_history
				fallback_result.diagnostics["legacy_fallback_after_retries"] = true
				return fallback_result
		return failed_result

	var retry_options := options.duplicate(true)
	retry_options["_v4_macro_retry_index"] = retry_index + 1
	retry_options["_v4_macro_retry_history"] = retry_history
	retry_options["seed"] = int(options.get("seed", 0)) + (retry_index + 1) * 104729
	var retry_result: Dictionary = compose_candidates(
		design, demand, retry_options
	)
	if bool(retry_result.get("success", false)):
		retry_result.diagnostics["macro_layout_retry_count"] = retry_history.size()
		retry_result.diagnostics["macro_layout_retry_failures"] = retry_history
		return retry_result
	if not retry_result.diagnostics.has("macro_layout_retry_failures"):
		retry_result.diagnostics["macro_layout_retry_count"] = retry_history.size()
		retry_result.diagnostics["macro_layout_retry_failures"] = retry_history
	return retry_result


static func _apply_aspect_sizing_hints(demand: Dictionary) -> Dictionary:
	var result := demand.duplicate(true)
	var spaces: Dictionary = result.get("spaces", {})
	var changed := false
	for space_id: String in spaces:
		var space: Dictionary = spaces[space_id].duplicate(true)
		var profile: Dictionary = space.get("metric_profile", {})
		var metrics: Dictionary = profile.get("metrics", {})
		var aspect_metric: Dictionary = metrics.get("aspect_ratio", {})
		if not aspect_metric.has("target"):
			continue
		if float(aspect_metric.get("weight", 0.0)) <= 0.0:
			continue
		var target_area := float(space.get("target_area_m2", 0.0))
		if target_area <= 0.0 or not is_finite(target_area):
			continue
		var target_ratio := maxf(1.0, float(aspect_metric.get("target", 1.0)))
		var minimum_width := maxf(3.0, float(space.get("min_width_m", 3.0)))
		var minimum_depth := maxf(3.0, float(space.get("min_depth_m", 3.0)))
		var hinted_width := maxf(minimum_width, sqrt(target_area * target_ratio))
		var hinted_depth := maxf(minimum_depth, sqrt(target_area / target_ratio))
		var hinted_area := hinted_width * hinted_depth
		var maximum_area := float(space.get("max_area_m2", INF))
		if hinted_area > maximum_area + 0.01:
			continue
		# min_width/min_depth in V2 are sizing constraints. Raising them to the
		# preferred dimensions biases its rectangle towards the desired ratio.
		# It is safe only while their combined area remains within the authored cap.
		space["min_width_m"] = hinted_width
		space["min_depth_m"] = hinted_depth
		spaces[space_id] = space
		changed = true
	result["spaces"] = spaces
	return {"demand": result, "changed": changed}


static func _build_port_map(
	design: LevelDesignModel,
	layout: Dictionary,
	transition_demands: Dictionary
) -> Dictionary:
	var result: Dictionary = {}
	for space_id: String in design.spaces:
		result[space_id] = []

	for raw_layout: Variant in layout.get("transitions", []):
		if typeof(raw_layout) != TYPE_DICTIONARY:
			continue
		var entry: Dictionary = raw_layout
		var transition_id := str(entry.get("transition_id", ""))
		if not design.transitions.has(transition_id):
			continue
		var transition: Dictionary = design.transitions[transition_id]
		var transition_demand: Dictionary = transition_demands.get(transition_id, {})
		var from_id := str(transition.get("from_space_id", ""))
		var to_id := str(transition.get("to_space_id", ""))
		var geometry_mode := str(transition_demand.get("geometry_mode", "connector"))
		if result.has(from_id):
			result[from_id].append({
				"side": str(entry.get("from_side", "")),
				"offset": float(entry.get("from_offset", 0.0)),
				"width": float(entry.get("width", 1.8)),
				"geometry_mode": geometry_mode
			})
		if result.has(to_id):
			result[to_id].append({
				"side": str(entry.get("to_side", "")),
				"offset": float(entry.get("to_offset", 0.0)),
				"width": float(entry.get("width", 1.8)),
				"geometry_mode": geometry_mode
			})
	return result


static func _compose_boundary(
	space: Dictionary,
	shape: Dictionary,
	metrics: Dictionary,
	actor_profile: Dictionary,
	ports: Array,
	seed: int
) -> Dictionary:
	var center_data: Array = space.get("center", [])
	var size_data: Array = space.get("size", [])
	if center_data.size() != 3 or size_data.size() != 2:
		return {"valid": false, "reason": "center/size отсутствуют"}

	var center := Vector2(float(center_data[0]), float(center_data[2]))
	var size := Vector2(float(size_data[0]), float(size_data[1]))
	if size.x <= 0.0 or size.y <= 0.0:
		return {"valid": false, "reason": "неположительный размер"}

	var family := str(shape.get("family", "polygonal")).to_lower()
	var irregularity := clampf(float(shape.get("irregularity", 0.25)), 0.0, 1.0)
	var feature_spacing := maxf(1.2, float(shape.get("feature_spacing_m", 3.0)))
	var minimum_clear_width := maxf(
		0.0,
		float(shape.get("minimum_clear_width_m", space.get("min_width_m", 0.0)))
	)
	var available_inset := maxf(0.0, (minf(size.x, size.y) - minimum_clear_width) * 0.5)
	var amplitude := minf(
		minf(0.72, minf(size.x, size.y) * 0.12),
		available_inset
	) * irregularity
	if family in ["rectangle", "rectangular", "box"]:
		amplitude = 0.0
	elif family == "angular":
		feature_spacing = maxf(feature_spacing, 3.5)
	elif family in ["organic", "elliptic", "triangular"]:
		feature_spacing = minf(feature_spacing, 2.5)

	var best_polygon := PackedVector2Array()
	var best_metrics: Dictionary = {}
	var best_score := INF
	var last_reason := "ограничения метрик"

	for attempt in range(10):
		var rng := RandomNumberGenerator.new()
		rng.seed = absi(seed + attempt * 104729)
		var amplitude_factor := 1.0
		if attempt >= 5:
			amplitude_factor = pow(0.72, float(attempt - 4))
		var polygon := _make_boundary_points(
			center,
			size,
			family,
			amplitude * amplitude_factor,
			feature_spacing,
			shape,
			ports,
			rng
		)
		var corner_style := str(shape.get("corner_style", "sharp"))
		var rounding := minf(
			available_inset,
			maxf(
				float(shape.get("rounding_m", 0.0)),
				float(shape.get("rounding_ratio", 0.0)) * minf(size.x, size.y)
			)
		)
		if rounding > 0.01 and corner_style in ["rounded", "smooth", "mixed"]:
			polygon = _round_outer_corners(
				polygon, center, size, rounding, ports
			)
		if polygon.size() < 4:
			last_reason = "недостаточно вершин"
			continue
		if _has_self_intersections(polygon):
			last_reason = "самопересечение контура"
			continue

		var measured_metrics := _measure_polygon(polygon)
		if Geometry2D.triangulate_polygon(polygon).is_empty():
			last_reason = "контур не триангулируется"
			continue
		var actor_clearance := maxf(
			float(actor_profile.get("turning_radius_m", 0.0)),
			float(actor_profile.get("capsule_radius_m", 0.0))
		) + float(actor_profile.get("side_clearance_m", 0.0))
		var standing_region := _actor_standing_region(polygon, actor_clearance)
		if not bool(standing_region.get("valid", false)):
			last_reason = "в контуре нет области, в которой помещается персонаж с радиусом разворота"
			continue
		measured_metrics["actor_standing_region_area_m2"] = float(standing_region.get("area_m2", 0.0))
		if not _hard_metrics_satisfied(measured_metrics, metrics):
			last_reason = "нарушен жёсткий метрический диапазон"
			continue

		var score := _metric_profile_score(measured_metrics, metrics)
		if score < best_score:
			best_score = score
			best_polygon = polygon
			best_metrics = measured_metrics

	if not best_polygon.is_empty():
		return {
			"valid": true,
			"boundary": _vectors_to_arrays(best_polygon),
			"metrics": best_metrics,
			"family": family,
			"fallback": false,
			"score": best_score
		}

	# The unmodified rectangle is only a fallback when it still satisfies every
	# hard metric. We must not silently violate a character clearance or authored
	# geometry constraint merely to produce some layout.
	var rectangle := PackedVector2Array([
		center + Vector2(-size.x * 0.5, -size.y * 0.5),
		center + Vector2(size.x * 0.5, -size.y * 0.5),
		center + Vector2(size.x * 0.5, size.y * 0.5),
		center + Vector2(-size.x * 0.5, size.y * 0.5)
	])
	var rectangle_metrics := _measure_polygon(rectangle)
	var fallback_clearance := maxf(
		float(actor_profile.get("turning_radius_m", 0.0)),
		float(actor_profile.get("capsule_radius_m", 0.0))
	) + float(actor_profile.get("side_clearance_m", 0.0))
	var fallback_standing_region := _actor_standing_region(rectangle, fallback_clearance)
	if not bool(fallback_standing_region.get("valid", false)):
		return {"valid": false, "reason": "прямоугольный fallback не обеспечивает место для персонажа"}
	rectangle_metrics["actor_standing_region_area_m2"] = float(fallback_standing_region.get("area_m2", 0.0))
	if not _hard_metrics_satisfied(rectangle_metrics, metrics):
		return {"valid": false, "reason": "прямоугольный fallback нарушает жёсткие метрики: %s" % last_reason}
	return {
		"valid": true,
		"boundary": _vectors_to_arrays(rectangle),
		"metrics": rectangle_metrics,
		"family": "rectangular_fallback",
		"fallback": true,
		"reason": last_reason
	}


static func _make_boundary_points(
	center: Vector2,
	size: Vector2,
	family: String,
	amplitude: float,
	feature_spacing: float,
	shape: Dictionary,
	ports: Array,
	rng: RandomNumberGenerator
) -> PackedVector2Array:
	var half := size * 0.5
	var side_data: Array[Dictionary] = [
		{"name": "north", "start": Vector2(-half.x, -half.y), "end": Vector2(half.x, -half.y), "inward": Vector2(0.0, 1.0), "length": size.x},
		{"name": "east", "start": Vector2(half.x, -half.y), "end": Vector2(half.x, half.y), "inward": Vector2(-1.0, 0.0), "length": size.y},
		{"name": "south", "start": Vector2(half.x, half.y), "end": Vector2(-half.x, half.y), "inward": Vector2(0.0, -1.0), "length": size.x},
		{"name": "west", "start": Vector2(-half.x, half.y), "end": Vector2(-half.x, -half.y), "inward": Vector2(1.0, 0.0), "length": size.y}
	]

	var polygon := PackedVector2Array()
	var phase := rng.randf_range(-PI, PI)
	for side_index in range(side_data.size()):
		var side: Dictionary = side_data[side_index]
		var name := str(side.name)
		var length := float(side.length)
		var steps := clampi(ceili(length / feature_spacing), 2, 8)
		if family == "angular":
			steps = clampi(steps, 2, 4)
		elif family == "elliptic":
			steps = maxi(steps, 5)
		elif family == "triangular":
			steps = maxi(steps, 3)

		var samples: Array[float] = []
		for sample_index in range(steps + 1):
			samples.append(float(sample_index) / float(steps))
		for raw_port: Variant in ports:
			if typeof(raw_port) != TYPE_DICTIONARY:
				continue
			var port: Dictionary = raw_port
			if str(port.get("side", "")) != name:
				continue
			var interval := _port_interval(name, float(port.get("offset", 0.0)), float(port.get("width", 1.8)), size)
			_add_sample(samples, interval.x)
			_add_sample(samples, interval.y)
		samples.sort()

		for sample_index in range(samples.size()):
			var t := samples[sample_index]
			# The final point of each side is the first point of the next side.
			if sample_index == samples.size() - 1:
				continue
			var protected := _point_is_protected(name, t, size, ports)
			var displacement := 0.0
			if not protected and t > 0.04 and t < 0.96 and amplitude > 0.001:
				var wave := 0.5 + 0.26 * sin(t * TAU * 1.7 + phase + float(side_index))
				wave += 0.24 * sin(t * TAU * 3.1 - phase * 0.65)
				wave = clampf(wave, 0.0, 1.0)
				if family == "angular":
					wave = 1.0 if (sample_index % 2 == 0) else 0.15
				elif family == "elliptic":
					wave = pow(absf(t - 0.5) * 2.0, 1.65)
				elif family == "triangular":
					wave = 0.15 + 0.85 * absf(sin(t * PI * 1.5 + phase))
				elif family == "organic":
					wave = clampf(wave + rng.randf_range(-0.12, 0.12), 0.0, 1.0)
				displacement = amplitude * wave
			var local_point: Vector2 = side.start.lerp(side.end, t)
			polygon.append(center + local_point + side.inward * displacement)

	return polygon


static func _round_outer_corners(
	polygon: PackedVector2Array,
	center: Vector2,
	size: Vector2,
	radius: float,
	ports: Array
) -> PackedVector2Array:
	if polygon.size() < 4 or radius <= 0.01:
		return polygon

	var half := size * 0.5
	var corners := [
		center + Vector2(-half.x, -half.y),
		center + Vector2(half.x, -half.y),
		center + Vector2(half.x, half.y),
		center + Vector2(-half.x, half.y)
	]
	var output := PackedVector2Array()

	for i in range(polygon.size()):
		var previous := polygon[(i - 1 + polygon.size()) % polygon.size()]
		var current := polygon[i]
		var next := polygon[(i + 1) % polygon.size()]
		var is_outer_corner := false
		for corner: Vector2 in corners:
			if current.distance_to(corner) <= 0.02:
				is_outer_corner = true
				break
		if not is_outer_corner or _corner_has_nearby_port(current, center, size, radius, ports):
			output.append(current)
			continue

		var incoming := previous - current
		var outgoing := next - current
		var local_radius := minf(
			radius,
			minf(incoming.length(), outgoing.length()) * 0.35
		)
		if local_radius <= 0.02:
			output.append(current)
			continue
		var start := current + incoming.normalized() * local_radius
		var finish := current + outgoing.normalized() * local_radius
		output.append(start)
		for step in range(1, 4):
			var t := float(step) / 4.0
			var one_minus := 1.0 - t
			var point := one_minus * one_minus * start + 2.0 * one_minus * t * current + t * t * finish
			output.append(point)
		output.append(finish)
	return output


static func _corner_has_nearby_port(
	corner: Vector2,
	center: Vector2,
	size: Vector2,
	radius: float,
	ports: Array
) -> bool:
	var half := size * 0.5
	for raw_port: Variant in ports:
		if typeof(raw_port) != TYPE_DICTIONARY:
			continue
		var port: Dictionary = raw_port
		var side := str(port.get("side", ""))
		if str(port.get("geometry_mode", "connector")) == "shared_wall":
			if (side == "north" and absf(corner.y - (center.y - size.y * 0.5)) < 0.02) or (side == "south" and absf(corner.y - (center.y + size.y * 0.5)) < 0.02) or (side == "east" and absf(corner.x - (center.x + size.x * 0.5)) < 0.02) or (side == "west" and absf(corner.x - (center.x - size.x * 0.5)) < 0.02):
				return true
		var offset := float(port.get("offset", 0.0))
		var half_width := float(port.get("width", 1.8)) * 0.5
		var margin := radius + half_width + 0.25
		if side == "north" or side == "south":
			var portal_x := center.x + offset
			if absf(portal_x - corner.x) <= margin:
				return true
		elif side == "east" or side == "west":
			var portal_z := center.y + offset
			if absf(portal_z - corner.y) <= margin:
				return true
	return false


static func _port_interval(side: String, offset: float, width: float, size: Vector2) -> Vector2:
	var half_width := maxf(0.0, width * 0.5)
	match side:
		"north":
			return Vector2((size.x * 0.5 + offset - half_width) / size.x, (size.x * 0.5 + offset + half_width) / size.x)
		"east":
			return Vector2((size.y * 0.5 + offset - half_width) / size.y, (size.y * 0.5 + offset + half_width) / size.y)
		"south":
			return Vector2((size.x * 0.5 - offset - half_width) / size.x, (size.x * 0.5 - offset + half_width) / size.x)
		"west":
			return Vector2((size.y * 0.5 - offset - half_width) / size.y, (size.y * 0.5 - offset + half_width) / size.y)
	return Vector2.ZERO


static func _point_is_protected(side: String, t: float, size: Vector2, ports: Array) -> bool:
	for raw_port: Variant in ports:
		if typeof(raw_port) != TYPE_DICTIONARY:
			continue
		var port: Dictionary = raw_port
		if str(port.get("side", "")) != side:
			continue
		if str(port.get("geometry_mode", "connector")) == "shared_wall":
			return true
		var length := size.x if side in ["north", "south"] else size.y
		var interval := _port_interval(
			side,
			float(port.get("offset", 0.0)),
			float(port.get("width", 1.8)),
			size
		)
		# Protect the opening and a small wall return on either side.
		var margin := 0.35 / maxf(length, 0.01)
		if t >= interval.x - margin and t <= interval.y + margin:
			return true
	return false


static func _add_sample(samples: Array[float], value: float) -> void:
	var clamped := clampf(value, 0.0, 1.0)
	for existing: float in samples:
		if absf(existing - clamped) < 0.0001:
			return
	samples.append(clamped)


static func _connector_path_candidates(
	connector: Dictionary,
	transition_layout: Dictionary,
	curvature: float,
	seed: int
) -> Array[PackedVector3Array]:
	var candidates: Array[PackedVector3Array] = []
	var requested_family := str(transition_layout.get("path_family", "straight"))
	var width := maxf(0.9, float(connector.get("width", 1.8)))
	var effective_curvature := maxf(curvature, width * 0.65)
	var curved_layout := transition_layout.duplicate(true)
	curved_layout["path_family"] = "bent"

	# Try both sides of the direct path at several continuous bend amplitudes.
	# This is still a single connector between its authored endpoint spaces: it
	# only routes around intervening geometry and never adds graph connections.
	var first_sign := -1.0 if posmod(seed, 2) == 1 else 1.0
	for bend_pattern in ["single", "early", "late", "s_curve"]:
		for scale in [0.75, 1.0, 1.35, 1.75, 2.1]:
			for sign_value in [first_sign, -first_sign]:
				var candidate_layout := curved_layout.duplicate(true)
				candidate_layout["bend_pattern"] = bend_pattern
				var path := _compose_connector_path(
					connector,
					candidate_layout,
					effective_curvature,
					sign_value,
					float(scale)
				)
				if path.size() >= 2:
					candidates.append(path)

	# Straight is preferred for authored straight transitions, but remains a
	# fallback for curved profiles when no curved path can fit.
	var straight := _compose_connector_path(
		connector,
		{"path_family": "straight"},
		0.0,
		1.0,
		1.0
	)
	if requested_family in ["straight", "direct"]:
		candidates.push_front(straight)
	else:
		candidates.append(straight)
	return candidates


static func _connector_candidate_clear(
	design: LevelDesignModel,
	layout: Dictionary,
	transition_id: String,
	footprint: PackedVector2Array,
	floor_y: float
) -> bool:
	if footprint.size() < 4:
		return false

	var transition: Dictionary = design.transitions.get(
		transition_id,
		{}
	)

	if transition.is_empty():
		return false

	var transition_layouts := ConnectorGeometry.build_transition_layout_lookup(
		layout
	)

	var transition_layout: Dictionary = transition_layouts.get(
		transition_id,
		{}
	)

	if transition_layout.is_empty():
		return false

	var portal_width := float(
		transition_layout.get("width", 0.0)
	)

	if portal_width <= 0.0:
		return false

	var from_id := str(transition.get("from_space_id", ""))
	var to_id := str(transition.get("to_space_id", ""))

	var wall_depth := maxf(
		float(layout.get("wall_thickness", 0.22)),
		EPSILON
	)

	var spaces_by_id: Dictionary = {}

	for raw_space: Variant in layout.get("spaces", []):
		if typeof(raw_space) != TYPE_DICTIONARY:
			continue

		var space: Dictionary = raw_space
		var space_id := str(space.get("space_id", ""))

		if not space_id.is_empty():
			spaces_by_id[space_id] = space

	# Проверяем footprint против всех помещений этажа, включая оба endpoint.
	# Для endpoint допускается только фактическая зона подхода к порталу.
	for raw_space: Variant in layout.get("spaces", []):
		if typeof(raw_space) != TYPE_DICTIONARY:
			continue

		var space: Dictionary = raw_space
		var space_id := str(space.get("space_id", ""))

		var center: Array = space.get("center", [])

		if center.size() != 3:
			continue

		if absf(float(center[1]) - floor_y) > 0.05:
			continue

		var boundary := _to_polygon(
			space.get("boundary", [])
		)

		if boundary.size() < 3:
			continue

		var allowed_portal_regions: Array[PackedVector2Array] = []

		if space_id == from_id or space_id == to_id:
			allowed_portal_regions = (
				ConnectorGeometry.get_endpoint_portal_approach_regions(
					space,
					transition,
					transition_layout,
					space_id,
					portal_width * 0.5 + 0.02,
					wall_depth
				)
			)

		if space_id != from_id and space_id != to_id:
			if not Geometry2D.intersect_polygons(
				footprint,
				boundary
			).is_empty():
				return false

			continue

		var intrusion_area := (
			ConnectorGeometry.get_intersection_outside_shared_area(
				footprint,
				boundary,
				allowed_portal_regions
			)
		)

		if intrusion_area > ConnectorGeometry.AREA_EPSILON:
			return false

	# Проверяем пересечения с уже построенными соединителями.
	# Общая комната сама по себе больше не является разрешённым пересечением.
	var transition_layouts_by_id := transition_layouts

	for raw_connector: Variant in layout.get("connectors", []):
		if typeof(raw_connector) != TYPE_DICTIONARY:
			continue

		var existing: Dictionary = raw_connector
		var existing_id := str(existing.get("transition_id", ""))

		if existing_id.is_empty() or existing_id == transition_id:
			continue

		var existing_start: Array = existing.get("start", [])

		if existing_start.size() != 3:
			continue

		if absf(float(existing_start[1]) - floor_y) > 0.05:
			continue

		var existing_transition: Dictionary = design.transitions.get(
			existing_id,
			{}
		)

		if existing_transition.is_empty():
			continue

		var existing_footprint := _to_polygon(
			existing.get("footprint", [])
		)

		if existing_footprint.size() < 4:
			continue

		var existing_layout: Dictionary = transition_layouts_by_id.get(
			existing_id,
			{}
		)

		var existing_width := float(
			existing_layout.get(
				"width",
				existing.get("width", 0.0)
			)
		)

		var shared_ids := ConnectorGeometry.get_shared_endpoint_spaces(
			transition,
			existing_transition
		)

		var shared_portal_regions := (
			ConnectorGeometry.get_shared_portal_overlap_regions(
				shared_ids,
				transition,
				transition_layout,
				existing_transition,
				existing_layout,
				spaces_by_id,
				portal_width * 0.5 + 0.02,
				wall_depth,
				existing_width * 0.5 + 0.02,
				wall_depth
			)
		)

		if ConnectorGeometry.has_invalid_intersection(
			footprint,
			existing_footprint,
			shared_portal_regions
		):
			return false

	return true


static func _compose_connector_path(
	connector: Dictionary,
	transition_layout: Dictionary,
	curvature: float,
	bend_sign: float,
	bend_scale: float
) -> PackedVector3Array:
	var start_data: Array = connector.get("start", [])
	var end_data: Array = connector.get("end", [])
	if start_data.size() != 3 or end_data.size() != 3:
		return PackedVector3Array()
	var start := Vector3(float(start_data[0]), float(start_data[1]), float(start_data[2]))
	var finish := Vector3(float(end_data[0]), float(end_data[1]), float(end_data[2]))
	var delta := Vector2(finish.x - start.x, finish.z - start.z)
	var length := delta.length()
	var path_family := str(transition_layout.get("path_family", "bent"))
	if path_family in ["straight", "direct"] or length < 0.1 or curvature <= 0.01:
		return PackedVector3Array([start, finish])

	# A sin^2 lateral offset has zero lateral derivative at both endpoints.
	# The connector therefore leaves and enters its existing cardinal portals
	# normally, instead of cutting a diagonal wedge across a doorway.
	var direction := delta.normalized()
	var perpendicular := Vector2(-direction.y, direction.x)
	var bend_limit := minf(maxf(0.75, float(connector.get("width", 1.8)) * 1.75), length * 0.34)
	var bend := minf(curvature * bend_scale, bend_limit) * signf(bend_sign)
	var bend_pattern := str(transition_layout.get("bend_pattern", "single"))
	var sample_count := 16 if bend_pattern == "s_curve" else 12
	var path := PackedVector3Array()
	for sample_index in range(sample_count + 1):
		var t := float(sample_index) / float(sample_count)
		var curve_t := t
		if bend_pattern == "early":
			curve_t = pow(t, 0.72)
		elif bend_pattern == "late":
			curve_t = pow(t, 1.38)
		var base_wave := pow(sin(PI * curve_t), 2.0)
		var lateral := bend * base_wave
		if bend_pattern == "s_curve":
			lateral *= sin(TAU * t) * 2.0
		var point_2d := Vector2(start.x, start.z).lerp(
			Vector2(finish.x, finish.z),
			t
		) + perpendicular * lateral
		path.append(Vector3(point_2d.x, lerpf(start.y, finish.y, t), point_2d.y))
	return path

static func _polyline_outline(path: PackedVector3Array, width: float, variation: float) -> Dictionary:
	if path.size() < 2 or width <= 0.0:
		return {"valid": false}
	var left := PackedVector2Array()
	var right := PackedVector2Array()
	var half_width := width * 0.5
	for i in range(path.size()):
		var current := Vector2(path[i].x, path[i].z)
		var previous_dir := Vector2.ZERO
		var next_dir := Vector2.ZERO
		if i > 0:
			previous_dir = current - Vector2(path[i - 1].x, path[i - 1].z)
		if i < path.size() - 1:
			next_dir = Vector2(path[i + 1].x, path[i + 1].z) - current
		if previous_dir.length() > EPSILON:
			previous_dir = previous_dir.normalized()
		if next_dir.length() > EPSILON:
			next_dir = next_dir.normalized()
		var normal: Vector2
		if i == 0:
			normal = Vector2(-next_dir.y, next_dir.x)
		elif i == path.size() - 1:
			normal = Vector2(-previous_dir.y, previous_dir.x)
		else:
			var n0 := Vector2(-previous_dir.y, previous_dir.x)
			var n1 := Vector2(-next_dir.y, next_dir.x)
			normal = (n0 + n1).normalized()
			if normal.length() < EPSILON:
				normal = n1
			var denominator := maxf(0.25, absf(normal.dot(n1)))
			normal *= minf(2.0, 1.0 / denominator)
		var t := float(i) / float(path.size() - 1)
		var local_half := half_width * (1.0 + sin(t * PI) * variation)
		left.append(current + normal * local_half)
		right.append(current - normal * local_half)
	var footprint := PackedVector2Array()
	for point: Vector2 in left:
		footprint.append(point)
	for i in range(right.size() - 1, -1, -1):
		footprint.append(right[i])
	if _has_self_intersections(footprint):
		return {"valid": false}
	return {
		"valid": true,
		"left": left,
		"right": right,
		"footprint": footprint
	}


static func _polyline_length(path: PackedVector3Array) -> float:
	var total := 0.0
	for i in range(path.size() - 1):
		total += path[i].distance_to(path[i + 1])
	return total


static func _actor_standing_region(
	polygon: PackedVector2Array,
	clearance_radius: float
) -> Dictionary:
	if clearance_radius <= 0.01:
		return {"valid": true, "area_m2": _measure_polygon(polygon).area_m2}
	var eroded_polygons := Geometry2D.offset_polygon(
		polygon,
		-clearance_radius,
		1
	)
	var largest_area := 0.0
	for eroded: PackedVector2Array in eroded_polygons:
		if eroded.size() < 3 or Geometry2D.triangulate_polygon(eroded).is_empty():
			continue
		var candidate_area := float(_measure_polygon(eroded).area_m2)
		if candidate_area > largest_area:
			largest_area = candidate_area
	return {
		"valid": largest_area >= 0.05,
		"area_m2": largest_area
	}


static func _minimum_polyline_turn_radius(path: PackedVector3Array) -> float:
	if path.size() < 3:
		return INF
	var minimum_radius := INF
	for i in range(1, path.size() - 1):
		var a := Vector2(path[i - 1].x, path[i - 1].z)
		var b := Vector2(path[i].x, path[i].z)
		var c := Vector2(path[i + 1].x, path[i + 1].z)
		var ab := a.distance_to(b)
		var bc := b.distance_to(c)
		var ac := a.distance_to(c)
		var twice_area := absf((b - a).cross(c - a))
		if twice_area <= EPSILON:
			continue
		var radius := (ab * bc * ac) / (2.0 * twice_area)
		minimum_radius = minf(minimum_radius, radius)
	return minimum_radius


static func _hard_metrics_satisfied(
	measured: Dictionary,
	profile_metrics: Dictionary
) -> bool:
	for metric_name: Variant in profile_metrics:
		var raw_requirement: Variant = profile_metrics[metric_name]
		if typeof(raw_requirement) != TYPE_DICTIONARY:
			continue
		var requirement: Dictionary = raw_requirement
		if str(requirement.get("mode", "preference")) != "hard":
			continue
		var key := str(metric_name)
		if not measured.has(key):
			continue
		var actual := float(measured[key])
		var minimum := float(requirement.get("min", -INF))
		var maximum := float(requirement.get("max", INF))
		if actual < minimum - 0.01 or actual > maximum + 0.01:
			return false
	return true


static func _metric_profile_score(
	measured: Dictionary,
	profile_metrics: Dictionary
) -> float:
	var score := 0.0
	for metric_name: Variant in profile_metrics:
		var requirement: Variant = profile_metrics[metric_name]
		if typeof(requirement) != TYPE_DICTIONARY:
			continue
		var metric: Dictionary = requirement
		if not metric.has("target") or not measured.has(str(metric_name)):
			continue
		var target := float(metric.get("target", 0.0))
		var actual := float(measured[str(metric_name)])
		var minimum := float(metric.get("min", target))
		if target <= 0.0 and minimum <= 0.0:
			continue
		var maximum := float(metric.get("max", target))
		var range_size := maximum - minimum
		if not is_finite(range_size):
			range_size = absf(target) * 0.5
		var normalization := maxf(
			0.1,
			maxf(absf(target) * 0.25, range_size)
		)
		var weight := maxf(0.0, float(metric.get("weight", 0.0)))
		score += absf(actual - target) / normalization * weight
	return score


static func _measure_polygon(polygon: PackedVector2Array) -> Dictionary:
	var twice_area := 0.0
	var perimeter := 0.0
	for i in range(polygon.size()):
		var a := polygon[i]
		var b := polygon[(i + 1) % polygon.size()]
		twice_area += a.x * b.y - b.x * a.y
		perimeter += a.distance_to(b)
	var area := absf(twice_area) * 0.5
	var compactness := 0.0
	if perimeter > EPSILON:
		compactness = 4.0 * PI * area / (perimeter * perimeter)
	var min_x := INF
	var min_y := INF
	var max_x := -INF
	var max_y := -INF
	for point: Vector2 in polygon:
		min_x = minf(min_x, point.x)
		min_y = minf(min_y, point.y)
		max_x = maxf(max_x, point.x)
		max_y = maxf(max_y, point.y)
	var bounds_size := Vector2(max_x - min_x, max_y - min_y)
	var aspect_ratio := maxf(
		bounds_size.x / maxf(bounds_size.y, EPSILON),
		bounds_size.y / maxf(bounds_size.x, EPSILON)
	)
	return {
		"area_m2": area,
		"floor_area_m2": area,
		"perimeter_m": perimeter,
		"compactness": compactness,
		"aspect_ratio": aspect_ratio,
		"bounds_size_m": [bounds_size.x, bounds_size.y],
		"vertex_count": polygon.size()
	}


static func _has_self_intersections(polygon: PackedVector2Array) -> bool:
	var count := polygon.size()
	for i in range(count):
		var a0 := polygon[i]
		var a1 := polygon[(i + 1) % count]
		for j in range(i + 1, count):
			if j == i or j == (i + 1) % count or (j + 1) % count == i:
				continue
			var b0 := polygon[j]
			var b1 := polygon[(j + 1) % count]
			if _segments_intersect(a0, a1, b0, b1):
				return true
	return false


static func _segments_intersect(a: Vector2, b: Vector2, c: Vector2, d: Vector2) -> bool:
	var o1 := _orientation(a, b, c)
	var o2 := _orientation(a, b, d)
	var o3 := _orientation(c, d, a)
	var o4 := _orientation(c, d, b)
	return (
	o1 * o2 < -POLYGON_INTERSECTION_EPSILON
	and
	o3 * o4 < -POLYGON_INTERSECTION_EPSILON
)


static func _orientation(a: Vector2, b: Vector2, c: Vector2) -> float:
	return (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)


static func _to_polygon(value: Variant) -> PackedVector2Array:
	var result := PackedVector2Array()
	if typeof(value) != TYPE_ARRAY:
		return result
	for raw_point: Variant in value:
		if typeof(raw_point) == TYPE_ARRAY and raw_point.size() == 2:
			result.append(Vector2(float(raw_point[0]), float(raw_point[1])))
		elif raw_point is Vector2:
			result.append(raw_point)
	return result


static func _vectors_to_arrays(values: PackedVector2Array) -> Array:
	var result: Array = []
	for value: Vector2 in values:
		result.append([value.x, value.y])
	return result


static func _vectors_to_arrays_3d(values: PackedVector3Array) -> Array:
	var result: Array = []
	for value: Vector3 in values:
		result.append([value.x, value.y, value.z])
	return result
