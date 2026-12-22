extends RefCounted
class_name SpatialCorridorRouter

const GRID_STEP := 1.0
const WALL_HEIGHT := 3.2
const WALL_THICKNESS := 0.35
const MAX_ASTAR_ITERATIONS := 60000
const STAIR_TYPES := ["stairwell", "stairs", "stair"]
const SIDE_DIRECTIONS := {
	"north": Vector3(0.0, 0.0, -1.0),
	"east": Vector3(1.0, 0.0, 0.0),
	"south": Vector3(0.0, 0.0, 1.0),
	"west": Vector3(-1.0, 0.0, 0.0)
}

static func plan(model: Variant, layout: Dictionary) -> Dictionary:
	var issues: Array = []
	var centers: Dictionary = {}
	var sizes: Dictionary = {}
	var raw_rooms: Variant = layout.get("rooms", [])
	if typeof(raw_rooms) != TYPE_ARRAY or raw_rooms.is_empty():
		return _failure("ROUTES_ROOMS_MISSING", "Для прокладки коридоров нужен непустой массив rooms.")

	for raw: Variant in raw_rooms:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var room: Dictionary = raw
		var id := str(room.get("id", ""))
		var position_value: Variant = room.get("position", [])
		var size_value: Variant = room.get("size", [])
		if id.is_empty() or typeof(position_value) != TYPE_ARRAY or position_value.size() != 3 or typeof(size_value) != TYPE_ARRAY or size_value.size() != 2:
			continue
		centers[id] = Vector3(float(position_value[0]), float(position_value[1]), float(position_value[2]))
		sizes[id] = Vector2(float(size_value[0]), float(size_value[1]))

	var corridor_width := float(layout.get("corridor_width", 2.7))
	if corridor_width < 1.2 or corridor_width > 8.0:
		_add_issue(issues, "CORRIDOR_WIDTH_INVALID", "Ширина коридора должна быть в диапазоне 1.2–8.0 м.")
		return {"ok": false, "issues": issues, "routes": [], "openings": {}}

	var edges := _collect_edges(model)
	var buckets: Dictionary = {}
	for index in range(edges.size()):
		var edge: Dictionary = edges[index]
		var a_id := str(edge["from"])
		var b_id := str(edge["to"])
		if not centers.has(a_id) or not centers.has(b_id):
			_add_issue(issues, "EDGE_ROOM_MISSING", "Для связи %s → %s не найдено пространственное помещение." % [a_id, b_id])
			continue
		var delta: Vector3 = centers[b_id] - centers[a_id]
		if Vector2(delta.x, delta.z).length() < 0.1:
			_add_issue(issues, "EDGE_WITHOUT_HORIZONTAL_DIRECTION", "Связь %s → %s не имеет горизонтального направления для дверного проёма." % [a_id, b_id])
			continue
		var side_a := _side_from_delta(delta)
		var side_b := _opposite(side_a)
		edge["side_a"] = side_a
		edge["side_b"] = side_b
		edges[index] = edge
		_add_bucket(buckets, a_id, side_a, index, true)
		_add_bucket(buckets, b_id, side_b, index, false)

	var openings: Dictionary = {}
	for bucket_key: String in buckets:
		var bucket: Dictionary = buckets[bucket_key]
		var items: Array = bucket["items"]
		items.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return str(edges[int(a["edge_index"])]["key"]) < str(edges[int(b["edge_index"])]["key"])
		)
		var room_id := str(bucket["room_id"])
		var side := str(bucket["side"])
		var size: Vector2 = sizes[room_id]
		var extent := size.x if side == "north" or side == "south" else size.y
		var spacing := 0.0
		if items.size() > 1:
			spacing = minf(corridor_width + 0.45, (extent - corridor_width) / float(items.size() - 1))
		var required := corridor_width * float(items.size()) + 0.45 * float(maxi(items.size() - 1, 0))
		if required > extent + 0.001:
			_add_issue(issues, "PORTS_DO_NOT_FIT", "На стороне %s помещения %s не помещаются %d проходов шириной %.2f м." % [side, room_id, items.size(), corridor_width])
		for i in range(items.size()):
			var offset := (float(i) - (float(items.size()) - 1.0) * 0.5) * spacing
			var item: Dictionary = items[i]
			var edge_index := int(item["edge_index"])
			var edge: Dictionary = edges[edge_index]
			if bool(item["is_from"]):
				edge["from_offset"] = offset
			else:
				edge["to_offset"] = offset
			edges[edge_index] = edge
			if not openings.has(room_id):
				openings[room_id] = {}
			if not openings[room_id].has(side):
				openings[room_id][side] = []
			openings[room_id][side].append(offset)

	var graph_edge_keys: Dictionary = {}
	for edge: Dictionary in edges:
		graph_edge_keys[str(edge.get("key", ""))] = true
	var declared_vertical := _declared_vertical_links(layout, issues, graph_edge_keys)
	var routes: Array = []
	var room_infos: Array = []
	for room_id: String in centers:
		room_infos.append({"id": room_id, "center": centers[room_id], "size": sizes[room_id]})

	for edge: Dictionary in edges:
		var a_id := str(edge["from"])
		var b_id := str(edge["to"])
		if not centers.has(a_id) or not centers.has(b_id):
			continue
		var a: Vector3 = centers[a_id]
		var b: Vector3 = centers[b_id]
		var points := _edge_endpoints(edge, centers, sizes)
		var start: Vector3 = points[0]
		var finish: Vector3 = points[1]
		var key := str(edge["key"])
		var spatial_type := str(edge.get("spatial_type", "")).to_lower()
		if not spatial_type.is_empty() and not STAIR_TYPES.has(spatial_type):
			_add_issue(issues, "SPATIAL_CONNECTION_TYPE_UNSUPPORTED", "Связь %s → %s использует неподдерживаемый тип перехода '%s'." % [a_id, b_id, spatial_type])
			continue
		var vertical_declared := declared_vertical.has(key) or _edge_declares_vertical(edge)
		var y_delta := absf(b.y - a.y)
		var route: Dictionary = {
			"key": key,
			"from": a_id,
			"to": b_id,
			"gate_id": str(edge.get("gate_id", "")),
			"from_side": str(edge["side_a"]),
			"to_side": str(edge["side_b"]),
			"from_offset": float(edge.get("from_offset", 0.0)),
			"to_offset": float(edge.get("to_offset", 0.0))
		}

		if y_delta > 0.01 and not vertical_declared:
			_add_issue(issues, "VERTICAL_CONNECTION_NOT_DECLARED", "У связи %s → %s разные высоты, но она не объявлена лестничным переходом." % [a_id, b_id])
			continue
		if vertical_declared:
			if y_delta <= 0.01:
				_add_issue(issues, "VERTICAL_CONNECTION_LEVEL_MISSING", "Лестничная связь %s → %s объявлена, но помещения находятся на одной высоте." % [a_id, b_id])
				continue
			var clearance := corridor_width * 0.5 + WALL_THICKNESS + 0.25
			var lead := clearance + GRID_STEP
			var outward_a: Vector3 = SIDE_DIRECTIONS[str(edge["side_a"])]
			var outward_b: Vector3 = SIDE_DIRECTIONS[str(edge["side_b"])]
			var outer_a := start + outward_a * lead
			var outer_b := finish + outward_b * lead
			if _portal_approach_blocked(start, outer_a, a_id, room_infos, clearance) or _portal_approach_blocked(finish, outer_b, b_id, room_infos, clearance):
				_add_issue(issues, "STAIR_PORTAL_BLOCKED", "Подход к лестнице %s → %s пересекает соседнее помещение." % [a_id, b_id])
				continue
			var horizontal_path := _find_path(Vector2(outer_a.x, outer_a.z), Vector2(outer_b.x, outer_b.z), room_infos, clearance)
			if horizontal_path.is_empty():
				_add_issue(issues, "STAIR_ROUTE_FAILED", "Не удалось провести лестничный пролёт %s → %s в обход остальных помещений." % [a_id, b_id])
				continue
			var horizontal_points: Array[Vector2] = [Vector2(start.x, start.z), Vector2(outer_a.x, outer_a.z)]
			if not _append_orthogonal_connector(horizontal_points, horizontal_path[0], a_id, b_id, room_infos, clearance):
				_add_issue(issues, "STAIR_ROUTE_CONNECTOR_BLOCKED", "Не удалось ортогонально соединить вход лестницы %s с маршрутом." % a_id)
				continue
			for path_index in range(1, horizontal_path.size()):
				_append_unique_2d(horizontal_points, horizontal_path[path_index])
			if not _append_orthogonal_connector(horizontal_points, Vector2(outer_b.x, outer_b.z), a_id, b_id, room_infos, clearance):
				_add_issue(issues, "STAIR_ROUTE_CONNECTOR_BLOCKED", "Не удалось ортогонально соединить маршрут с выходом лестницы %s." % b_id)
				continue
			_append_unique_2d(horizontal_points, Vector2(finish.x, finish.z))
			horizontal_points = _simplify_path_2d(horizontal_points)
			if _route_polyline_blocked(horizontal_points, a_id, b_id, room_infos, clearance):
				_add_issue(issues, "STAIR_ROUTE_INTERSECTS_ROOM", "Точная траектория лестницы %s → %s пересекает соседнее помещение." % [a_id, b_id])
				continue
			var total_run := _polyline_length(horizontal_points)
			var ramp_run := maxf(6.3, y_delta * 1.8)
			var landing_run := 1.25
			var stair_interval := _find_straight_stair_interval(horizontal_points, ramp_run, landing_run)
			if stair_interval.is_empty():
				_add_issue(issues, "STAIR_STRAIGHT_RUN_MISSING", "Для лестницы %s → %s нужен прямой участок %.1f м и площадки не короче %.1f м с обоих концов. Общая длина пути %.1f м." % [a_id, b_id, ramp_run, landing_run, total_run])
				continue
			var ramp_start_distance := float(stair_interval[0])
			var ramp_end_distance := float(stair_interval[1])
			var lower_path := _slice_path_2d(horizontal_points, 0.0, ramp_start_distance)
			var ramp_path := _slice_path_2d(horizontal_points, ramp_start_distance, ramp_end_distance)
			var upper_path := _slice_path_2d(horizontal_points, ramp_end_distance, total_run)
			var lower_points := _to_3d_flat(lower_path, start.y)
			var upper_points := _to_3d_flat(upper_path, finish.y)
			var stair_points: Array[Vector3] = []
			var ramp_travelled := 0.0
			for i in range(ramp_path.size()):
				if i > 0:
					ramp_travelled += ramp_path[i - 1].distance_to(ramp_path[i])
				var ratio := ramp_travelled / maxf(ramp_run, 0.001)
				stair_points.append(Vector3(ramp_path[i].x, lerpf(start.y, finish.y, ratio), ramp_path[i].y))
			var pieces: Array = []
			if lower_points.size() >= 2:
				pieces.append({"type": "corridor", "points": lower_points})
			if stair_points.size() >= 2:
				pieces.append({"type": "stairwell", "points": stair_points})
			if upper_points.size() >= 2:
				pieces.append({"type": "corridor", "points": upper_points})
			var complete_points: Array[Vector3] = []
			for piece: Dictionary in pieces:
				for point: Vector3 in piece["points"]:
					if complete_points.is_empty() or complete_points[-1].distance_to(point) > 0.02:
						complete_points.append(point)
			route["type"] = "stairwell"
			route["points"] = complete_points
			route["pieces"] = pieces
		else:
			if y_delta > 0.01:
				continue
			var corridor_outward_a: Vector3 = SIDE_DIRECTIONS[str(edge["side_a"])]
			var corridor_outward_b: Vector3 = SIDE_DIRECTIONS[str(edge["side_b"])]
			var corridor_clearance := corridor_width * 0.5 + WALL_THICKNESS + 0.25
			var corridor_lead := corridor_clearance + GRID_STEP
			var corridor_outer_a := start + corridor_outward_a * corridor_lead
			var corridor_outer_b := finish + corridor_outward_b * corridor_lead
			if _portal_approach_blocked(start, corridor_outer_a, a_id, room_infos, corridor_clearance) or _portal_approach_blocked(finish, corridor_outer_b, b_id, room_infos, corridor_clearance):
				_add_issue(issues, "PORTAL_APPROACH_BLOCKED", "Подход к проходу %s → %s пересекает соседнее помещение." % [a_id, b_id])
				continue
			var path := _find_path(Vector2(corridor_outer_a.x, corridor_outer_a.z), Vector2(corridor_outer_b.x, corridor_outer_b.z), room_infos, corridor_clearance)
			if path.is_empty():
				_add_issue(issues, "CORRIDOR_ROUTE_FAILED", "Не удалось провести коридор %s → %s в обход остальных помещений." % [a_id, b_id])
				continue
			var route_2d: Array[Vector2] = [Vector2(start.x, start.z), Vector2(corridor_outer_a.x, corridor_outer_a.z)]
			if not _append_orthogonal_connector(route_2d, path[0], a_id, b_id, room_infos, corridor_clearance):
				_add_issue(issues, "CORRIDOR_ROUTE_CONNECTOR_BLOCKED", "Не удалось ортогонально соединить вход %s с маршрутом." % a_id)
				continue
			for path_index in range(1, path.size()):
				_append_unique_2d(route_2d, path[path_index])
			if not _append_orthogonal_connector(route_2d, Vector2(corridor_outer_b.x, corridor_outer_b.z), a_id, b_id, room_infos, corridor_clearance):
				_add_issue(issues, "CORRIDOR_ROUTE_CONNECTOR_BLOCKED", "Не удалось ортогонально соединить маршрут с выходом %s." % b_id)
				continue
			_append_unique_2d(route_2d, Vector2(finish.x, finish.z))
			route_2d = _simplify_path_2d(route_2d)
			var full_path: Array[Vector3] = []
			for point: Vector2 in route_2d:
				full_path.append(Vector3(point.x, start.y, point.y))
			full_path = _simplify_path(full_path)
			var validation_path_2d: Array[Vector2] = []
			for point: Vector3 in full_path:
				validation_path_2d.append(Vector2(point.x, point.z))
			if _route_polyline_blocked(validation_path_2d, a_id, b_id, room_infos, corridor_clearance):
				_add_issue(issues, "CORRIDOR_ROUTE_INTERSECTS_ROOM", "Точная траектория коридора %s → %s пересекает соседнее помещение." % [a_id, b_id])
				continue
			route["type"] = "corridor"
			route["points"] = full_path
		routes.append(route)

	return {"ok": issues.is_empty(), "issues": issues, "routes": routes, "openings": openings}

static func _collect_edges(model: Variant) -> Array:
	var result: Array = []
	var seen: Dictionary = {}
	for from_id: String in model.locations:
		var location: Dictionary = model.get_location(from_id)
		for raw: Variant in location.get("connections", []):
			var connection: Dictionary = {}
			if typeof(raw) == TYPE_STRING:
				connection = {"to": str(raw)}
			elif typeof(raw) == TYPE_DICTIONARY:
				connection = raw
			else:
				continue
			var to_id := str(connection.get("to", ""))
			if to_id.is_empty() or not model.locations.has(to_id) or to_id == from_id:
				continue
			var key := _edge_key(from_id, to_id)
			if seen.has(key):
				continue
			seen[key] = true
			var merged: Dictionary = connection.duplicate(true)
			var reverse: Dictionary = model.get_connection(to_id, from_id)
			if not merged.has("gate_id") and not reverse.is_empty():
				merged["gate_id"] = reverse.get("gate_id", "")
			if not merged.has("spatial_type") and not reverse.is_empty():
				merged["spatial_type"] = reverse.get("spatial_type", "")
			if not merged.has("spatial_level_delta") and not reverse.is_empty():
				merged["spatial_level_delta"] = -int(reverse.get("spatial_level_delta", 1))
			merged["from"] = from_id
			merged["to"] = to_id
			merged["key"] = key
			result.append(merged)
	return result

static func _declared_vertical_links(layout: Dictionary, issues: Array, graph_edge_keys: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	var raw_links: Variant = layout.get("vertical_connections", [])
	if typeof(raw_links) != TYPE_ARRAY:
		_add_issue(issues, "VERTICAL_CONNECTIONS_INVALID", "Поле vertical_connections должно быть массивом.")
		return result
	for index in range(raw_links.size()):
		var raw: Variant = raw_links[index]
		if typeof(raw) != TYPE_DICTIONARY:
			_add_issue(issues, "VERTICAL_CONNECTION_INVALID", "vertical_connections[%d] должно быть объектом." % index)
			continue
		var item: Dictionary = raw
		var from_id := str(item.get("from", ""))
		var to_id := str(item.get("to", ""))
		var kind := str(item.get("type", "stairwell")).to_lower()
		if from_id.is_empty() or to_id.is_empty():
			_add_issue(issues, "VERTICAL_CONNECTION_INVALID", "У vertical_connections[%d] отсутствует from или to." % index)
			continue
		if not STAIR_TYPES.has(kind):
			_add_issue(issues, "VERTICAL_CONNECTION_TYPE_UNSUPPORTED", "Тип вертикального перехода '%s' пока не поддерживается." % kind)
			continue
		var key := _edge_key(from_id, to_id)
		if not graph_edge_keys.has(key):
			_add_issue(issues, "VERTICAL_CONNECTION_EDGE_MISSING", "Вертикальный переход %s → %s отсутствует в квестовом графе." % [from_id, to_id])
			continue
		if result.has(key):
			_add_issue(issues, "VERTICAL_CONNECTION_DUPLICATE", "Связь %s → %s объявлена вертикальной несколько раз." % [from_id, to_id])
			continue
		result[key] = true
	return result

static func _edge_declares_vertical(edge: Dictionary) -> bool:
	var kind := str(edge.get("spatial_type", "")).to_lower()
	return STAIR_TYPES.has(kind)

static func _add_bucket(buckets: Dictionary, room_id: String, side: String, edge_index: int, is_from: bool) -> void:
	var key := room_id + "::" + side
	if not buckets.has(key):
		buckets[key] = {"room_id": room_id, "side": side, "items": []}
	buckets[key]["items"].append({"edge_index": edge_index, "is_from": is_from})

static func _edge_endpoints(edge: Dictionary, centers: Dictionary, sizes: Dictionary) -> Array:
	var a_id := str(edge["from"])
	var b_id := str(edge["to"])
	var a: Vector3 = centers[a_id]
	var b: Vector3 = centers[b_id]
	var pa := a
	var pb := b
	var ao := float(edge.get("from_offset", 0.0))
	var bo := float(edge.get("to_offset", 0.0))
	match str(edge["side_a"]):
		"east": pa.x += sizes[a_id].x * 0.5; pa.z += ao
		"west": pa.x -= sizes[a_id].x * 0.5; pa.z += ao
		"north": pa.z -= sizes[a_id].y * 0.5; pa.x += ao
		"south": pa.z += sizes[a_id].y * 0.5; pa.x += ao
	match str(edge["side_b"]):
		"east": pb.x += sizes[b_id].x * 0.5; pb.z += bo
		"west": pb.x -= sizes[b_id].x * 0.5; pb.z += bo
		"north": pb.z -= sizes[b_id].y * 0.5; pb.x += bo
		"south": pb.z += sizes[b_id].y * 0.5; pb.x += bo
	return [pa, pb]

static func _side_from_delta(delta: Vector3) -> String:
	if absf(delta.x) >= absf(delta.z):
		return "east" if delta.x >= 0.0 else "west"
	return "south" if delta.z >= 0.0 else "north"

static func _opposite(side: String) -> String:
	match side:
		"east": return "west"
		"west": return "east"
		"north": return "south"
		_: return "north"

static func _edge_key(a: String, b: String) -> String:
	return a + "|" + b if a < b else b + "|" + a

static func _find_path(start: Vector2, goal: Vector2, room_infos: Array, clearance: float) -> Array[Vector2]:
	var start_cell := _to_cell(start)
	var goal_cell := _to_cell(goal)
	if _cell_blocked(start_cell, room_infos, clearance) or _cell_blocked(goal_cell, room_infos, clearance):
		return []
	var open: Array[Vector2i] = [start_cell]
	var closed: Dictionary = {}
	var came_from: Dictionary = {}
	var g_score: Dictionary = {start_cell: 0}
	var iterations := 0
	while not open.is_empty() and iterations < MAX_ASTAR_ITERATIONS:
		iterations += 1
		open.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
			var fa := int(g_score[a]) + _manhattan(a, goal_cell)
			var fb := int(g_score[b]) + _manhattan(b, goal_cell)
			if fa == fb:
				return _manhattan(a, goal_cell) < _manhattan(b, goal_cell)
			return fa < fb
		)
		var current: Vector2i = open.pop_front()
		if current == goal_cell:
			var cells: Array[Vector2i] = [current]
			while current != start_cell:
				if not came_from.has(current):
					return []
				current = came_from[current]
				cells.append(current)
			cells.reverse()
			var result: Array[Vector2] = []
			for cell: Vector2i in cells:
				result.append(Vector2(float(cell.x) * GRID_STEP, float(cell.y) * GRID_STEP))
			return _simplify_path_2d(result)
		closed[current] = true
		for direction: Vector2i in [Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1)]:
			var next := current + direction
			if closed.has(next) or _cell_blocked(next, room_infos, clearance):
				continue
			var tentative := int(g_score[current]) + 1
			if not g_score.has(next) or tentative < int(g_score[next]):
				came_from[next] = current
				g_score[next] = tentative
				if not open.has(next):
					open.append(next)
	return []

static func _find_straight_stair_interval(points: Array[Vector2], ramp_run: float, landing_run: float) -> Array[float]:
	if points.size() < 2:
		return []
	var total_run := _polyline_length(points)
	var best_interval: Array[float] = []
	var best_segment_length := -1.0
	var travelled := 0.0
	for i in range(points.size() - 1):
		var segment_start := travelled
		var segment_length := points[i].distance_to(points[i + 1])
		var segment_end := segment_start + segment_length
		travelled = segment_end
		if segment_length + 0.001 < ramp_run:
			continue
		var min_start := maxf(segment_start, landing_run)
		var max_start := minf(segment_end - ramp_run, total_run - ramp_run - landing_run)
		if max_start < min_start:
			continue
		var centered_start := segment_start + (segment_length - ramp_run) * 0.5
		var selected_start := clampf(centered_start, min_start, max_start)
		if segment_length > best_segment_length:
			best_segment_length = segment_length
			best_interval = [selected_start, selected_start + ramp_run]
	return best_interval

static func _polyline_length(points: Array[Vector2]) -> float:
	var total := 0.0
	for i in range(points.size() - 1):
		total += points[i].distance_to(points[i + 1])
	return total

static func _slice_path_2d(points: Array[Vector2], start_distance: float, end_distance: float) -> Array[Vector2]:
	var result: Array[Vector2] = []
	if points.size() < 2 or end_distance < start_distance:
		return result
	var travelled := 0.0
	var start_added := false
	for i in range(points.size() - 1):
		var a: Vector2 = points[i]
		var b: Vector2 = points[i + 1]
		var segment_length := a.distance_to(b)
		if segment_length <= 0.001:
			continue
		var segment_start := travelled
		var segment_end := travelled + segment_length
		if segment_end >= start_distance and segment_start <= end_distance:
			var local_start := clampf((start_distance - segment_start) / segment_length, 0.0, 1.0)
			var local_end := clampf((end_distance - segment_start) / segment_length, 0.0, 1.0)
			var slice_start := a.lerp(b, local_start)
			var slice_end := a.lerp(b, local_end)
			if not start_added or result[-1].distance_to(slice_start) > 0.02:
				result.append(slice_start)
				start_added = true
			if result[-1].distance_to(slice_end) > 0.02:
				result.append(slice_end)
		travelled = segment_end
	if result.is_empty():
		var end_point := _point_on_path(points, end_distance)
		result.append(end_point)
	return result

static func _point_on_path(points: Array[Vector2], distance: float) -> Vector2:
	var remaining := distance
	for i in range(points.size() - 1):
		var a: Vector2 = points[i]
		var b: Vector2 = points[i + 1]
		var length := a.distance_to(b)
		if remaining <= length:
			return a.lerp(b, remaining / maxf(length, 0.001))
		remaining -= length
	return points[-1]

static func _to_3d_flat(points: Array[Vector2], floor_y: float) -> Array[Vector3]:
	var result: Array[Vector3] = []
	for point: Vector2 in points:
		result.append(Vector3(point.x, floor_y, point.y))
	return result



static func _append_orthogonal_connector(points: Array[Vector2], target: Vector2, from_room_id: String, to_room_id: String, room_infos: Array, clearance: float) -> bool:
	if points.is_empty():
		points.append(target)
		return true
	var start: Vector2 = points[-1]
	if start.distance_to(target) <= 0.05:
		_append_unique_2d(points, target)
		return true
	var candidates: Array[Vector2] = [Vector2(target.x, start.y), Vector2(start.x, target.y)]
	for corner: Vector2 in candidates:
		var connector: Array[Vector2] = [start]
		if start.distance_to(corner) > 0.05:
			connector.append(corner)
		if corner.distance_to(target) > 0.05:
			connector.append(target)
		if connector.size() == 1:
			continue
		if not _route_polyline_blocked(connector, from_room_id, to_room_id, room_infos, clearance):
			for i in range(1, connector.size()):
				_append_unique_2d(points, connector[i])
			return true
	return false

static func _append_unique_2d(points: Array[Vector2], point: Vector2) -> void:
	if points.is_empty() or points[-1].distance_to(point) > 0.05:
		points.append(point)

static func _route_polyline_blocked(points: Array[Vector2], from_room_id: String, to_room_id: String, room_infos: Array, clearance: float) -> bool:
	if points.size() < 2:
		return true
	for segment_index in range(points.size() - 1):
		var start: Vector2 = points[segment_index]
		var finish: Vector2 = points[segment_index + 1]
		var distance := start.distance_to(finish)
		var sample_count := maxi(2, int(ceil(distance / 0.2)))
		var skip_from_room := segment_index == 0
		var skip_to_room := segment_index == points.size() - 2
		for sample_index in range(1, sample_count):
			var point := start.lerp(finish, float(sample_index) / float(sample_count))
			for raw: Variant in room_infos:
				var room: Dictionary = raw
				var room_id := str(room["id"])
				if (skip_from_room and room_id == from_room_id) or (skip_to_room and room_id == to_room_id):
					continue
				var center: Vector3 = room["center"]
				var size: Vector2 = room["size"]
				if absf(point.x - center.x) < size.x * 0.5 + clearance - 0.001 and absf(point.y - center.z) < size.y * 0.5 + clearance - 0.001:
					return true
	return false

static func _portal_approach_blocked(start: Vector3, finish: Vector3, allowed_room_id: String, room_infos: Array, clearance: float) -> bool:
	var distance := Vector2(finish.x - start.x, finish.z - start.z).length()
	var sample_count := maxi(2, int(ceil(distance / 0.2)))
	for i in range(sample_count + 1):
		var t := float(i) / float(sample_count)
		var point := Vector2(lerpf(start.x, finish.x, t), lerpf(start.z, finish.z, t))
		for raw: Variant in room_infos:
			var room: Dictionary = raw
			if str(room["id"]) == allowed_room_id:
				continue
			var center: Vector3 = room["center"]
			var size: Vector2 = room["size"]
			if absf(point.x - center.x) < size.x * 0.5 + clearance and absf(point.y - center.z) < size.y * 0.5 + clearance:
				return true
	return false

static func _cell_blocked(cell: Vector2i, room_infos: Array, clearance: float) -> bool:
	var point := Vector2(float(cell.x) * GRID_STEP, float(cell.y) * GRID_STEP)
	for raw: Variant in room_infos:
		var room: Dictionary = raw
		var center: Vector3 = room["center"]
		var size: Vector2 = room["size"]
		if absf(point.x - center.x) < size.x * 0.5 + clearance - 0.001 and absf(point.y - center.z) < size.y * 0.5 + clearance - 0.001:
			return true
	return false

static func _to_cell(point: Vector2) -> Vector2i:
	return Vector2i(roundi(point.x / GRID_STEP), roundi(point.y / GRID_STEP))

static func _manhattan(a: Vector2i, b: Vector2i) -> int:
	return absi(a.x - b.x) + absi(a.y - b.y)

static func _simplify_path(points: Array[Vector3]) -> Array[Vector3]:
	var result: Array[Vector3] = []
	for point: Vector3 in points:
		if not result.is_empty() and result[-1].distance_to(point) < 0.05:
			continue
		result.append(point)
	if result.size() < 3:
		return result
	var simplified: Array[Vector3] = [result[0]]
	for i in range(1, result.size() - 1):
		var prev: Vector3 = simplified[-1]
		var current: Vector3 = result[i]
		var next: Vector3 = result[i + 1]
		var d1 := Vector2(current.x - prev.x, current.z - prev.z)
		var d2 := Vector2(next.x - current.x, next.z - current.z)
		if absf(d1.cross(d2)) < 0.01 and d1.dot(d2) >= 0.0:
			continue
		simplified.append(current)
	simplified.append(result[-1])
	return simplified

static func _simplify_path_2d(points: Array[Vector2]) -> Array[Vector2]:
	var result: Array[Vector2] = []
	for point: Vector2 in points:
		if not result.is_empty() and result[-1].distance_to(point) < 0.05:
			continue
		result.append(point)
	if result.size() < 3:
		return result
	var simplified: Array[Vector2] = [result[0]]
	for i in range(1, result.size() - 1):
		var prev: Vector2 = simplified[-1]
		var current: Vector2 = result[i]
		var next: Vector2 = result[i + 1]
		var d1 := current - prev
		var d2 := next - current
		if absf(d1.cross(d2)) < 0.01 and d1.dot(d2) >= 0.0:
			continue
		simplified.append(current)
	simplified.append(result[-1])
	return simplified

static func _add_issue(issues: Array, code: String, message: String) -> void:
	issues.append({"severity": "ERROR", "code": code, "message": message})

static func _failure(code: String, message: String) -> Dictionary:
	return {"ok": false, "issues": [{"severity": "ERROR", "code": code, "message": message}], "routes": [], "openings": {}}
