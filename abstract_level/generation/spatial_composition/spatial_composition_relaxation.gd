extends RefCounted
class_name SpatialCompositionRelaxation

const Config = preload(
	"res://abstract_level/generation/spatial_composition/spatial_composition_config.gd"
)

const Relations = preload(
	"res://abstract_level/generation/spatial_composition/spatial_composition_relations.gd"
)


static func relax_positions(
	design: LevelDesignModel,
	transition_demands: Dictionary,
	adjacency: Dictionary,
	room_sizes: Dictionary,
	floor_by_space: Dictionary,
	vertical_groups: Dictionary,
	positions: Dictionary,
	start_id: String,
	seed: int,
	portal_constraints: Dictionary
) -> void:
	var space_ids: Array = positions.keys()
	var initial_positions_for_relax: Dictionary = positions.duplicate(true)
	space_ids.sort()
	var transition_ids: Array = design.transitions.keys()
	transition_ids.sort()
	var group_by_space: Dictionary = vertical_groups.group_by_space
	var anchor_group := str(group_by_space.get(start_id, start_id))
	var group_members: Dictionary = {}

	for sid: String in space_ids:
		var gid := str(group_by_space.get(sid, sid))
		if not group_members.has(gid):
			group_members[gid] = []
		group_members[gid].append(sid)

	var pair_clearance_cache: Dictionary = {}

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

	for iteration in range(Config.SOLVER_ITERATIONS):
		var forces: Dictionary = {}

		for sid: String in space_ids:
			forces[sid] = Vector2.ZERO

		# Graph springs maintain useful corridor lengths and align portal axes.
		for tid_value: Variant in transition_ids:
			var tid := str(tid_value)
			var td: Dictionary = transition_demands[tid]

			if bool(td.get("vertical", false)):
				continue

			var tr: Dictionary = design.transitions[tid]
			var a := str(tr.get("from_space_id", ""))
			var b := str(tr.get("to_space_id", ""))
			var delta: Vector2 = positions[b] - positions[a]
			var portal_key := Relations.space_pair_key(a, b)
			var portal_constraint: Dictionary = portal_constraints.get(portal_key, {})
			var axis_x := bool(portal_constraint.get(
				"axis_x",
				absf(delta.x) >= absf(delta.y)
			))

			var preferred_gap := float(td.get("preferred_connector_length_m", 3.0))
			var minimum_gap := float(td.get("min_connector_length_m", 2.0))
			var geometry_mode := str(td.get("geometry_mode", "connector"))

			# A shared-wall portal requires coincident world-space port points in
			# the legacy layout contract. A slight 2 cm envelope overlap allows the
			# overlap resolver to leave a small, validator-safe contact tolerance.
			var gap_target := (
				-0.02
				if geometry_mode == "shared_wall"
				else maxf(minimum_gap, preferred_gap) + 0.55
			)

			var target_axis = (
				room_sizes[a].x * 0.5 + room_sizes[b].x * 0.5 + gap_target
				if axis_x
				else room_sizes[a].y * 0.5 + room_sizes[b].y * 0.5 + gap_target
			)

			var axis_delta := delta.x if axis_x else delta.y

			# During relaxation the side is intentionally not locked. The
			# spring follows the current geometric ordering; the final side is
			# captured only after the embedding has settled.
			var sign_axis := signf(axis_delta)

			if absf(sign_axis) < 0.01:
				sign_axis = 1.0 if a < b else -1.0

			var distance_error = absf(axis_delta) - target_axis
			var axis_force := sign_axis * clampf(distance_error * 0.035, -0.75, 0.75)
			var tangent_delta := delta.y if axis_x else delta.x

			var required_port_width := maxf(
				float(td.get("min_width_m", 1.2)),
				float(td.get("preferred_width_m", 2.0))
			)

			var tangent_limit = (
				(room_sizes[a].y + room_sizes[b].y) * 0.5 - required_port_width - 0.40
				if axis_x
				else (room_sizes[a].x + room_sizes[b].x) * 0.5 - required_port_width - 0.40
			)

			var tangent_force := 0.0

			if absf(tangent_delta) > maxf(0.0, tangent_limit):
				# Keep diagonal offsets whenever the wall overlap can still host the
				# required portal. Pull only when the actual overlap is insufficient.
				tangent_force = signf(tangent_delta) * minf(
					0.9,
					(absf(tangent_delta) - maxf(0.0, tangent_limit)) * 0.10
				)

			var force := (
				Vector2(axis_force, tangent_force)
				if axis_x
				else Vector2(tangent_force, axis_force)
			)

			var spring_force_a: Vector2 = forces[a]
			var spring_force_b: Vector2 = forces[b]
			spring_force_a += force
			spring_force_b -= force
			forces[a] = spring_force_a
			forces[b] = spring_force_b

		# Room envelopes repel one another on the same floor.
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

				if overlap_x > 0.0 and overlap_y > 0.0:
					if overlap_x < overlap_y:
						var sx := signf(delta.x)

						if absf(sx) < 0.01:
							sx = 1.0 if int((a + b).hash()) % 2 == 0 else -1.0

						var push_x := sx * minf(1.0, overlap_x * 0.16)
						var repel_force_a_x: Vector2 = forces[a]
						var repel_force_b_x: Vector2 = forces[b]
						repel_force_a_x.x -= push_x
						repel_force_b_x.x += push_x
						forces[a] = repel_force_a_x
						forces[b] = repel_force_b_x
					else:
						var sy := signf(delta.y)

						if absf(sy) < 0.01:
							sy = 1.0 if int((a + b).hash()) % 2 == 0 else -1.0

						var push_y := sy * minf(1.0, overlap_y * 0.16)
						var repel_force_a_y: Vector2 = forces[a]
						var repel_force_b_y: Vector2 = forces[b]
						repel_force_a_y.y -= push_y
						repel_force_b_y.y += push_y
						forces[a] = repel_force_a_y
						forces[b] = repel_force_b_y

		# Keep unrelated rooms out of the direct corridor envelopes. This is the
		# force that the old solver lacked: a connection is planned as usable
		# negative space, not merely as a line between two room centers.
		for tid_value: Variant in transition_ids:
			var tid := str(tid_value)

			if bool(transition_demands[tid].get("vertical", false)):
				continue

			var tr: Dictionary = design.transitions[tid]
			var a := str(tr.get("from_space_id", ""))
			var b := str(tr.get("to_space_id", ""))
			var delta: Vector2 = positions[b] - positions[a]
			var portal_key := Relations.space_pair_key(a, b)
			var portal_constraint: Dictionary = portal_constraints.get(portal_key, {})
			var axis_x := bool(portal_constraint.get(
				"axis_x",
				absf(delta.x) >= absf(delta.y)
			))

			var port_width := maxf(
				float(transition_demands[tid].get("min_width_m", 1.2)),
				float(transition_demands[tid].get("preferred_width_m", 2.0))
			)

			var segment_start: Vector2
			var segment_end: Vector2

			if axis_x:
				var overlap_min_z := maxf(
					positions[a].y - room_sizes[a].y * 0.5,
					positions[b].y - room_sizes[b].y * 0.5
				) + port_width * 0.5 + 0.18

				var overlap_max_z := minf(
					positions[a].y + room_sizes[a].y * 0.5,
					positions[b].y + room_sizes[b].y * 0.5
				) - port_width * 0.5 - 0.18

				if overlap_max_z <= overlap_min_z:
					continue

				var portal_z := clampf(
					(positions[a].y + positions[b].y) * 0.5,
					overlap_min_z,
					overlap_max_z
				)

				var corridor_normal_sign := signf(delta.x)

				if absf(corridor_normal_sign) < 0.01:
					corridor_normal_sign = 1.0 if a < b else -1.0

				if corridor_normal_sign >= 0.0:
					segment_start = Vector2(
						positions[a].x + room_sizes[a].x * 0.5,
						portal_z
					)
					segment_end = Vector2(
						positions[b].x - room_sizes[b].x * 0.5,
						portal_z
					)
				else:
					segment_start = Vector2(
						positions[a].x - room_sizes[a].x * 0.5,
						portal_z
					)
					segment_end = Vector2(
						positions[b].x + room_sizes[b].x * 0.5,
						portal_z
					)
			else:
				var overlap_min_x := maxf(
					positions[a].x - room_sizes[a].x * 0.5,
					positions[b].x - room_sizes[b].x * 0.5
				) + port_width * 0.5 + 0.18

				var overlap_max_x := minf(
					positions[a].x + room_sizes[a].x * 0.5,
					positions[b].x + room_sizes[b].x * 0.5
				) - port_width * 0.5 - 0.18

				if overlap_max_x <= overlap_min_x:
					continue

				var portal_x := clampf(
					(positions[a].x + positions[b].x) * 0.5,
					overlap_min_x,
					overlap_max_x
				)

				var corridor_normal_sign := signf(delta.y)

				if absf(corridor_normal_sign) < 0.01:
					corridor_normal_sign = 1.0 if a < b else -1.0

				if corridor_normal_sign >= 0.0:
					segment_start = Vector2(
						portal_x,
						positions[a].y + room_sizes[a].y * 0.5
					)
					segment_end = Vector2(
						portal_x,
						positions[b].y - room_sizes[b].y * 0.5
					)
				else:
					segment_start = Vector2(
						portal_x,
						positions[a].y - room_sizes[a].y * 0.5
					)
					segment_end = Vector2(
						portal_x,
						positions[b].y + room_sizes[b].y * 0.5
					)

			var segment := segment_end - segment_start
			var segment_length_sq := segment.length_squared()

			if segment_length_sq < 0.01:
				continue

			var direction := segment.normalized()
			var corridor_radius := port_width * 0.5 + 0.75

			for other: String in space_ids:
				if other in [a, b] or int(floor_by_space[other]) != int(floor_by_space[a]):
					continue

				var t := clampf(
					(positions[other] - segment_start).dot(segment) / segment_length_sq,
					0.0,
					1.0
				)

				if t <= 0.12 or t >= 0.88:
					continue

				var nearest := segment_start + segment * t
				var offset: Vector2 = positions[other] - nearest
				var desired := (
					corridor_radius
					+ minf(room_sizes[other].x, room_sizes[other].y) * 0.5
				)
				var distance := offset.length()

				if distance < desired:
					var away := offset.normalized()

					if away.length() < 0.01:
						away = Vector2(-direction.y, direction.x)

					var obstacle_force: Vector2 = forces[other]
					obstacle_force += away * minf(
						1.1,
						(desired - distance) * 0.10
					)
					forces[other] = obstacle_force

		# Apply forces to vertical groups so linked stair spaces keep their
		# shared X/Z footprint. The mission start remains a fixed anchor.
		for group_id: String in group_members:
			if group_id == anchor_group:
				continue

			var members: Array = group_members[group_id]
			var group_force := Vector2.ZERO

			for member_value: Variant in members:
				group_force += forces[str(member_value)]

			group_force /= maxf(1.0, float(members.size()))
			group_force = group_force.limit_length(1.15)

			var current_position: Vector2 = positions[str(members[0])]
			var next_position := current_position + group_force

			for member_value: Variant in members:
				positions[str(member_value)] = next_position

		# Stop the force relaxation if the embedding is escaping its initial
		# spatial scale. The collision solver gets a bounded candidate instead
		# of spending hundreds of iterations on a divergent layout.
		var displacement_limit := 40.0
		var displacement_sum := 0.0

		for sid: String in space_ids:
			displacement_sum += maxf(
				room_sizes[sid].x,
				room_sizes[sid].y
			)

		displacement_limit = maxf(
			displacement_limit,
			displacement_sum * 2.5
		)

		var max_displacement := 0.0

		for sid: String in space_ids:
			max_displacement = maxf(
				max_displacement,
				positions[sid].distance_to(initial_positions_for_relax[sid])
			)

		if max_displacement > displacement_limit:
			break
