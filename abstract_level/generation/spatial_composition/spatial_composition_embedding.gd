extends RefCounted
class_name SpatialCompositionEmbedding

const GraphEmbedding = preload(
	"res://abstract_level/generation/spatial_composition/spatial_composition_graph_embedding.gd"
)


static func assign_floors(
	design: LevelDesignModel,
	transition_demands: Dictionary,
	adjacency: Dictionary,
	start_id: String
) -> Dictionary:
	var floors: Dictionary = {start_id: 0}
	var queue: Array[String] = [start_id]
	var head := 0

	while head < queue.size():
		var current := queue[head]
		head += 1
		for edge: Dictionary in adjacency[current]:
			var tid := str(edge.transition_id)
			var neighbor := str(edge.neighbor_id)
			var transition_demand: Dictionary = transition_demands[tid]
			var transition: Dictionary = design.transitions[tid]
			var delta := 0
			if bool(transition_demand.get("vertical", false)):
				delta = 1 if str(transition.get("from_space_id", "")) == current else -1
			var expected := int(floors[current]) + delta
			if floors.has(neighbor):
				if int(floors[neighbor]) != expected:
					return {"valid": false, "reason": "Противоречивые этажи в цикле через Transition %s." % tid}
			else:
				floors[neighbor] = expected
				queue.append(neighbor)

	if floors.size() != design.spaces.size():
		return {"valid": false, "reason": "Топология несвязна: часть LevelSpace недостижима от старта."}

	var minimum_floor := 0
	for sid: String in floors:
		minimum_floor = mini(minimum_floor, int(floors[sid]))
	for sid: String in floors:
		floors[sid] = int(floors[sid]) - minimum_floor
	var maximum_floor := 0
	for sid: String in floors:
		maximum_floor = maxi(maximum_floor, int(floors[sid]))
	return {"valid": true, "floors": floors, "floor_count": maximum_floor + 1}


static func build_vertical_groups(
	design: LevelDesignModel,
	transition_demands: Dictionary,
	adjacency: Dictionary,
	space_ids: Array
) -> Dictionary:
	var visited: Dictionary = {}
	var groups: Array = []
	var group_by_space: Dictionary = {}
	for sid_value: Variant in space_ids:
		var sid := str(sid_value)
		if visited.has(sid):
			continue
		var group: Array[String] = []
		var queue: Array[String] = [sid]
		visited[sid] = true
		var head := 0
		while head < queue.size():
			var current := queue[head]
			head += 1
			group.append(current)
			for edge: Dictionary in adjacency[current]:
				var tid := str(edge.transition_id)
				if not bool(transition_demands[tid].get("vertical", false)):
					continue
				var neighbor := str(edge.neighbor_id)
				if not visited.has(neighbor):
					visited[neighbor] = true
					queue.append(neighbor)
		var group_id := "vg_%03d" % groups.size()
		groups.append(group)
		for member: String in group:
			group_by_space[member] = group_id
	return {"groups": groups, "group_by_space": group_by_space}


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
	return GraphEmbedding.initial_positions(
		design,
		transition_demands,
		adjacency,
		room_sizes,
		floor_by_space,
		group_by_space,
		start_id,
		seed
	)


static func group_members(group_by_space: Dictionary, group_id: String) -> Array[String]:
	var result: Array[String] = []
	for sid: String in group_by_space:
		if str(group_by_space[sid]) == group_id:
			result.append(sid)
	result.sort()
	return result


static func unique_values(source: Dictionary) -> Array[String]:
	var values: Dictionary = {}
	for sid: String in source:
		values[str(source[sid])] = true
	var result: Array[String] = []
	for value: String in values:
		result.append(value)
	result.sort()
	return result
