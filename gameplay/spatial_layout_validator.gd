extends RefCounted
class_name SpatialLayoutValidator

const MIN_ROOM_SIZE := 4.0
const MIN_CORRIDOR_LENGTH := 0.2
const EPSILON := 0.01

static func validate(model: Variant, layout: Dictionary) -> Array:
	var issues: Array = []
	var rooms_value: Variant = layout.get("rooms", null)
	if typeof(rooms_value) != TYPE_ARRAY or rooms_value.is_empty():
		_add(issues, "ERROR", "ROOMS_MISSING", "Пространственная раскладка должна содержать непустой массив rooms.")
		return issues

	var room_data: Dictionary = {}
	var centers: Dictionary = {}
	var sizes: Dictionary = {}
	for index in range(rooms_value.size()):
		var raw_room: Variant = rooms_value[index]
		if typeof(raw_room) != TYPE_DICTIONARY:
			_add(issues, "ERROR", "ROOM_INVALID", "rooms[%d] должно быть объектом." % index)
			continue
		var room: Dictionary = raw_room
		var room_id := str(room.get("id", ""))
		if room_id.is_empty():
			_add(issues, "ERROR", "ROOM_ID_MISSING", "У помещения rooms[%d] отсутствует id." % index)
			continue
		if room_data.has(room_id):
			_add(issues, "ERROR", "ROOM_ID_DUPLICATE", "Помещение %s объявлено несколько раз." % room_id)
			continue
		if not model.locations.has(room_id):
			_add(issues, "ERROR", "ROOM_LOCATION_UNKNOWN", "Пространственное помещение %s не соответствует квестовой локации." % room_id)
			continue
		var position_value: Variant = room.get("position", null)
		var size_value: Variant = room.get("size", null)
		if not _valid_vector(position_value, 3) or not _valid_vector(size_value, 2):
			_add(issues, "ERROR", "ROOM_GEOMETRY_INVALID", "У помещения %s должны быть position [x,y,z] и size [x,z] с конечными числовыми значениями." % room_id)
			continue
		var size := Vector2(float(size_value[0]), float(size_value[1]))
		if size.x < MIN_ROOM_SIZE or size.y < MIN_ROOM_SIZE:
			_add(issues, "ERROR", "ROOM_TOO_SMALL", "Размер помещения %s меньше минимальных %.1f м по одной из сторон." % [room_id, MIN_ROOM_SIZE])
			continue
		var center := Vector3(float(position_value[0]), float(position_value[1]), float(position_value[2]))
		room_data[room_id] = room
		centers[room_id] = center
		sizes[room_id] = size

	for location_id: String in model.locations:
		if not room_data.has(location_id):
			_add(issues, "ERROR", "LOCATION_WITHOUT_ROOM", "Квестовая локация %s не имеет пространственного помещения." % location_id)

	var room_ids: Array = centers.keys()
	for i in range(room_ids.size()):
		for j in range(i + 1, room_ids.size()):
			var a_id := str(room_ids[i])
			var b_id := str(room_ids[j])
			var a: Vector3 = centers[a_id]
			var b: Vector3 = centers[b_id]
			var a_size: Vector2 = sizes[a_id]
			var b_size: Vector2 = sizes[b_id]
			var overlap_x := absf(a.x - b.x) < (a_size.x + b_size.x) * 0.5 - EPSILON
			var overlap_z := absf(a.z - b.z) < (a_size.y + b_size.y) * 0.5 - EPSILON
			if overlap_x and overlap_z:
				_add(issues, "ERROR", "ROOMS_OVERLAP", "Помещения %s и %s пересекаются." % [a_id, b_id])

	var corridor_width := float(layout.get("corridor_width", 2.7))
	if corridor_width <= 0.5 or corridor_width > 8.0:
		_add(issues, "ERROR", "CORRIDOR_WIDTH_INVALID", "corridor_width должен быть в диапазоне 0.5–8.0 м.")

	var side_counts: Dictionary = {}
	var unique_edges: Array = _unique_connections(model)
	for edge: Dictionary in unique_edges:
		var from_id := str(edge.get("from", ""))
		var to_id := str(edge.get("to", ""))
		if not centers.has(from_id) or not centers.has(to_id):
			continue
		var delta: Vector3 = centers[to_id] - centers[from_id]
		if absf(delta.x) > EPSILON and absf(delta.z) > EPSILON:
			_add(issues, "ERROR", "CONNECTION_NOT_AXIS_ALIGNED", "Переход %s → %s расположен по диагонали. Сейчас нужны соединения строго по X или Z." % [from_id, to_id])
			continue
		var side := _side_from_delta(delta)
		var reverse_side := _opposite(side)
		_increment_side(side_counts, from_id, side)
		_increment_side(side_counts, to_id, reverse_side)
		var horizontal := absf(delta.x) > EPSILON
		var room_extent_a = sizes[from_id].x if horizontal else sizes[from_id].y
		var room_extent_b = sizes[to_id].x if horizontal else sizes[to_id].y
		if corridor_width >= minf(room_extent_a, room_extent_b):
			_add(issues, "ERROR", "CORRIDOR_TOO_WIDE", "Коридор %s → %s шире проёма, который помещается в одну из комнат." % [from_id, to_id])
		var half_a = sizes[from_id].x * 0.5 if horizontal else sizes[from_id].y * 0.5
		var half_b = sizes[to_id].x * 0.5 if horizontal else sizes[to_id].y * 0.5
		var center_distance := absf(delta.x) if horizontal else absf(delta.z)
		if center_distance - half_a - half_b < MIN_CORRIDOR_LENGTH:
			_add(issues, "ERROR", "CORRIDOR_LENGTH_INVALID", "Между помещениями %s и %s нет места для коридора: раздвиньте их." % [from_id, to_id])
		var gate_id := str(edge.get("gate_id", ""))
		if not gate_id.is_empty():
			var gate: Dictionary = model.get_entity(gate_id)
			if gate.is_empty() or str(gate.get("type", "")) != "gate":
				_add(issues, "ERROR", "GATE_REFERENCE_INVALID", "Переход %s → %s ссылается на некорректную дверь %s." % [from_id, to_id, gate_id])

	for room_id: String in side_counts:
		var counts: Dictionary = side_counts[room_id]
		for side: String in counts:
			if int(counts[side]) > 1:
				_add(issues, "ERROR", "MULTIPLE_OPENINGS_SAME_WALL", "У помещения %s больше одного перехода через стену %s. Пока поддерживается один проём на сторону." % [room_id, side])

	var positions_value: Variant = layout.get("entity_positions", {})
	if typeof(positions_value) != TYPE_DICTIONARY:
		_add(issues, "ERROR", "ENTITY_POSITIONS_INVALID", "entity_positions должен быть объектом с координатами сущностей.")
		positions_value = {}
	for entity_id: String in model.entities:
		if not positions_value.has(entity_id):
			_add(issues, "ERROR", "ENTITY_POSITION_MISSING", "Сущность %s не имеет пространственной позиции." % entity_id)
		elif not _valid_vector(positions_value[entity_id], 3):
			_add(issues, "ERROR", "ENTITY_POSITION_INVALID", "Позиция сущности %s должна содержать три конечных числа." % entity_id)
	for entity_id: Variant in positions_value:
		if not model.entities.has(str(entity_id)):
			_add(issues, "WARNING", "ENTITY_POSITION_UNUSED", "entity_positions содержит неизвестную сущность %s." % str(entity_id))

	var spawn_value: Variant = layout.get("player_spawn", null)
	if not _valid_vector(spawn_value, 3):
		_add(issues, "ERROR", "PLAYER_SPAWN_INVALID", "player_spawn должен содержать три конечных числа [x,y,z].")
	elif centers.has(str(model.start_location_id)):
		var spawn := Vector3(float(spawn_value[0]), float(spawn_value[1]), float(spawn_value[2]))
		var start_center: Vector3 = centers[str(model.start_location_id)]
		var start_size: Vector2 = sizes[str(model.start_location_id)]
		if absf(spawn.x - start_center.x) > start_size.x * 0.5 or absf(spawn.z - start_center.z) > start_size.y * 0.5:
			_add(issues, "ERROR", "PLAYER_SPAWN_OUTSIDE_START", "Точка появления игрока находится за пределами стартового помещения %s." % str(model.start_location_id))

	return issues

static func _valid_vector(value: Variant, expected_size: int) -> bool:
	if typeof(value) != TYPE_ARRAY or value.size() != expected_size:
		return false
	for component: Variant in value:
		if typeof(component) not in [TYPE_INT, TYPE_FLOAT]:
			return false
		var number := float(component)
		if not (number > -100000.0 and number < 100000.0):
			return false
	return true

static func _unique_connections(model: Variant) -> Array:
	var result: Array = []
	var seen: Dictionary = {}
	for from_id: String in model.locations:
		var location: Dictionary = model.get_location(from_id)
		for raw: Variant in location.get("connections", []):
			var connection: Dictionary = {"to": str(raw)} if typeof(raw) == TYPE_STRING else raw
			if typeof(connection) != TYPE_DICTIONARY:
				continue
			var to_id := str(connection.get("to", ""))
			if to_id.is_empty():
				continue
			var key := "|".join([from_id, to_id] if from_id < to_id else [to_id, from_id])
			if seen.has(key):
				continue
			seen[key] = true
			var merged := connection.duplicate(true)
			var reverse = model.get_connection(to_id, from_id)
			if not merged.has("gate_id") and not reverse.is_empty():
				merged["gate_id"] = reverse.get("gate_id", "")
			merged["from"] = from_id
			merged["to"] = to_id
			result.append(merged)
	return result

static func _side_from_delta(delta: Vector3) -> String:
	if absf(delta.x) >= absf(delta.z):
		return "east" if delta.x > 0.0 else "west"
	return "south" if delta.z > 0.0 else "north"

static func _opposite(side: String) -> String:
	match side:
		"east": return "west"
		"west": return "east"
		"north": return "south"
		_: return "north"

static func _increment_side(counts: Dictionary, room_id: String, side: String) -> void:
	if not counts.has(room_id):
		counts[room_id] = {}
	counts[room_id][side] = int(counts[room_id].get(side, 0)) + 1

static func _add(issues: Array, severity: String, code: String, message: String) -> void:
	issues.append({"severity": severity, "code": code, "message": message})
