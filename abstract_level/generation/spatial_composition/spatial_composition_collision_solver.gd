extends RefCounted
class_name SpatialCompositionCollisionSolver

const Relations = preload(
	"res://abstract_level/generation/spatial_composition/spatial_composition_relations.gd"
)

static func measure_collision_residual(
	design: LevelDesignModel,
	transition_demands: Dictionary,
	room_sizes: Dictionary,
	floor_by_space: Dictionary,
	positions: Dictionary,
	portal_constraints: Dictionary,
	pair_clearance_cache: Dictionary,
	portal_requirement_cache: Dictionary
) -> Dictionary:
	var space_ids: Array = positions.keys()
	space_ids.sort()

	var maximum_residual: float = 0.0
	var maximum_pair: String = ""

	for i in range(space_ids.size()):
		var a: String = str(space_ids[i])

		for j in range(i + 1, space_ids.size()):
			var b: String = str(space_ids[j])

			if int(floor_by_space[a]) != int(floor_by_space[b]):
				continue

			var pair_key: String = Relations.space_pair_key(a, b)

			var clearance: float = float(
				pair_clearance_cache.get(
					pair_key,
					Relations.pair_clearance(design, transition_demands, a, b)
				)
			)

			var required_portal: float = float(
				portal_requirement_cache.get(
					pair_key,
					pair_portal_requirement(design, transition_demands, a, b)
				)
			)

			var delta: Vector2 = positions[b] - positions[a]
			var half_x: float = (
				float(room_sizes[a].x) + float(room_sizes[b].x)
			) * 0.5
			var half_y: float = (
				float(room_sizes[a].y) + float(room_sizes[b].y)
			) * 0.5

			var pair_residual: float = 0.0

			if required_portal > 0.0:
				var constraint: Dictionary = portal_constraints.get(
					pair_key,
					{}
				)

				var axis_x: bool = bool(constraint.get("axis_x", true))
				var tangent_extent: float = half_y if axis_x else half_x
				var tangent_delta: float = delta.y if axis_x else delta.x
				var normal_extent: float = half_x if axis_x else half_y
				var normal_delta: float = delta.x if axis_x else delta.y
				var normal_sign: float = float(
					constraint.get("normal_sign", 1.0)
				)

				var maximum_tangent_offset: float = maxf(
					0.0,
					tangent_extent - required_portal * 0.5
				)

				var tangent_excess: float = (
					absf(tangent_delta) - maximum_tangent_offset
				)

				var signed_normal_distance: float = normal_delta * normal_sign

				var normal_penetration: float = (
					normal_extent + clearance - signed_normal_distance
				)

				pair_residual = maxf(
					maxf(tangent_excess, 0.0),
					maxf(normal_penetration, 0.0)
				)
			else:
				var overlap_x: float = (
					half_x + clearance - absf(delta.x)
				)
				var overlap_y: float = (
					half_y + clearance - absf(delta.y)
				)

				if overlap_x > 0.0 and overlap_y > 0.0:
					pair_residual = minf(overlap_x, overlap_y)

			if pair_residual > maximum_residual:
				maximum_residual = pair_residual
				maximum_pair = a + " / " + b

	return {
		"residual": maximum_residual,
		"pair": maximum_pair
	}


static func pair_portal_requirement(
	design: LevelDesignModel,
	transition_demands: Dictionary,
	a: String,
	b: String
) -> float:
	var required := 0.0

	for tid_value: Variant in design.transitions.keys():
		var tid := str(tid_value)
		var transition: Dictionary = design.transitions[tid]

		var from_id := str(transition.get("from_space_id", ""))
		var to_id := str(transition.get("to_space_id", ""))

		var endpoints_match := (
			(from_id == a and to_id == b)
			or (from_id == b and to_id == a)
		)

		if not endpoints_match:
			continue

		var demand: Dictionary = transition_demands.get(tid, {})

		if bool(demand.get("vertical", false)):
			continue

		var width := transition_width(demand)

		if width <= 0.0:
			continue

		required = maxf(required, width + 0.36)

	return required


static func transition_width(demand: Dictionary) -> float:
	var minimum := maxf(0.9, float(demand.get("min_width_m", 1.2)))
	var preferred := float(demand.get("preferred_width_m", 2.0))
	var maximum := float(demand.get("max_width_m", 6.0))
	if minimum > maximum:
		return -1.0
	return clampf(preferred, minimum, maximum)


static func apply_group_offset(
	members: Array,
	positions: Dictionary,
	offset: Vector2
) -> void:
	for member_value: Variant in members:
		var member := str(member_value)
		var current_position: Vector2 = positions[member]
		positions[member] = current_position + offset


static func _resolve_room_overlaps(
	design: LevelDesignModel,
	transition_demands: Dictionary,
	room_sizes: Dictionary,
	floor_by_space: Dictionary,
	vertical_groups: Dictionary,
	positions: Dictionary,
	start_id: String,
	portal_constraints: Dictionary
) -> Dictionary:
	const MAX_ITERATIONS := 600
	const DAMPING := 0.9
	const CONTACT_MARGIN := 0.025
	const SOLVER_EPSILON := 0.001
	const VALIDATION_EPSILON := 0.02

	var space_ids: Array = positions.keys()
	space_ids.sort()

	var initial_positions: Dictionary = positions.duplicate(true)
	var group_by_space: Dictionary = vertical_groups.group_by_space
	var group_members: Dictionary = {}

	for sid: String in space_ids:
		var gid := str(group_by_space.get(sid, sid))
		if not group_members.has(gid):
			group_members[gid] = []
		group_members[gid].append(sid)
		var pair_clearance_cache: Dictionary = {}
		var portal_requirement_cache: Dictionary = {}

		for i in range(space_ids.size()):
			var a := str(space_ids[i])

			for j in range(i + 1, space_ids.size()):
				var b := str(space_ids[j])

				if int(floor_by_space[a]) != int(floor_by_space[b]):
					continue

				var pair_key := Relations.space_pair_key(a, b)

				pair_clearance_cache[pair_key] = Relations.pair_clearance(
					design,
					transition_demands,
					a,
					b
				)

				portal_requirement_cache[pair_key] = pair_portal_requirement(
					design,
					transition_demands,
					a,
					b
				)

	var pair_clearance_cache: Dictionary = {}
	var portal_requirement_cache: Dictionary = {}

	for i in range(space_ids.size()):
		var a: String = str(space_ids[i])

		for j in range(i + 1, space_ids.size()):
			var b: String = str(space_ids[j])

			if int(floor_by_space[a]) != int(floor_by_space[b]):
				continue

			var pair_key: String = Relations.space_pair_key(a, b)

			pair_clearance_cache[pair_key] = Relations.pair_clearance(
				design,
				transition_demands,
				a,
				b
			)

			portal_requirement_cache[pair_key] = pair_portal_requirement(
				design,
				transition_demands,
				a,
				b
			)

	var anchor_group := str(group_by_space.get(start_id, start_id))

	# Портальные оси выбраны до relaxation, стороны зафиксированы после него.
	# На collision stage обе величины остаются неизменными.
	var portal_pair_count := portal_constraints.size()

	var corrections := 0
	var iterations_used := 0
	var total_group_displacement := 0.0
	var termination_reason := "iteration_limit"

	var peak_constraint_violation := 0.0
	var peak_violation_pair := ""
	var previous_residual := INF
	var stagnant_iterations := 0
	var diverging_iterations := 0
	var best_residual := INF

	# Новая диагностика.
	var iteration_trace: Array = []
	var top_violations: Array = []

	for iteration in range(MAX_ITERATIONS):
		iterations_used = iteration + 1

		var applied_any := false

		for i in range(space_ids.size()):
			var a := str(space_ids[i])

			for j in range(i + 1, space_ids.size()):
				var b := str(space_ids[j])

				if int(floor_by_space[a]) != int(floor_by_space[b]):
					continue

				var group_a := str(group_by_space.get(a, a))
				var group_b := str(group_by_space.get(b, b))

				var position_a: Vector2 = positions[a]
				var position_b: Vector2 = positions[b]
				var delta := position_b - position_a

				var size_a: Vector2 = room_sizes[a]
				var size_b: Vector2 = room_sizes[b]

				var clearance = Relations.pair_clearance(
					design,
					transition_demands,
					a,
					b
				)

				var half_x := (size_a.x + size_b.x) * 0.5
				var half_y := (size_a.y + size_b.y) * 0.5

				var overlap_x = half_x + clearance - absf(delta.x)
				var overlap_y = half_y + clearance - absf(delta.y)

				var pair_key := Relations.space_pair_key(a, b)
				var required_portal := pair_portal_requirement(
					design,
					transition_demands,
					a,
					b
				)

				var relative_correction := Vector2.ZERO
				var violation := 0.0

				if required_portal > 0.0:
					var portal_constraint: Dictionary = portal_constraints.get(
						pair_key,
						{}
					)
					var portal_axis_x := bool(
						portal_constraint.get("axis_x", true)
					)

					var tangent_extent := half_y if portal_axis_x else half_x
					var tangent_delta := delta.y if portal_axis_x else delta.x

					var maximum_tangent_offset = (
	tangent_extent - required_portal * 0.5
)

					if maximum_tangent_offset < -VALIDATION_EPSILON:
						return {
							"valid": false,
							"reason": "Пространства %s и %s физически не могут обеспечить ширину портала %.2f м." % [
								a,
								b,
								required_portal
							],
							"corrections": corrections,
							"diagnostics": {
								"solver": "gauss_seidel_post_relax_locked_portal_sides",
								"iterations": iterations_used,
								"termination_reason": "portal_impossible",
								"failed_pair": pair_key,
								"required_portal": required_portal,
								"portal_axis_x": portal_axis_x
							}
						}

					var tangent_excess := absf(tangent_delta) - maxf(
						0.0,
						maximum_tangent_offset
					)

					if tangent_excess > SOLVER_EPSILON:
						var tangent_sign := signf(tangent_delta)

						if absf(tangent_sign) < SOLVER_EPSILON:
							tangent_sign = 1.0 if posmod(
								(a + b).hash(),
								2
							) == 0 else -1.0

						var tangent_push := -tangent_sign * (
							tangent_excess + CONTACT_MARGIN
						)

						if portal_axis_x:
							relative_correction.y += tangent_push
						else:
							relative_correction.x += tangent_push

						violation = maxf(violation, tangent_excess)

					var normal_delta := delta.x if portal_axis_x else delta.y
					var normal_extent := half_x if portal_axis_x else half_y
					var normal_sign := float(
						portal_constraint.get("normal_sign", 1.0)
					)

					var signed_normal_distance := normal_delta * normal_sign
					var normal_penetration = (
						normal_extent + clearance - signed_normal_distance
					)

					if normal_penetration > SOLVER_EPSILON:
						var normal_push = normal_sign * (
							normal_penetration + CONTACT_MARGIN
						)

						if portal_axis_x:
							relative_correction.x += normal_push
						else:
							relative_correction.y += normal_push

						violation = maxf(
							violation,
							normal_penetration
						)

				elif overlap_x > SOLVER_EPSILON and overlap_y > SOLVER_EPSILON:
					if overlap_x <= overlap_y:
						var sx := signf(delta.x)

						if absf(sx) < SOLVER_EPSILON:
							sx = 1.0 if posmod(
								(a + b).hash(),
								2
							) == 0 else -1.0

						relative_correction.x = sx * (
							overlap_x + CONTACT_MARGIN
						)
						violation = overlap_x
					else:
						var sy := signf(delta.y)

						if absf(sy) < SOLVER_EPSILON:
							sy = 1.0 if posmod(
								(a + b).hash(),
								2
							) == 0 else -1.0

						relative_correction.y = sy * (
							overlap_y + CONTACT_MARGIN
						)
						violation = overlap_y

				if relative_correction.length_squared() <= (
					SOLVER_EPSILON * SOLVER_EPSILON
				):
					continue

				if group_a == group_b:
					return {
						"valid": false,
						"reason": "Невозможно разрешить пространственное ограничение внутри одной вертикальной группы: %s / %s." % [
							a,
							b
						],
						"corrections": corrections,
						"diagnostics": {
							"solver": "gauss_seidel_post_relax_locked_portal_sides",
							"iterations": iterations_used,
							"termination_reason": "constraint_inside_vertical_group",
							"failed_pair": pair_key,
							"overlap_x": overlap_x,
							"overlap_y": overlap_y
						}
					}

				var movable_a := group_a != anchor_group
				var movable_b := group_b != anchor_group

				if not movable_a and not movable_b:
					return {
						"valid": false,
						"reason": "Невозможно разрешить ограничение между закреплёнными группами %s и %s." % [
							a,
							b
						],
						"corrections": corrections,
						"diagnostics": {
							"solver": "gauss_seidel_post_relax_locked_portal_sides",
							"iterations": iterations_used,
							"termination_reason": "both_groups_anchored",
							"failed_pair": pair_key
						}
					}

				if movable_a and movable_b:
					var offset_a := -relative_correction * 0.5 * DAMPING
					var offset_b := relative_correction * 0.5 * DAMPING

					apply_group_offset(
						group_members[group_a],
						positions,
						offset_a
					)
					apply_group_offset(
						group_members[group_b],
						positions,
						offset_b
					)

					total_group_displacement += (
						offset_a.length() + offset_b.length()
					)

				elif movable_a:
					var offset_a := -relative_correction * DAMPING

					apply_group_offset(
						group_members[group_a],
						positions,
						offset_a
					)

					total_group_displacement += offset_a.length()

				else:
					var offset_b := relative_correction * DAMPING

					apply_group_offset(
						group_members[group_b],
						positions,
						offset_b
					)

					total_group_displacement += offset_b.length()

				applied_any = true
				corrections += 1

				if violation > peak_constraint_violation:
					peak_constraint_violation = violation
					peak_violation_pair = pair_key

		if not applied_any:
			termination_reason = "converged"
			break

		var residual_result := measure_collision_residual(
			design,
			transition_demands,
			room_sizes,
			floor_by_space,
			positions,
			portal_constraints,
			pair_clearance_cache,
			portal_requirement_cache
		)
		var current_residual := float(residual_result.get("residual", 0.0))

		iteration_trace.append({
		"iteration": iterations_used,
		"residual": current_residual,
		"residual_pair": str(residual_result.get("pair", "unknown")),
		"corrections": corrections
		})

		best_residual = minf(best_residual, current_residual)

		if previous_residual < INF:
			if current_residual < previous_residual - 0.001:
				stagnant_iterations = 0
			else:
				stagnant_iterations += 1

			if current_residual > previous_residual + 0.02:
				diverging_iterations += 1
			else:
				diverging_iterations = 0

		previous_residual = current_residual

		if current_residual <= VALIDATION_EPSILON:
			termination_reason = "residual_converged"
			break

		if diverging_iterations >= 12 or stagnant_iterations >= 32:
			termination_reason = (
				"residual_divergence"
				if diverging_iterations >= 12
				else "residual_stagnation"
			)

			top_violations = _collect_top_violations(
			design,
			transition_demands,
			room_sizes,
			floor_by_space,
			positions,
			portal_constraints,
			12
			)

			return {
				"valid": false,
				"reason": "Collision solver остановлен: остаточное нарушение %.3f м, пара %s, причина %s." % [
					current_residual,
					str(residual_result.get("pair", "unknown")),
					termination_reason
				],
				"corrections": corrections,
				"diagnostics": {
					"solver": "gauss_seidel_post_relax_locked_portal_sides",
					"iterations": iterations_used,
					"termination_reason": termination_reason,
					"current_residual": current_residual,
					"best_residual": best_residual,
					"residual_pair": str(residual_result.get("pair", "unknown")),
					"stagnant_iterations": stagnant_iterations,
					"diverging_iterations": diverging_iterations,
					"total_group_displacement": total_group_displacement,
					"portal_pair_count": portal_pair_count,
					"iteration_trace": iteration_trace,
					"top_violations": top_violations,
					"initial_positions": _serialize_positions(initial_positions),
					"final_positions": _serialize_positions(positions)
				}
			}

		var displacement_limit := 40.0
		var displacement_scale := 0.0

		for sid: String in space_ids:
			displacement_scale += maxf(
				room_sizes[sid].x,
				room_sizes[sid].y
			)

		displacement_limit = maxf(
			displacement_limit,
			displacement_scale * 2.5
		)

		var max_candidate_displacement := 0.0
		var max_displacement_space := ""

		for sid: String in space_ids:
			var displacement = positions[sid].distance_to(initial_positions[sid])
			if displacement > max_candidate_displacement:
				max_candidate_displacement = displacement
				max_displacement_space = sid

		if max_candidate_displacement > displacement_limit:
			return {
				"valid": false,
				"reason": "Решатель ограничений расходится: пространство %s сместилось на %.2f м (предел %.2f м)." % [
					max_displacement_space,
					max_candidate_displacement,
					displacement_limit
				],
				"corrections": corrections,
				"diagnostics": {
					"solver": "gauss_seidel_post_relax_locked_portal_sides",
					"iterations": iterations_used,
					"termination_reason": "displacement_divergence",
					"maximum_space_displacement": max_candidate_displacement,
					"maximum_displacement_space": max_displacement_space,
					"displacement_limit": displacement_limit,
					"total_group_displacement": total_group_displacement,
					"portal_pair_count": portal_pair_count
				}
			}

	# Финальная проверка физических пересечений.
	var final_max_overlap := 0.0
	var final_max_overlap_pair := ""

	for i in range(space_ids.size()):
		var a := str(space_ids[i])

		for j in range(i + 1, space_ids.size()):
			var b := str(space_ids[j])

			if int(floor_by_space[a]) != int(floor_by_space[b]):
				continue

			var delta: Vector2 = positions[b] - positions[a]

			var pair_key := Relations.space_pair_key(a, b)
			var clearance := float(pair_clearance_cache[pair_key])

			var overlap_x = (
				(room_sizes[a].x + room_sizes[b].x) * 0.5
				+ clearance
				- absf(delta.x)
			)

			var overlap_y = (
				(room_sizes[a].y + room_sizes[b].y) * 0.5
				+ clearance
				- absf(delta.y)
			)

			var pair_overlap := minf(overlap_x, overlap_y)

			if overlap_x > VALIDATION_EPSILON and overlap_y > VALIDATION_EPSILON:
				if pair_overlap > final_max_overlap:
					final_max_overlap = pair_overlap
					final_max_overlap_pair = a + " / " + b

				return {
					"valid": false,
					"reason": "После разрешения коллизий пересекаются пространства %s и %s: penetration X=%.3f, Z=%.3f." % [
						a,
						b,
						overlap_x,
						overlap_y
					],
					"corrections": corrections,
					"diagnostics": {
						"solver": "gauss_seidel_post_relax_locked_portal_sides",
						"iterations": iterations_used,
						"termination_reason": "unresolved_room_overlap",
						"failed_pair": a + " / " + b,
						"overlap_x": overlap_x,
						"overlap_y": overlap_y,
						"final_max_overlap": pair_overlap,
						"peak_constraint_violation": peak_constraint_violation,
						"peak_violation_pair": peak_violation_pair,
						"total_group_displacement": total_group_displacement,
						"portal_pair_count": portal_pair_count
					}
				}

	# Финальная проверка ширины порталов по тем же зафиксированным осям.
	var max_portal_deficit := 0.0
	var max_portal_pair := ""

	for i in range(space_ids.size()):
		var a := str(space_ids[i])

		for j in range(i + 1, space_ids.size()):
			var b := str(space_ids[j])

			if int(floor_by_space[a]) != int(floor_by_space[b]):
				continue

			var pair_key := Relations.space_pair_key(a, b)
			var required := float(
				portal_requirement_cache[pair_key]
			)

			if required <= 0.0:
				continue

			var portal_constraint: Dictionary = portal_constraints.get(
				pair_key,
				{}
			)
			var portal_axis_x := bool(
				portal_constraint.get("axis_x", true)
			)

			var delta: Vector2 = positions[b] - positions[a]
			var normal_delta := delta.x if portal_axis_x else delta.y
			var normal_extent = (
				(room_sizes[a].x + room_sizes[b].x) * 0.5
				if portal_axis_x
				else (room_sizes[a].y + room_sizes[b].y) * 0.5
			)
			var locked_normal_sign := float(
				portal_constraint.get("normal_sign", 1.0)
			)
			var signed_normal_distance := normal_delta * locked_normal_sign
			var normal_deficit = (
				normal_extent
				+ float(pair_clearance_cache[pair_key])
				- signed_normal_distance
			)

			if normal_deficit > VALIDATION_EPSILON:
				return {
					"valid": false,
					"reason": "Нарушена зафиксированная сторона портала между %s и %s: отклонение %.3f м." % [
						a,
						b,
						normal_deficit
					],
					"corrections": corrections,
					"diagnostics": {
						"solver": "gauss_seidel_post_relax_locked_portal_sides",
						"iterations": iterations_used,
						"termination_reason": "unresolved_portal_side",
						"failed_pair": a + " / " + b,
						"normal_deficit": normal_deficit,
						"normal_sign": locked_normal_sign,
						"portal_axis_x": portal_axis_x
					}
				}

			var tangent_overlap = (
				(room_sizes[a].y + room_sizes[b].y) * 0.5 - absf(delta.y)
				if portal_axis_x
				else (room_sizes[a].x + room_sizes[b].x) * 0.5 - absf(delta.x)
			)

			var deficit = required - tangent_overlap

			if deficit > VALIDATION_EPSILON:
				max_portal_deficit = deficit
				max_portal_pair = a + " / " + b

				return {
					"valid": false,
					"reason": "Недостаточная ширина портала между %s и %s: %.3f м, требуется %.3f м." % [
						a,
						b,
						tangent_overlap,
						required
					],
					"corrections": corrections,
					"diagnostics": {
						"solver": "gauss_seidel_post_relax_locked_portal_sides",
						"iterations": iterations_used,
						"termination_reason": "unresolved_portal_width",
						"failed_pair": max_portal_pair,
						"portal_overlap": tangent_overlap,
						"portal_required": required,
						"portal_deficit": deficit,
						"portal_axis_x": portal_axis_x,
						"total_group_displacement": total_group_displacement
					}
				}

	var maximum_space_displacement := 0.0
	var maximum_displacement_space := ""

	for sid: String in space_ids:
		var initial_position: Vector2 = initial_positions[sid]
		var final_position: Vector2 = positions[sid]
		var displacement := initial_position.distance_to(final_position)

		if displacement > maximum_space_displacement:
			maximum_space_displacement = displacement
			maximum_displacement_space = sid

	var final_diagnostics := {
		"solver": "gauss_seidel_post_relax_locked_portal_sides",
		"iterations": iterations_used,
		"termination_reason": termination_reason,
		"corrections": corrections,
		"peak_constraint_violation": peak_constraint_violation,
		"peak_violation_pair": peak_violation_pair,
		"max_portal_deficit": max_portal_deficit,
		"max_portal_pair": max_portal_pair,
		"total_group_displacement": total_group_displacement,
		"maximum_space_displacement": maximum_space_displacement,
		"maximum_displacement_space": maximum_displacement_space,
		"portal_pair_count": portal_pair_count,
		"vertical_group_count": group_members.size(),
		"anchor_group": anchor_group
	}

	return {
		"valid": true,
		"corrections": corrections,
		"diagnostics": final_diagnostics
	}


static func _serialize_positions(positions: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	var ids: Array = positions.keys()
	ids.sort()

	for id_value: Variant in ids:
		var id := str(id_value)
		var position: Vector2 = positions[id]
		result[id] = [position.x, position.y]

	return result


static func _collect_top_violations(
	design: LevelDesignModel,
	transition_demands: Dictionary,
	room_sizes: Dictionary,
	floor_by_space: Dictionary,
	positions: Dictionary,
	portal_constraints: Dictionary,
	limit: int = 12
) -> Array:
	var violations: Array = []
	var space_ids: Array = positions.keys()
	space_ids.sort()

	for i in range(space_ids.size()):
		var a := str(space_ids[i])

		for j in range(i + 1, space_ids.size()):
			var b := str(space_ids[j])

			if int(floor_by_space[a]) != int(floor_by_space[b]):
				continue

			var position_a: Vector2 = positions[a]
			var position_b: Vector2 = positions[b]
			var delta := position_b - position_a
			var size_a: Vector2 = room_sizes[a]
			var size_b: Vector2 = room_sizes[b]

			var half_x := (size_a.x + size_b.x) * 0.5
			var half_y := (size_a.y + size_b.y) * 0.5

			var clearance := Relations.pair_clearance(
				design, transition_demands, a, b
			)

			var required_portal := pair_portal_requirement(
				design, transition_demands, a, b
			)

			var pair_key := Relations.space_pair_key(a, b)
			var constraint: Dictionary = portal_constraints.get(pair_key, {})

			var residual := 0.0
			var overlap_x := half_x + clearance - absf(delta.x)
			var overlap_y := half_y + clearance - absf(delta.y)
			var tangent_excess := 0.0
			var normal_penetration := 0.0

			var axis_x := bool(constraint.get("axis_x", true))
			var normal_sign := float(constraint.get("normal_sign", 1.0))

			if required_portal > 0.0:
				var tangent_extent := half_y if axis_x else half_x
				var tangent_delta := delta.y if axis_x else delta.x
				var normal_extent := half_x if axis_x else half_y
				var normal_delta := delta.x if axis_x else delta.y

				tangent_excess = maxf(
	0.0,
	absf(tangent_delta) - maxf(0.0, tangent_extent - required_portal * 0.5)
)

				normal_penetration = maxf(
					0.0,
					normal_extent + clearance - normal_delta * normal_sign
				)

				residual = maxf(tangent_excess, normal_penetration)
			else:
				if overlap_x > 0.0 and overlap_y > 0.0:
					residual = minf(overlap_x, overlap_y)

			if residual <= 0.001:
				continue

			violations.append({
				"pair": pair_key,
				"space_a": a,
				"space_b": b,
				"residual": residual,
				"constraint_type": "portal" if required_portal > 0.0 else "overlap",
				"position_a": [position_a.x, position_a.y],
				"position_b": [position_b.x, position_b.y],
				"delta": [delta.x, delta.y],
				"size_a": [size_a.x, size_a.y],
				"size_b": [size_b.x, size_b.y],
				"clearance": clearance,
				"overlap_x": overlap_x,
				"overlap_y": overlap_y,
				"required_portal": required_portal,
				"portal_axis_x": axis_x,
				"normal_sign": normal_sign,
				"tangent_excess": tangent_excess,
				"normal_penetration": normal_penetration
			})

	violations.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool:
			return float(a.get("residual", 0.0)) > float(b.get("residual", 0.0))
	)

	if violations.size() > limit:
		violations.resize(limit)

	return violations
