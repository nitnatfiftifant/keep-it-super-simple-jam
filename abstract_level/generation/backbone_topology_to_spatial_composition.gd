extends RefCounted
class_name BackboneTopologyToSpatialComposition

## Converts BackboneTopology into an abstract 2D composition.
## Source node.position is intentionally ignored. Placement is derived from
## backbone order and branch route membership, not the topology preview layout.

const SpatialCompositionModelScript = preload(
	"res://abstract_level/model/spatial_composition_model.gd"
)

const SPINE_STEP := 18.0
const BRANCH_STEP := 13.0
const BACKBONE_RADIUS := Vector2(4.4, 3.5)
const BRANCH_RADIUS := Vector2(3.9, 3.1)
const POLYGON_FACTORS := [1.0, 0.96, 1.07, 0.94, 1.04, 0.97, 1.06, 0.95]
const EPSILON := 0.00001


static func convert(topology: Dictionary) -> SpatialCompositionModel:
	var model: SpatialCompositionModel = SpatialCompositionModelScript.new()
	var topology_id := str(topology.get("topology_id", "topology_unknown"))
	model.composition_id = "spatial_%s" % topology_id
	model.source_topology_id = topology_id

	var nodes_value: Variant = topology.get("nodes", [])
	var edges_value: Variant = topology.get("edges", [])
	var backbone_value: Variant = topology.get("backbone", {})
	var branches_value: Variant = topology.get("branches", [])

	if typeof(nodes_value) != TYPE_ARRAY or nodes_value.is_empty():
		_add_source_issue(model, "TOPOLOGY_NODES_MISSING", "Исходная топология не содержит узлов.")
		return model
	if typeof(edges_value) != TYPE_ARRAY:
		_add_source_issue(model, "TOPOLOGY_EDGES_INVALID", "Поле edges должно быть массивом.")
		return model
	if typeof(backbone_value) != TYPE_DICTIONARY:
		_add_source_issue(model, "TOPOLOGY_BACKBONE_INVALID", "Поле backbone должно быть объектом.")
		return model
	if typeof(branches_value) != TYPE_ARRAY:
		_add_source_issue(model, "TOPOLOGY_BRANCHES_INVALID", "Поле branches должно быть массивом.")
		return model

	var backbone: Array = backbone_value.get("space_ids", [])
	if backbone.is_empty():
		_add_source_issue(model, "TOPOLOGY_BACKBONE_EMPTY", "Backbone не содержит space_ids.")
		return model

	var rng := RandomNumberGenerator.new()
	rng.seed = int(topology.get("seed", 0))

	var node_by_id: Dictionary = {}
	for node_value: Variant in nodes_value:
		if typeof(node_value) != TYPE_DICTIONARY:
			_add_source_issue(model, "TOPOLOGY_NODE_INVALID", "Топология содержит некорректную запись узла.")
			continue
		var node: Dictionary = node_value
		var node_id := str(node.get("id", "")).strip_edges()
		if node_id.is_empty() or node_by_id.has(node_id):
			_add_source_issue(model, "TOPOLOGY_NODE_ID_INVALID", "Обнаружен пустой или повторяющийся ID узла: %s." % node_id)
			continue
		node_by_id[node_id] = node

	var centers: Dictionary = {}
	var backbone_index: Dictionary = {}
	for index in range(backbone.size()):
		var node_id := str(backbone[index])
		if not node_by_id.has(node_id):
			_add_source_issue(model, "TOPOLOGY_BACKBONE_NODE_UNKNOWN", "Backbone ссылается на отсутствующий узел %s." % node_id)
			continue
		backbone_index[node_id] = index
		centers[node_id] = Vector2(
			float(index) * SPINE_STEP,
			rng.randf_range(-1.0, 1.0)
		)

	# Branch placement uses ordered branch membership and anchor references.
	# The source nodes' schematic position field is never read.
	for branch_index in range(branches_value.size()):
		var branch_value: Variant = branches_value[branch_index]
		if typeof(branch_value) != TYPE_DICTIONARY:
			_add_source_issue(model, "TOPOLOGY_BRANCH_INVALID", "Топология содержит некорректную запись ветви.")
			continue
		var branch: Dictionary = branch_value
		var space_ids_value: Variant = branch.get("space_ids", [])
		if typeof(space_ids_value) != TYPE_ARRAY or space_ids_value.size() < 2:
			_add_source_issue(model, "TOPOLOGY_BRANCH_SPACES_INVALID", "Ветвь %s должна содержать anchor и хотя бы один узел." % str(branch.get("id", branch_index)))
			continue
		var anchor_id := str(branch.get("anchor_space_id", space_ids_value[0]))
		if not centers.has(anchor_id):
			_add_source_issue(model, "TOPOLOGY_BRANCH_ANCHOR_UNKNOWN", "Ветвь ссылается на неизвестный anchor %s." % anchor_id)
			continue

		var centered_index := float(branch_index) - float(branches_value.size() - 1) * 0.5
		var horizontal_bias := clampf(centered_index * 0.42, -1.15, 1.15)
		var vertical_side := -1.0 if branch_index % 2 == 0 else 1.0
		var direction := Vector2(horizontal_bias, vertical_side).normalized()
		var anchor_center: Vector2 = centers[anchor_id]
		for depth in range(1, space_ids_value.size()):
			var node_id := str(space_ids_value[depth])
			if not node_by_id.has(node_id):
				_add_source_issue(model, "TOPOLOGY_BRANCH_NODE_UNKNOWN", "Ветвь ссылается на неизвестный узел %s." % node_id)
				continue
			if centers.has(node_id):
				_add_source_issue(model, "TOPOLOGY_NODE_ASSIGNED_TWICE", "Узел %s размещён более одного раза." % node_id)
				continue
			centers[node_id] = anchor_center + direction * BRANCH_STEP * float(depth)

	# A malformed or extended topology may contain nodes outside its declared
	# backbone/branches. Keep them visible and report the fallback placement.
	var unassigned_index := 0
	for node_id_value: Variant in node_by_id.keys():
		var node_id := str(node_id_value)
		if centers.has(node_id):
			continue
		_add_source_issue(model, "TOPOLOGY_NODE_UNASSIGNED", "Узел %s не входит в backbone или branches; применено резервное размещение." % node_id)
		centers[node_id] = Vector2(
			float(backbone.size()) * SPINE_STEP + 12.0,
			float(unassigned_index) * BRANCH_STEP
		)
		unassigned_index += 1

	# Create irregular region polygons around the derived centers.
	var region_polygons: Dictionary = {}
	var ordered_node_ids: Array[String] = []
	for node_value: Variant in nodes_value:
		if typeof(node_value) != TYPE_DICTIONARY:
			continue
		var node_id := str(node_value.get("id", ""))
		if node_by_id.has(node_id) and centers.has(node_id) and not ordered_node_ids.has(node_id):
			ordered_node_ids.append(node_id)

	for node_id in ordered_node_ids:
		var node: Dictionary = node_by_id[node_id]
		var center: Vector2 = centers[node_id]
		var is_backbone := backbone_index.has(node_id)
		var radius: Vector2 = BACKBONE_RADIUS if is_backbone else BRANCH_RADIUS
		var polygon := _make_polygon(center, radius, rng.randf_range(-0.12, 0.12))
		var region_id := _region_id(node_id)
		region_polygons[node_id] = polygon
		model.regions[region_id] = {
			"id": region_id,
			"source_node_id": node_id,
			"source_kind": str(node.get("kind", "unknown")),
			"source_role": str(node.get("role", "")),
			"region_type": "backbone_region" if is_backbone else "branch_region",
			"center": _point_array(center),
			"polygon": _polygon_array(polygon),
			"semantic_tags": _semantic_tags(node)
		}

	var edge_index := 0
	var used_edge_keys: Dictionary = {}
	for edge_value: Variant in edges_value:
		if typeof(edge_value) != TYPE_DICTIONARY:
			_add_source_issue(model, "TOPOLOGY_EDGE_INVALID", "Топология содержит некорректную запись ребра.")
			continue
		var edge: Dictionary = edge_value
		var from_node_id := str(edge.get("from", ""))
		var to_node_id := str(edge.get("to", ""))
		if from_node_id == to_node_id or not centers.has(from_node_id) or not centers.has(to_node_id):
			_add_source_issue(model, "TOPOLOGY_EDGE_ENDPOINT_INVALID", "Ребро %s -> %s имеет неизвестные или одинаковые концы." % [from_node_id, to_node_id])
			continue
		var edge_key := _edge_key(from_node_id, to_node_id)
		if used_edge_keys.has(edge_key):
			_add_source_issue(model, "TOPOLOGY_EDGE_DUPLICATE", "Повторяется ребро %s -> %s." % [from_node_id, to_node_id])
			continue
		used_edge_keys[edge_key] = true

		var edge_role := str(edge.get("role", "connection"))
		var from_region_id := _region_id(from_node_id)
		var to_region_id := _region_id(to_node_id)
		var from_center: Vector2 = centers[from_node_id]
		var to_center: Vector2 = centers[to_node_id]
		var direction := (to_center - from_center).normalized()
		if direction.length() <= EPSILON:
			_add_source_issue(model, "TOPOLOGY_EDGE_ZERO_LENGTH", "Узлы %s и %s получили одинаковые координаты." % [from_node_id, to_node_id])
			continue

		var from_polygon: Array = region_polygons[from_node_id]
		var to_polygon: Array = region_polygons[to_node_id]
		var from_position := _ray_polygon_intersection(from_center, direction, from_polygon)
		var to_position := _ray_polygon_intersection(to_center, -direction, to_polygon)
		var connector_id := "connector_%03d" % edge_index
		var from_port_id := "port_%03d_from" % edge_index
		var to_port_id := "port_%03d_to" % edge_index
		var width := _edge_width(edge_role)

		model.ports[from_port_id] = {
			"id": from_port_id,
			"region_id": from_region_id,
			"position": _point_array(from_position),
			"normal": _point_array(direction),
			"width": width,
			"source_edge_id": connector_id
		}
		model.ports[to_port_id] = {
			"id": to_port_id,
			"region_id": to_region_id,
			"position": _point_array(to_position),
			"normal": _point_array(-direction),
			"width": width,
			"source_edge_id": connector_id
		}

		var path := _connector_path(from_position, to_position, edge_role, edge_index)
		model.connectors[connector_id] = {
			"id": connector_id,
			"from_port_id": from_port_id,
			"to_port_id": to_port_id,
			"path": _polygon_array(path),
			"kind": _connector_kind(edge_role),
			"source_role": edge_role,
			"source_from_node_id": from_node_id,
			"source_to_node_id": to_node_id,
			"width": width
		}
		edge_index += 1

	var start_node_id := str(backbone[0])
	if node_by_id.has(start_node_id):
		model.start_region_id = _region_id(start_node_id)

	# Preserve the topology's semantic information without coupling it to
	# the physical shape or to the source graph's preview coordinates.
	var route_values: Dictionary = {}
	var role_values: Dictionary = {}
	for node_id in ordered_node_ids:
		var node: Dictionary = node_by_id[node_id]
		var progress := 0.0
		if backbone_index.has(node_id):
			progress = float(backbone_index[node_id]) / maxf(1.0, float(backbone.size() - 1))
		else:
			progress = _nearest_backbone_progress(node_id, branches_value, backbone_index, backbone.size())
		route_values[_region_id(node_id)] = progress
		role_values[_region_id(node_id)] = 1.0 if str(node.get("role", "")) == "optional_area" else 0.0

	model.fields["backbone_progress"] = {
		"id": "backbone_progress",
		"field_type": "topology_progress",
		"range": [0.0, 1.0],
		"values": route_values
	}
	model.fields["optional_branch"] = {
		"id": "optional_branch",
		"field_type": "semantic_category",
		"range": [0.0, 1.0],
		"values": role_values
	}

	for node_id in ordered_node_ids:
		var node: Dictionary = node_by_id[node_id]
		if str(node.get("role", "")) == "landmark":
			model.landmarks["landmark_%s" % node_id] = {
				"id": "landmark_%s" % node_id,
				"region_id": _region_id(node_id),
				"position": _point_array(centers[node_id]),
				"kind": "topology_landmark",
				"source_node_id": node_id
			}

	var all_region_ids: Array[String] = []
	for node_id in ordered_node_ids:
		all_region_ids.append(_region_id(node_id))
	model.constraints["preserve_topology_connectivity"] = {
		"id": "preserve_topology_connectivity",
		"kind": "preserve_connectivity",
		"region_ids": all_region_ids,
		"source_topology_id": topology_id
	}

	return model


static func _make_polygon(center: Vector2, radius: Vector2, rotation: float) -> Array[Vector2]:
	var polygon: Array[Vector2] = []
	for index in range(POLYGON_FACTORS.size()):
		var angle := rotation + TAU * float(index) / float(POLYGON_FACTORS.size())
		var factor := float(POLYGON_FACTORS[index])
		polygon.append(center + Vector2(cos(angle) * radius.x, sin(angle) * radius.y) * factor)
	return polygon


static func _ray_polygon_intersection(origin: Vector2, direction: Vector2, polygon: Array) -> Vector2:
	var best_t := INF
	var result := origin + direction * 4.0
	for index in range(polygon.size()):
		var a: Vector2 = polygon[index]
		var b: Vector2 = polygon[(index + 1) % polygon.size()]
		var segment := b - a
		var denominator := _cross(direction, segment)
		if absf(denominator) <= EPSILON:
			continue
		var offset := a - origin
		var t := _cross(offset, segment) / denominator
		var u := _cross(offset, direction) / denominator
		if t >= -EPSILON and u >= -EPSILON and u <= 1.0 + EPSILON and t < best_t:
			best_t = t
			result = origin + direction * t
	return result


static func _connector_path(start: Vector2, finish: Vector2, role: String, edge_index: int) -> Array[Vector2]:
	var path: Array[Vector2] = [start]
	if role == "loopback":
		var direction := (finish - start).normalized()
		var perpendicular := Vector2(-direction.y, direction.x)
		var side := -1.0 if edge_index % 2 == 0 else 1.0
		var bend := minf(7.0, start.distance_to(finish) * 0.16) * side
		path.append((start + finish) * 0.5 + perpendicular * bend)
	path.append(finish)
	return path


static func _nearest_backbone_progress(node_id: String, branches: Array, backbone_index: Dictionary, backbone_size: int) -> float:
	for branch_value: Variant in branches:
		if typeof(branch_value) != TYPE_DICTIONARY:
			continue
		var branch: Dictionary = branch_value
		var ids: Variant = branch.get("space_ids", [])
		if typeof(ids) != TYPE_ARRAY or not ids.has(node_id):
			continue
		var anchor_id := str(branch.get("anchor_space_id", ids[0] if not ids.is_empty() else ""))
		if backbone_index.has(anchor_id):
			return float(backbone_index[anchor_id]) / maxf(1.0, float(backbone_size - 1))
	return 0.0


static func _semantic_tags(node: Dictionary) -> Array[String]:
	var tags: Array[String] = []
	var kind := str(node.get("kind", ""))
	var role := str(node.get("role", ""))
	if not kind.is_empty():
		tags.append(kind)
	if not role.is_empty():
		tags.append(role)
	return tags


static func _edge_width(role: String) -> float:
	match role:
		"primary": return 3.0
		"loopback": return 2.6
		_: return 2.2


static func _connector_kind(role: String) -> String:
	match role:
		"primary": return "primary_route"
		"loopback": return "loopback_route"
		"secondary": return "branch_route"
		_: return "connection"


static func _region_id(node_id: String) -> String:
	return "region_%s" % node_id


static func _edge_key(a: String, b: String) -> String:
	return a + "|" + b if a < b else b + "|" + a


static func _cross(a: Vector2, b: Vector2) -> float:
	return a.x * b.y - a.y * b.x


static func _point_array(point: Vector2) -> Array[float]:
	return [point.x, point.y]


static func _polygon_array(points: Array) -> Array:
	var result: Array = []
	for point_value: Variant in points:
		var point: Vector2 = point_value
		result.append([point.x, point.y])
	return result


static func _add_source_issue(model: SpatialCompositionModel, code: String, message: String) -> void:
	model.source_issues.append({
		"severity": "ERROR",
		"code": code,
		"message": message,
		"entity_ids": []
	})
