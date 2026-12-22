extends RefCounted
class_name SpatialCompositionLayoutRefiner

## Deterministic post-process for SpatialCompositionModel.
## Separates overlapping regions while preserving the original graph and
## approximate backbone/branch structure, then routes connectors around
## unrelated regions on a coarse orthogonal visibility grid.

const EPSILON := 0.0001
const ITERATIONS := 140
const REGION_GAP := 1.2
const GRID_STEP := 2.0
const ROUTE_CLEARANCE := 1.0
const MAX_GRID_CELLS := 12000
const POLYGON_FACTORS := [1.0, 0.96, 1.07, 0.94, 1.04, 0.97, 1.06, 0.95]


static func refine(model: SpatialCompositionModel, topology: Dictionary) -> Dictionary:
	if model == null or model.regions.is_empty():
		return {"moved_regions": 0, "remaining_overlaps": -1, "routed_connectors": 0, "failed_routes": 0}

	var original_centers: Dictionary = {}
	var centers: Dictionary = {}
	var radii: Dictionary = {}
	for region_id_value: Variant in model.regions.keys():
		var region_id := str(region_id_value)
		var region: Dictionary = model.regions[region_id]
		var center := _read_point(region.get("center", [0.0, 0.0]))
		original_centers[region_id] = center
		centers[region_id] = center
		radii[region_id] = _region_collision_radius(region)

	var edges := _region_edges(model)
	var moved := _relax_centers(centers, original_centers, radii, edges)
	_rebuild_region_geometry(model, centers)
	_rebuild_ports_and_routes(model, centers)

	var overlap_count := _count_overlaps(model)
	var routed := 0
	var failed := 0
	for connector_id_value: Variant in model.connectors.keys():
		var connector_id := str(connector_id_value)
		var connector: Dictionary = model.connectors[connector_id]
		var from_port: Dictionary = model.ports.get(str(connector.get("from_port_id", "")), {})
		var to_port: Dictionary = model.ports.get(str(connector.get("to_port_id", "")), {})
		if from_port.is_empty() or to_port.is_empty():
			failed += 1
			continue
		var start := _read_point(from_port.get("position", [0.0, 0.0]))
		var finish := _read_point(to_port.get("position", [0.0, 0.0]))
		var from_region_id := str(from_port.get("region_id", ""))
		var to_region_id := str(to_port.get("region_id", ""))
		var path := _route_connector(start, finish, model, from_region_id, to_region_id, float(connector.get("width", 2.0)))
		if path.size() >= 2:
			connector["path"] = _points_to_arrays(path)
			model.connectors[connector_id] = connector
			routed += 1
		else:
			failed += 1

	return {
		"moved_regions": moved,
		"remaining_overlaps": overlap_count,
		"routed_connectors": routed,
		"failed_routes": failed
	}


static func _relax_centers(centers: Dictionary, original: Dictionary, radii: Dictionary, edges: Array) -> int:
	var ids: Array = centers.keys()
	var moved_ids: Dictionary = {}
	var edge_pairs: Array = []
	for edge_value: Variant in edges:
		if typeof(edge_value) == TYPE_ARRAY and edge_value.size() == 3:
			edge_pairs.append(edge_value)

	for iteration in range(ITERATIONS):
		var forces: Dictionary = {}
		for id_value: Variant in ids:
			forces[str(id_value)] = Vector2.ZERO

		# Pairwise separation. Regions are conservatively represented by circles
		# whose radii enclose their irregular polygons.
		for i in range(ids.size()):
			var a_id := str(ids[i])
			for j in range(i + 1, ids.size()):
				var b_id := str(ids[j])
				var delta: Vector2 = centers[b_id] - centers[a_id]
				var distance := delta.length()
				var required := float(radii[a_id]) + float(radii[b_id]) + REGION_GAP
				if distance >= required:
					continue
				var direction := delta / distance if distance > EPSILON else _stable_direction(a_id, b_id)
				var push := (required - distance) * 0.52
				var force_a: Vector2 = forces[a_id]
				var force_b: Vector2 = forces[b_id]
				forces[a_id] = force_a - direction * push
				forces[b_id] = force_b + direction * push

		# Keep connected spaces near their original edge length. This is a soft
		# spring, not a coordinate lock, so detours remain possible.
		for edge_value: Variant in edge_pairs:
			var a_id := str(edge_value[0])
			var b_id := str(edge_value[1])
			if not centers.has(a_id) or not centers.has(b_id):
				continue
			var delta: Vector2 = centers[b_id] - centers[a_id]
			var distance := delta.length()
			if distance <= EPSILON:
				continue
			var target := float(edge_value[2])
			var spring := clampf((distance - target) * 0.035, -0.22, 0.22)
			var force := delta.normalized() * spring
			var force_a: Vector2 = forces[a_id]
			var force_b: Vector2 = forces[b_id]
			forces[a_id] = force_a + force
			forces[b_id] = force_b - force

		# Mild positional tether prevents the whole layout from drifting while
		# allowing local rearrangement around collisions.
		for id_value: Variant in ids:
			var id := str(id_value)
			var original_center: Vector2 = original[id]
			var current_center: Vector2 = centers[id]
			var tether: Vector2 = (original_center - current_center) * 0.012
			var current_force: Vector2 = forces[id]
			forces[id] = current_force + tether

		var max_move := 0.0
		for id_value: Variant in ids:
			var id := str(id_value)
			var force: Vector2 = forces[id]
			var step := force.limit_length(1.35)
			if step.length() > 0.02:
				var current_center: Vector2 = centers[id]
				centers[id] = current_center + step
				moved_ids[id] = true
				max_move = maxf(max_move, step.length())
		if max_move < 0.025:
			break
	return moved_ids.size()


static func _region_edges(model: SpatialCompositionModel) -> Array:
	var result: Array = []
	for connector_value: Variant in model.connectors.values():
		if typeof(connector_value) != TYPE_DICTIONARY:
			continue
		var connector: Dictionary = connector_value
		var from_port: Dictionary = model.ports.get(str(connector.get("from_port_id", "")), {})
		var to_port: Dictionary = model.ports.get(str(connector.get("to_port_id", "")), {})
		if from_port.is_empty() or to_port.is_empty():
			continue
		var a_id := _region_for_port(from_port)
		var b_id := _region_for_port(to_port)
		if a_id == "" or b_id == "":
			continue
		var a: Vector2 = _read_point(model.regions[a_id].get("center", [0.0, 0.0]))
		var b: Vector2 = _read_point(model.regions[b_id].get("center", [0.0, 0.0]))
		result.append([a_id, b_id, a.distance_to(b)])
	return result


static func _region_for_port(port: Dictionary) -> String:
	return str(port.get("region_id", ""))


static func _rebuild_region_geometry(model: SpatialCompositionModel, centers: Dictionary) -> void:
	for region_id_value: Variant in model.regions.keys():
		var region_id := str(region_id_value)
		var region: Dictionary = model.regions[region_id]
		var center: Vector2 = centers[region_id]
		var old_polygon: Array = region.get("polygon", [])
		var radius := _region_size(region)
		var polygon: Array = []
		var rotation := 0.0
		if old_polygon.size() >= 2:
			var first := _read_point(old_polygon[0]) - _read_point(region.get("center", [0.0, 0.0]))
			rotation = first.angle()
		for index in range(POLYGON_FACTORS.size()):
			var angle := rotation + TAU * float(index) / float(POLYGON_FACTORS.size())
			var factor := float(POLYGON_FACTORS[index])
			polygon.append([center.x + cos(angle) * radius.x * factor, center.y + sin(angle) * radius.y * factor])
		region["center"] = [center.x, center.y]
		region["polygon"] = polygon
		model.regions[region_id] = region


static func _rebuild_ports_and_routes(model: SpatialCompositionModel, centers: Dictionary) -> void:
	for port_id_value: Variant in model.ports.keys():
		var port_id := str(port_id_value)
		var port: Dictionary = model.ports[port_id]
		var region_id := str(port.get("region_id", ""))
		if not model.regions.has(region_id):
			continue
		var connector_id := str(port.get("source_edge_id", ""))
		var connector: Dictionary = model.connectors.get(connector_id, {})
		var is_from := str(connector.get("from_port_id", "")) == port_id
		var other_port_id := str(connector.get("to_port_id", "") if is_from else connector.get("from_port_id", ""))
		var other_port: Dictionary = model.ports.get(other_port_id, {})
		if other_port.is_empty():
			continue
		var other_region_id := str(other_port.get("region_id", ""))
		if not centers.has(other_region_id):
			continue
		var other_center: Vector2 = centers[other_region_id]
		var region_center: Vector2 = centers[region_id]
		var direction: Vector2 = (other_center - region_center).normalized()
		var center: Vector2 = centers[region_id]
		var polygon: Array = model.regions[region_id].get("polygon", [])
		var boundary := _ray_polygon_intersection(center, direction, polygon)
		port["position"] = [boundary.x, boundary.y]
		port["normal"] = [direction.x, direction.y]
		model.ports[port_id] = port


static func _route_connector(start: Vector2, finish: Vector2, model: SpatialCompositionModel, from_region_id: String, to_region_id: String, width: float) -> Array[Vector2]:
	var obstacles: Array = []
	for region_id_value: Variant in model.regions.keys():
		var region_id := str(region_id_value)
		if region_id == from_region_id or region_id == to_region_id:
			continue
		obstacles.append(model.regions[region_id].get("polygon", []))

	if _segment_clear(start, finish, obstacles, ROUTE_CLEARANCE + width * 0.25):
		return [start, finish]

	var all_points: Array[Vector2] = [start, finish]
	var bounds := Rect2(start, Vector2.ZERO).expand(finish)
	for polygon_value: Variant in obstacles:
		for point_value: Variant in polygon_value:
			bounds = bounds.expand(_read_point(point_value))
	bounds = bounds.grow(12.0)
	var min_x := floori(bounds.position.x / GRID_STEP)
	var min_y := floori(bounds.position.y / GRID_STEP)
	var max_x := ceili(bounds.end.x / GRID_STEP)
	var max_y := ceili(bounds.end.y / GRID_STEP)
	var width_cells := max_x - min_x + 1
	var height_cells := max_y - min_y + 1
	if width_cells <= 0 or height_cells <= 0 or width_cells * height_cells > MAX_GRID_CELLS:
		return []

	var start_cell := Vector2i(roundi(start.x / GRID_STEP), roundi(start.y / GRID_STEP))
	var goal_cell := Vector2i(roundi(finish.x / GRID_STEP), roundi(finish.y / GRID_STEP))
	# Binary min-heap. The previous implementation scanned the entire OPEN
	# array on every expansion, making A* approach quadratic time on large
	# search areas. Duplicate heap entries are cheap; stale entries are skipped.
	var open_heap: Array = []
	var came_from: Dictionary = {}
	var g_score: Dictionary = {start_cell: 0.0}
	var closed: Dictionary = {}
	var directions := [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]
	var clearance := ROUTE_CLEARANCE + width * 0.25
	var iterations := 0
	_heap_push(open_heap, [_manhattan(start_cell, goal_cell), start_cell, 0.0])
	while not open_heap.is_empty() and iterations < MAX_GRID_CELLS:
		var entry: Array = _heap_pop(open_heap)
		var current: Vector2i = entry[1]
		var queued_g := float(entry[2])
		if closed.has(current) or queued_g > float(g_score.get(current, INF)) + EPSILON:
			continue
		iterations += 1
		if current == goal_cell:
			var cells: Array[Vector2i] = [current]
			while came_from.has(cells.back()):
				cells.append(came_from[cells.back()])
			cells.reverse()
			var result: Array[Vector2] = [start]
			for cell in cells:
				var point := Vector2(float(cell.x) * GRID_STEP, float(cell.y) * GRID_STEP)
				if result.back().distance_to(point) > 0.1:
					result.append(point)
			if result.back().distance_to(finish) > 0.1:
				result.append(finish)
			return _simplify_path(result)
		closed[current] = true
		var current_point := Vector2(float(current.x) * GRID_STEP, float(current.y) * GRID_STEP)
		for direction: Vector2i in directions:
			var next := current + direction
			if next.x < min_x or next.x > max_x or next.y < min_y or next.y > max_y or closed.has(next):
				continue
			var next_point := Vector2(float(next.x) * GRID_STEP, float(next.y) * GRID_STEP)
			if not _segment_clear(current_point, next_point, obstacles, clearance):
				continue
			var tentative := queued_g + GRID_STEP
			if tentative >= float(g_score.get(next, INF)) - EPSILON:
				continue
			came_from[next] = current
			g_score[next] = tentative
			var heuristic := _manhattan(next, goal_cell)
			_heap_push(open_heap, [tentative / GRID_STEP + heuristic, next, tentative])
	return []


static func _manhattan(a: Vector2i, b: Vector2i) -> float:
	return float(absi(a.x - b.x) + absi(a.y - b.y))


static func _heap_push(heap: Array, entry: Array) -> void:
	heap.append(entry)
	var index := heap.size() - 1
	while index > 0:
		var parent := (index - 1) / 2
		if float(heap[parent][0]) <= float(heap[index][0]):
			break
		var temporary: Variant = heap[parent]
		heap[parent] = heap[index]
		heap[index] = temporary
		index = parent


static func _heap_pop(heap: Array) -> Array:
	var result: Array = heap[0]
	var last: Variant = heap.pop_back()
	if heap.is_empty():
		return result
	heap[0] = last
	var index := 0
	while true:
		var left := index * 2 + 1
		var right := left + 1
		var smallest := index
		if left < heap.size() and float(heap[left][0]) < float(heap[smallest][0]):
			smallest = left
		if right < heap.size() and float(heap[right][0]) < float(heap[smallest][0]):
			smallest = right
		if smallest == index:
			break
		var temporary: Variant = heap[index]
		heap[index] = heap[smallest]
		heap[smallest] = temporary
		index = smallest
	return result


static func _segment_clear(a: Vector2, b: Vector2, obstacles: Array, clearance: float) -> bool:
	for polygon_value: Variant in obstacles:
		if typeof(polygon_value) != TYPE_ARRAY or polygon_value.size() < 3:
			continue
		var polygon: Array = polygon_value
		if Geometry2D.is_point_in_polygon((a + b) * 0.5, _to_vector_array(polygon)):
			return false
		for index in range(polygon.size()):
			var p := _read_point(polygon[index])
			var q := _read_point(polygon[(index + 1) % polygon.size()])
			if Geometry2D.segment_intersects_segment(a, b, p, q) != null:
				return false
			if _segment_distance(a, b, p, q) < clearance:
				return false
	return true


static func _segment_distance(a: Vector2, b: Vector2, c: Vector2, d: Vector2) -> float:
	return minf(minf(_point_segment_distance(a, c, d), _point_segment_distance(b, c, d)), minf(_point_segment_distance(c, a, b), _point_segment_distance(d, a, b)))


static func _point_segment_distance(point: Vector2, a: Vector2, b: Vector2) -> float:
	var delta := b - a
	var length_sq := delta.length_squared()
	if length_sq <= EPSILON:
		return point.distance_to(a)
	var t := clampf((point - a).dot(delta) / length_sq, 0.0, 1.0)
	return point.distance_to(a + delta * t)


static func _simplify_path(path: Array[Vector2]) -> Array[Vector2]:
	if path.size() < 3:
		return path
	var result: Array[Vector2] = [path[0]]
	for i in range(1, path.size() - 1):
		var a = result.back()
		var b := path[i]
		var c := path[i + 1]
		if absf((b - a).cross(c - b)) > EPSILON:
			result.append(b)
	result.append(path.back())
	return result


static func _count_overlaps(model: SpatialCompositionModel) -> int:
	var ids: Array = model.regions.keys()
	var count := 0
	for i in range(ids.size()):
		var a: Array = model.regions[str(ids[i])].get("polygon", [])
		for j in range(i + 1, ids.size()):
			var b: Array = model.regions[str(ids[j])].get("polygon", [])
			if _polygons_intersect(a, b):
				count += 1
	return count


static func _polygons_intersect(a: Array, b: Array) -> bool:
	if a.size() < 3 or b.size() < 3:
		return false
	var av := _to_vector_array(a)
	var bv := _to_vector_array(b)
	for i in range(av.size()):
		for j in range(bv.size()):
			if Geometry2D.segment_intersects_segment(av[i], av[(i + 1) % av.size()], bv[j], bv[(j + 1) % bv.size()]) != null:
				return true
	return Geometry2D.is_point_in_polygon(av[0], bv) or Geometry2D.is_point_in_polygon(bv[0], av)


static func _region_size(region: Dictionary) -> Vector2:
	var type := str(region.get("region_type", ""))
	return Vector2(4.4, 3.5) if type == "backbone_region" else Vector2(3.9, 3.1)


static func _region_collision_radius(region: Dictionary) -> float:
	var size := _region_size(region) * 1.07
	return size.length()


static func _ray_polygon_intersection(origin: Vector2, direction: Vector2, polygon: Array) -> Vector2:
	var best_t := INF
	var result := origin + direction * 4.0
	var points := _to_vector_array(polygon)
	for index in range(points.size()):
		var a := points[index]
		var b := points[(index + 1) % points.size()]
		var segment := b - a
		var denominator := direction.cross(segment)
		if absf(denominator) <= EPSILON:
			continue
		var offset := a - origin
		var t := offset.cross(segment) / denominator
		var u := offset.cross(direction) / denominator
		if t >= -EPSILON and u >= -EPSILON and u <= 1.0 + EPSILON and t < best_t:
			best_t = t
			result = origin + direction * t
	return result


static func _read_point(value: Variant) -> Vector2:
	if value is Vector2:
		return value
	if typeof(value) == TYPE_ARRAY and value.size() >= 2:
		return Vector2(float(value[0]), float(value[1]))
	return Vector2.ZERO


static func _to_vector_array(points: Array) -> PackedVector2Array:
	var result := PackedVector2Array()
	for point_value: Variant in points:
		result.append(_read_point(point_value))
	return result


static func _points_to_arrays(points: Array[Vector2]) -> Array:
	var result: Array = []
	for point in points:
		result.append([point.x, point.y])
	return result


static func _stable_direction(a: String, b: String) -> Vector2:
	var hash_value := absi((a + "|" + b).hash())
	var angle := float(hash_value % 6283) / 1000.0
	return Vector2(cos(angle), sin(angle))
