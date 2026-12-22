extends RefCounted
class_name SpatialLayoutValidator

const MIN_ROOM_SIZE := 4.0
const MIN_CORRIDOR_LENGTH := 0.2
const EPSILON := 0.01
const WALL_HEIGHT := 3.2

static func validate(model: Variant, layout: Dictionary) -> Array:
	var issues: Array = []
	var raw_rooms: Variant = layout.get("rooms", null)
	if typeof(raw_rooms) != TYPE_ARRAY or raw_rooms.is_empty():
		_add(issues, "ERROR", "ROOMS_MISSING", "Нужен непустой массив rooms.")
		return issues
	var centers: Dictionary = {}
	var sizes: Dictionary = {}
	for i in range(raw_rooms.size()):
		var raw: Variant = raw_rooms[i]
		if typeof(raw) != TYPE_DICTIONARY:
			_add(issues, "ERROR", "ROOM_INVALID", "rooms[%d] должно быть объектом." % i); continue
		var room: Dictionary = raw
		var id := str(room.get("id", ""))
		if id.is_empty() or not model.locations.has(id):
			_add(issues, "ERROR", "ROOM_ID_INVALID", "Неизвестный или пустой ID помещения: %s." % id); continue
		if centers.has(id):
			_add(issues, "ERROR", "ROOM_DUPLICATE", "Помещение %s объявлено повторно." % id); continue
		var p: Variant = room.get("position", null)
		var s: Variant = room.get("size", null)
		if not _valid_vector(p, 3) or not _valid_vector(s, 2):
			_add(issues, "ERROR", "ROOM_GEOMETRY_INVALID", "У %s нужны position [x,y,z] и size [x,z]." % id); continue
		var size := Vector2(float(s[0]), float(s[1]))
		if size.x < MIN_ROOM_SIZE or size.y < MIN_ROOM_SIZE:
			_add(issues, "ERROR", "ROOM_TOO_SMALL", "Помещение %s меньше %.1f м." % [id, MIN_ROOM_SIZE]); continue
		centers[id] = Vector3(float(p[0]), float(p[1]), float(p[2]))
		sizes[id] = size
	for id: String in model.locations:
		if not centers.has(id): _add(issues, "ERROR", "LOCATION_WITHOUT_ROOM", "Локация %s не имеет пространственного помещения." % id)

	var ids: Array = centers.keys()
	for i in range(ids.size()):
		for j in range(i + 1, ids.size()):
			var aid := str(ids[i]); var bid := str(ids[j])
			var a: Vector3 = centers[aid]; var b: Vector3 = centers[bid]
			var asz: Vector2 = sizes[aid]; var bsz: Vector2 = sizes[bid]
			var overlap_x := absf(a.x - b.x) < (asz.x + bsz.x) * 0.5 - EPSILON
			var overlap_z := absf(a.z - b.z) < (asz.y + bsz.y) * 0.5 - EPSILON
			var overlap_y := absf(a.y - b.y) < WALL_HEIGHT - EPSILON
			if overlap_x and overlap_z and overlap_y:
				_add(issues, "ERROR", "ROOMS_OVERLAP", "Помещения %s и %s пересекаются в 3D." % [aid, bid])

	var adjacency: Dictionary = {}
	var port_counts: Dictionary = {}
	for id: String in model.locations: adjacency[id] = []
	var corridor_width := float(layout.get("corridor_width", 2.7))
	if corridor_width <= 0.5 or corridor_width > 8.0:
		_add(issues, "ERROR", "CORRIDOR_WIDTH_INVALID", "Ширина коридора должна быть больше 0.5 и не превышать 8 м.")
	for edge: Dictionary in _unique_connections(model):
		var a_id := str(edge["from"]); var b_id := str(edge["to"])
		if not centers.has(a_id) or not centers.has(b_id): continue
		if not adjacency[a_id].has(b_id): adjacency[a_id].append(b_id)
		if not adjacency[b_id].has(a_id): adjacency[b_id].append(a_id)
		var delta: Vector3 = centers[b_id] - centers[a_id]
		if absf(delta.x) < EPSILON and absf(delta.z) < EPSILON:
			_add(issues, "ERROR", "VERTICAL_SHAFT_UNSUPPORTED", "Для перехода %s → %s нет горизонтального участка лестницы." % [a_id, b_id])
		else:
			var horizontal := absf(delta.x) >= absf(delta.z)
			var side_a := _side_from_delta(delta)
			var side_b := _opposite(side_a)
			_increment_port(port_counts, a_id, side_a)
			_increment_port(port_counts, b_id, side_b)
			var extent_a = sizes[a_id].x if horizontal else sizes[a_id].y
			var extent_b = sizes[b_id].x if horizontal else sizes[b_id].y
			var gap = absf(delta.x) - (extent_a + extent_b) * 0.5 if horizontal else absf(delta.z) - (extent_a + extent_b) * 0.5
			if gap < MIN_CORRIDOR_LENGTH:
				_add(issues, "ERROR", "CORRIDOR_TOO_SHORT", "Между %s и %s недостаточно места для прохода." % [a_id, b_id])
			if absf(delta.y) > 0.01 and (absf(delta.y) > 4.0 or gap < 3.0):
				_add(issues, "ERROR", "STAIR_SLOPE_INVALID", "Лестница %s → %s слишком крутая: перепад %.2f м на участке %.2f м." % [a_id, b_id, absf(delta.y), gap])
		var gate_id := str(edge.get("gate_id", ""))
		if not gate_id.is_empty():
			var gate: Dictionary = model.get_entity(gate_id)
			if gate.is_empty() or str(gate.get("type", "")) != "gate":
				_add(issues, "ERROR", "GATE_REFERENCE_INVALID", "Переход %s → %s ссылается на некорректную дверь %s." % [a_id, b_id, gate_id])
	for id: String in adjacency:
		if adjacency[id].size() > 6:
			_add(issues, "ERROR", "DEGREE_EXCEEDED", "Локация %s имеет %d выходов; текущая 3D-сетка поддерживает шесть." % [id, adjacency[id].size()])
	for id: String in port_counts:
		for side: String in port_counts[id]:
			var count: int = int(port_counts[id][side])
			var extent: float = sizes[id].x if side == "north" or side == "south" else sizes[id].y
			var required := count * corridor_width + maxi(count - 1, 0) * 0.45
			if required > extent:
				_add(issues, "ERROR", "PORTS_DO_NOT_FIT", "На стороне %s помещения %s не помещаются %d проходов шириной %.2f м." % [side, id, count, corridor_width])

	var positions: Variant = layout.get("entity_positions", {})
	if typeof(positions) != TYPE_DICTIONARY:
		_add(issues, "ERROR", "ENTITY_POSITIONS_INVALID", "entity_positions должен быть словарём."); positions = {}
	for id: String in model.entities:
		if not positions.has(id): _add(issues, "ERROR", "ENTITY_POSITION_MISSING", "Нет позиции сущности %s." % id)
		elif not _valid_vector(positions[id], 3): _add(issues, "ERROR", "ENTITY_POSITION_INVALID", "Некорректная позиция сущности %s." % id)
	var spawn: Variant = layout.get("player_spawn", null)
	if not _valid_vector(spawn, 3):
		_add(issues, "ERROR", "PLAYER_SPAWN_INVALID", "player_spawn должен содержать [x,y,z].")
	elif centers.has(str(model.start_location_id)):
		var p := Vector3(float(spawn[0]), float(spawn[1]), float(spawn[2]))
		var c: Vector3 = centers[str(model.start_location_id)]
		var s: Vector2 = sizes[str(model.start_location_id)]
		if absf(p.x - c.x) > s.x * 0.5 or absf(p.z - c.z) > s.y * 0.5 or p.y < c.y or p.y > c.y + WALL_HEIGHT:
			_add(issues, "ERROR", "PLAYER_SPAWN_OUTSIDE_START", "Точка появления вне стартового помещения.")
	return issues

static func _unique_connections(model: Variant) -> Array:
	var result: Array = []; var seen: Dictionary = {}
	for from_id: String in model.locations:
		var location: Dictionary = model.get_location(from_id)
		for raw: Variant in location.get("connections", []):
			var connection: Dictionary = {"to": str(raw)} if typeof(raw) == TYPE_STRING else raw
			if typeof(connection) != TYPE_DICTIONARY: continue
			var to_id := str(connection.get("to", ""))
			if to_id.is_empty(): continue
			var key := "|".join([from_id, to_id] if from_id < to_id else [to_id, from_id])
			if seen.has(key): continue
			seen[key] = true
			var merged := connection.duplicate(true)
			var reverse: Dictionary = model.get_connection(to_id, from_id)
			if not merged.has("gate_id") and not reverse.is_empty(): merged["gate_id"] = reverse.get("gate_id", "")
			merged["from"] = from_id; merged["to"] = to_id; result.append(merged)
	return result

static func _side_from_delta(delta: Vector3) -> String:
	if absf(delta.x) >= absf(delta.z): return "east" if delta.x > 0.0 else "west"
	return "south" if delta.z > 0.0 else "north"

static func _opposite(side: String) -> String:
	match side:
		"east": return "west"
		"west": return "east"
		"north": return "south"
		_: return "north"

static func _increment_port(counts: Dictionary, room_id: String, side: String) -> void:
	if not counts.has(room_id): counts[room_id] = {}
	counts[room_id][side] = int(counts[room_id].get(side, 0)) + 1

static func _valid_vector(value: Variant, count: int) -> bool:
	if typeof(value) != TYPE_ARRAY or value.size() != count: return false
	for component: Variant in value:
		if typeof(component) != TYPE_INT and typeof(component) != TYPE_FLOAT: return false
		var number := float(component)
		if not (number > -100000.0 and number < 100000.0): return false
	return true

static func _add(issues: Array, severity: String, code: String, message: String) -> void:
	issues.append({"severity": severity, "code": code, "message": message})
