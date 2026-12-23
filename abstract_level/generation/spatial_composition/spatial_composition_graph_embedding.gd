extends RefCounted
class_name SpatialCompositionGraphEmbedding

## Global graph embedding for LevelSpace groups.
## Every horizontal transition participates in the same solve, including cycles.
## Rooms remain axis-aligned in this compatibility stage because V3/V4 portal
## and boundary consumers still use cardinal room sides.

const Geometry = preload(
	"res://abstract_level/generation/spatial_composition/spatial_composition_geometry.gd"
)

const GOLDEN_ANGLE := 2.399963229728653
const SOLVER_ITERATIONS := 320
const EPSILON := 0.001


static func initial_positions(
	design: LevelDesignModel,
	transition_demands: Dictionary,
	adjacency: Dictionary,
	room_sizes: Dictionary,
	floor_by_space: Dictionary,
	group_by_space: Dictionary,
	start_id: String,
	seed: int
) -> Dictionary:
	var group_members: Dictionary = {}
	var group_ids: Array[String] = []
	for sid_value: Variant in design.spaces.keys():
		var sid := str(sid_value)
		var group_id := str(group_by_space.get(sid, sid))
		if not group_members.has(group_id):
			group_members[group_id] = []
			group_ids.append(group_id)
		group_members[group_id].append(sid)
	group_ids.sort()
	for group_id: String in group_ids:
		group_members[group_id].sort()

	var root_group := str(group_by_space.get(start_id, start_id))
	if not group_members.has(root_group):
		return {}

	var group_sizes: Dictionary = {}
	var group_floors: Dictionary = {}
	for group_id: String in group_ids:
		var extent := Vector2.ZERO
		var floors: Dictionary = {}
		for sid: String in group_members[group_id]:
			var size: Vector2 = room_sizes[sid]
			extent.x = maxf(extent.x, size.x)
			extent.y = maxf(extent.y, size.y)
			floors[int(floor_by_space.get(sid, 0))] = true
		group_sizes[group_id] = extent
		group_floors[group_id] = floors

	var edges: Array[Dictionary] = []
	var group_adjacency: Dictionary = {}
	for group_id: String in group_ids:
		group_adjacency[group_id] = []

	var transition_ids: Array = design.transitions.keys()
	transition_ids.sort()
	for tid_value: Variant in transition_ids:
		var tid := str(tid_value)
		var transition: Dictionary = design.transitions[tid]
		var from_id := str(transition.get("from_space_id", ""))
		var to_id := str(transition.get("to_space_id", ""))
		if not room_sizes.has(from_id) or not room_sizes.has(to_id):
			continue
		if bool(transition_demands.get(tid, {}).get("vertical", false)):
			continue
		var from_group := str(group_by_space.get(from_id, from_id))
		var to_group := str(group_by_space.get(to_id, to_id))
		if from_group == to_group:
			continue
		var demand: Dictionary = transition_demands.get(tid, {})
		var edge := {
			"transition_id": tid,
			"a": from_group,
			"b": to_group,
			"minimum_gap": float(demand.get("min_connector_length_m", 2.0)),
			"preferred_gap": float(demand.get("preferred_connector_length_m", 3.0)),
			"shared_wall": str(demand.get("geometry_mode", "connector")) == "shared_wall"
		}
		edges.append(edge)
		group_adjacency[from_group].append(to_group)
		group_adjacency[to_group].append(from_group)

	if group_ids.size() == 1:
		var singleton_positions: Dictionary = {}
		for sid: String in group_members[root_group]:
			singleton_positions[sid] = Vector2.ZERO
		return singleton_positions

	# Graph distance shells are only an initialization scaffold. Unlike the old
	# BFS tree placement, the optimization below solves all graph edges together.
	var graph_distance: Dictionary = {root_group: 0}
	var queue: Array[String] = [root_group]
	var head := 0
	while head < queue.size():
		var current := queue[head]
		head += 1
		var neighbors: Array = group_adjacency[current].duplicate()
		neighbors.sort()
		for neighbor_value: Variant in neighbors:
			var neighbor := str(neighbor_value)
			if graph_distance.has(neighbor):
				continue
			graph_distance[neighbor] = int(graph_distance[current]) + 1
			queue.append(neighbor)
	if graph_distance.size() != group_ids.size():
		return {}

	var rng := RandomNumberGenerator.new()
	rng.seed = absi(seed + 19260817)
	var strategy := posmod(seed, 4)
	var phase := rng.randf_range(-PI, PI)
	var positions: Dictionary = {root_group: Vector2.ZERO}
	var max_distance := 0
	for group_id: String in group_ids:
		max_distance = maxi(max_distance, int(graph_distance[group_id]))

	for shell in range(1, max_distance + 1):
		var shell_ids: Array[String] = []
		for group_id: String in group_ids:
			if int(graph_distance[group_id]) == shell:
				shell_ids.append(group_id)
		shell_ids.sort_custom(
			func(a: String, b: String) -> bool:
				return _stable_hash(a, seed) < _stable_hash(b, seed)
		)
		var count := shell_ids.size()
		var shell_radius := _shell_radius(shell, group_sizes, graph_distance, group_ids)
		for index in range(count):
			var group_id := shell_ids[index]
			var angle := phase
			match strategy:
				0:
					angle += TAU * float(index) / float(maxi(1, count))
				1:
					angle += float(index) * GOLDEN_ANGLE
				2:
					angle += TAU * float(index) / float(maxi(1, count)) + float(shell % 2) * PI / float(maxi(1, count))
				_:
					angle += float(index) * GOLDEN_ANGLE + float(shell) * 0.73
			angle += rng.randf_range(-0.22, 0.22)
			var radial_scale := rng.randf_range(0.90, 1.12)
			positions[group_id] = Vector2.from_angle(angle) * shell_radius * radial_scale

	# Simultaneous force solve. Edge springs close cycles; pairwise envelope
	# repulsion prevents the initialization from degenerating into a tree fan.
	var ordered_edges := edges.duplicate(true)
	var ordered_groups := group_ids.duplicate()
	var cooling_start := 0.42
	for iteration in range(SOLVER_ITERATIONS):
		var forces: Dictionary = {}
		for group_id: String in ordered_groups:
			forces[group_id] = Vector2.ZERO

		for edge: Dictionary in ordered_edges:
			var a := str(edge.a)
			var b := str(edge.b)
			var delta: Vector2 = positions[b] - positions[a]
			var distance := delta.length()
			var direction := delta / distance if distance > EPSILON else _fallback_direction(a, b, seed)
			var size_a: Vector2 = group_sizes[a]
			var size_b: Vector2 = group_sizes[b]
			var extent_a := Geometry.projected_extent(size_a, direction)
			var extent_b := Geometry.projected_extent(size_b, direction)
			var gap := 0.15 if bool(edge.shared_wall) else maxf(float(edge.minimum_gap), float(edge.preferred_gap)) + 0.55
			var target_distance := extent_a + extent_b + gap
			var error := distance - target_distance
			var spring := clampf(error * 0.026, -0.85, 0.85)
			var force := direction * spring
			forces[a] = Vector2(forces[a]) + force
			forces[b] = Vector2(forces[b]) - force

		for i in range(ordered_groups.size()):
			var a = ordered_groups[i]
			for j in range(i + 1, ordered_groups.size()):
				var b = ordered_groups[j]
				if not _groups_share_floor(group_floors[a], group_floors[b]):
					continue
				var delta: Vector2 = positions[b] - positions[a]
				var half_x = (group_sizes[a].x + group_sizes[b].x) * 0.5 + 0.18
				var half_y = (group_sizes[a].y + group_sizes[b].y) * 0.5 + 0.18
				var overlap_x = half_x - absf(delta.x)
				var overlap_y = half_y - absf(delta.y)
				if overlap_x <= 0.0 or overlap_y <= 0.0:
					continue
				var axis := Vector2.RIGHT if overlap_x < overlap_y else Vector2.DOWN
				var signed := delta.x if axis.x != 0.0 else delta.y
				if absf(signed) < EPSILON:
					signed = 1.0 if a < b else -1.0
				var magnitude := minf(overlap_x, overlap_y) * 0.11 + 0.035
				var push := axis * signf(signed) * magnitude
				forces[a] = Vector2(forces[a]) - push
				forces[b] = Vector2(forces[b]) + push

		var cooling := lerpf(cooling_start, 0.075, float(iteration) / float(SOLVER_ITERATIONS - 1))
		for group_id: String in ordered_groups:
			if group_id == root_group:
				continue
			var force: Vector2 = forces[group_id]
			if force.length() > 1.4:
				force = force.normalized() * 1.4
			positions[group_id] = Vector2(positions[group_id]) + force * cooling

	# Restore the exact shared X/Z position for vertically connected spaces.
	var result: Dictionary = {}
	for group_id: String in group_ids:
		for sid: String in group_members[group_id]:
			result[sid] = positions[group_id]
	return result


static func _shell_radius(
	shell: int,
	group_sizes: Dictionary,
	graph_distance: Dictionary,
	group_ids: Array[String]
) -> float:
	var average_extent := 7.0
	var total := 0.0
	var count := 0
	for group_id: String in group_ids:
		if int(graph_distance[group_id]) != shell:
			continue
		var size: Vector2 = group_sizes[group_id]
		total += maxf(size.x, size.y)
		count += 1
	if count > 0:
		average_extent = total / float(count)
	return float(shell) * (average_extent + 4.8)


static func _groups_share_floor(a: Dictionary, b: Dictionary) -> bool:
	for floor_index: Variant in a:
		if b.has(floor_index):
			return true
	return false


static func _stable_hash(value: String, seed: int) -> int:
	var result := seed ^ 2166136261
	for index in range(value.length()):
		result = int((result ^ value.unicode_at(index)) * 16777619) & 0x7fffffff
	return result


static func _fallback_direction(a: String, b: String, seed: int) -> Vector2:
	var angle := float(posmod(_stable_hash(a + "|" + b, seed), 628319)) / 100000.0
	return Vector2.from_angle(angle).normalized()
