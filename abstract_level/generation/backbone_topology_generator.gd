
extends RefCounted
class_name BackboneTopologyGenerator

## Prototype A: Backbone Network.
## Generates an abstract spatial graph, not physical geometry.

const MIN_BACKBONE_LENGTH := 5
const MAX_BACKBONE_LENGTH := 9
const MIN_BRANCHES := 2
const MAX_BRANCHES := 6

static func generate(seed_value: int, branch_count: int = 4) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value

	var backbone_length := rng.randi_range(
		MIN_BACKBONE_LENGTH,
		MAX_BACKBONE_LENGTH
	)

	var nodes: Array[Dictionary] = []
	var edges: Array[Dictionary] = []
	var backbone: Array[String] = []
	var branches: Array[Dictionary] = []
	var edge_keys: Dictionary = {}

	# ------------------------------------------------------------
	# 1. Backbone
	# ------------------------------------------------------------

	for i in range(backbone_length):
		var id := "spine_%02d" % i
		var role := "junction"

		if i == 0:
			role = "entry"
		elif i == backbone_length - 1:
			role = "exit"
		elif i == backbone_length / 2:
			role = "landmark"

		backbone.append(id)

		nodes.append({
			"id": id,
			"kind": "backbone",
			"role": role,
			"position": Vector2(i, 0)
		})

		if i > 0:
			_add_edge(
				edges,
				edge_keys,
				backbone[i - 1],
				id,
				"primary"
			)

	# ------------------------------------------------------------
	# 2. Functional branches
	# ------------------------------------------------------------

	var safe_branch_count := clampi(
		branch_count,
		MIN_BRANCHES,
		MAX_BRANCHES
	)

	var available_anchors: Array[int] = []

	for i in range(1, backbone_length - 1):
		available_anchors.append(i)

	_shuffle(available_anchors, rng)

	for branch_index in range(
		mini(safe_branch_count, available_anchors.size())
	):
		var anchor_index: int = available_anchors[branch_index]
		var anchor_id := backbone[anchor_index]

		var branch_length := rng.randi_range(1, 3)
		var side := -1 if branch_index % 2 == 0 else 1

		var branch_node_ids: Array[String] = []
		var previous_id := anchor_id

		for depth in range(branch_length):
			var node_id := "branch_%02d_%02d" % [
				branch_index,
				depth
			]

			var role := "service_area"

			if depth == branch_length - 1:
				if branch_index % 2 == 0:
					role = "functional_area"
				else:
					role = "optional_area"

			nodes.append({
				"id": node_id,
				"kind": "branch",
				"role": role,
				"position": Vector2(
					anchor_index + (depth + 1) * 0.3,
					side * (depth + 1)
				)
			})

			_add_edge(
				edges,
				edge_keys,
				previous_id,
				node_id,
				"secondary"
			)

			branch_node_ids.append(node_id)
			previous_id = node_id

		branches.append({
			"id": "branch_route_%02d" % branch_index,
			"anchor_space_id": anchor_id,
			"space_ids": [anchor_id] + branch_node_ids,
			"endpoint_id": branch_node_ids.back(),
			"anchor_index": anchor_index,
			"role": "functional" if branch_index % 2 == 0 else "optional"
		})

	# ------------------------------------------------------------
	# 3. Alternative connections
	# ------------------------------------------------------------

	# Connect branches to different backbone segments.
	# This creates loops that change actual route choices.

	var possible_connections: Array[Dictionary] = []

	for i in range(branches.size()):
		for j in range(i + 1, branches.size()):
			var a: Dictionary = branches[i]
			var b: Dictionary = branches[j]

			if absi(
				int(a.anchor_index) - int(b.anchor_index)
			) >= 2:
				possible_connections.append({
					"a": str(a.endpoint_id),
					"b": str(b.endpoint_id),
					"distance": absi(
						int(a.anchor_index) - int(b.anchor_index)
					)
				})

	_shuffle(possible_connections, rng)

	var desired_loops := mini(
		rng.randi_range(1, 2),
		possible_connections.size()
	)

	for i in range(desired_loops):
		var connection: Dictionary = possible_connections[i]

		_add_edge(
			edges,
			edge_keys,
			str(connection.a),
			str(connection.b),
			"loopback"
		)

	# ------------------------------------------------------------
	# 4. Result
	# ------------------------------------------------------------

	var result := {
		"schema_version": 1,
		"topology_id": "backbone_%d" % seed_value,
		"seed": seed_value,
		"family": "BackboneNetwork",
		"nodes": nodes,
		"edges": edges,
		"backbone": {
			"space_ids": backbone,
			"route_role": "primary"
		},
		"branches": branches
	}

	result["evaluation"] = evaluate(result)

	return result


# ================================================================
# Evaluation
# ================================================================

static func evaluate(topology: Dictionary) -> Dictionary:
	var nodes: Array = topology.get("nodes", [])
	var edges: Array = topology.get("edges", [])
	var backbone: Array = topology.get(
		"backbone",
		{}
	).get("space_ids", [])

	var issues: Array[String] = []
	var node_ids: Dictionary = {}
	var adjacency: Dictionary = {}
	var edge_keys: Dictionary = {}

	for node in nodes:
		var id := str(node.get("id", ""))

		if id.is_empty() or node_ids.has(id):
			issues.append("Missing or duplicate node ID: " + id)
			continue

		node_ids[id] = true
		adjacency[id] = []

	for edge in edges:
		var a := str(edge.get("from", ""))
		var b := str(edge.get("to", ""))

		if not node_ids.has(a) or not node_ids.has(b) or a == b:
			issues.append("Invalid edge: %s -> %s" % [a, b])
			continue

		var key := _edge_key(a, b)

		if edge_keys.has(key):
			issues.append("Duplicate edge: %s -> %s" % [a, b])
			continue

		edge_keys[key] = true
		adjacency[a].append(b)
		adjacency[b].append(a)

	# Backbone continuity.

	var backbone_valid := backbone.size() >= 2

	for id in backbone:
		if not node_ids.has(str(id)):
			backbone_valid = false

	for i in range(backbone.size() - 1):
		var key := _edge_key(
			str(backbone[i]),
			str(backbone[i + 1])
		)

		if not edge_keys.has(key):
			backbone_valid = false
			issues.append(
				"Broken backbone between %s and %s" % [
					backbone[i],
					backbone[i + 1]
				]
			)

	# Connectivity.

	var reachable: Dictionary = {}

	if not backbone.is_empty():
		var start_id := str(backbone[0])

		if node_ids.has(start_id):
			reachable = _flood_fill(start_id, adjacency)

	var connected_count := reachable.size()

	if connected_count != nodes.size():
		issues.append(
			"Disconnected graph: %d / %d" % [
				connected_count,
				nodes.size()
			]
		)

	# Cycle rank:
	# E - V + C
	# For a connected graph, C = 1.

	var component_count := _count_components(
		node_ids,
		adjacency
	)

	var cycle_rank := maxi(
		0,
		edges.size() - nodes.size() + component_count
	)

	# Bridges:
	# An edge is a bridge if removing it disconnects
	# its endpoints.

	var bridge_count := 0

	for edge in edges:
		if not _reachable_without_edge(
			str(edge.from),
			str(edge.to),
			adjacency
		):
			bridge_count += 1

	var branch_count := (
		topology.get("branches", []) as Array
	).size()

	if branch_count < MIN_BRANCHES:
		issues.append("Insufficient number of branches")

	if cycle_rank < 1:
		issues.append("No alternative route exists")

	return {
		"valid": (
			issues.is_empty()
			and backbone_valid
			and connected_count == nodes.size()
		),
		"node_count": nodes.size(),
		"edge_count": edges.size(),
		"connected_count": connected_count,
		"component_count": component_count,
		"backbone_valid": backbone_valid,
		"branch_count": branch_count,
		"cycle_rank": cycle_rank,
		"bridge_count": bridge_count,
		"issues": issues
	}


# ================================================================
# Graph utilities
# ================================================================

static func _flood_fill(
	start_id: String,
	adjacency: Dictionary
) -> Dictionary:
	var visited := {start_id: true}
	var queue: Array[String] = [start_id]

	while not queue.is_empty():
		var current := queue.pop_front()

		for neighbor in adjacency.get(current, []):
			if not visited.has(neighbor):
				visited[neighbor] = true
				queue.append(neighbor)

	return visited


static func _count_components(
	node_ids: Dictionary,
	adjacency: Dictionary
) -> int:
	var visited: Dictionary = {}
	var count := 0

	for id in node_ids:
		if visited.has(id):
			continue

		count += 1
		var component := _flood_fill(str(id), adjacency)

		for member in component:
			visited[member] = true

	return count


static func _reachable_without_edge(
	start_id: String,
	target_id: String,
	adjacency: Dictionary
) -> bool:
	var visited := {start_id: true}
	var queue: Array[String] = [start_id]

	while not queue.is_empty():
		var current := queue.pop_front()

		for neighbor in adjacency.get(current, []):
			var is_removed_edge := (
				(current == start_id and neighbor == target_id)
				or
				(current == target_id and neighbor == start_id)
			)

			if is_removed_edge:
				continue

			if not visited.has(neighbor):
				visited[neighbor] = true
				queue.append(neighbor)

	return visited.has(target_id)


static func _add_edge(
	edges: Array[Dictionary],
	keys: Dictionary,
	from_id: String,
	to_id: String,
	role: String
) -> void:
	var key := _edge_key(from_id, to_id)

	if from_id == to_id or keys.has(key):
		return

	keys[key] = true

	edges.append({
		"from": from_id,
		"to": to_id,
		"role": role
	})


static func _edge_key(a: String, b: String) -> String:
	if a < b:
		return a + "|" + b

	return b + "|" + a


static func _shuffle(values: Array, rng: RandomNumberGenerator) -> void:
	for i in range(values.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var temp = values[i]
		values[i] = values[j]
		values[j] = temp
