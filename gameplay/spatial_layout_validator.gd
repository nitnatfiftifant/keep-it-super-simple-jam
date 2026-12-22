extends RefCounted
class_name SpatialLayoutValidator

const CorridorRouter = preload("res://gameplay/spatial_corridor_router.gd")

const MIN_ROOM_SIZE := 4.0
const EPSILON := 0.01
const WALL_HEIGHT := 3.2
const FLOOR_THICKNESS := 0.4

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
			_add(issues, "ERROR", "ROOM_INVALID", "rooms[%d] должно быть объектом." % i)
			continue
		var room: Dictionary = raw
		var id := str(room.get("id", ""))
		if id.is_empty() or not model.locations.has(id):
			_add(issues, "ERROR", "ROOM_ID_INVALID", "Неизвестный или пустой ID помещения: %s." % id)
			continue
		if centers.has(id):
			_add(issues, "ERROR", "ROOM_DUPLICATE", "Помещение %s объявлено повторно." % id)
			continue
		var position_value: Variant = room.get("position", null)
		var size_value: Variant = room.get("size", null)
		if not _valid_vector(position_value, 3) or not _valid_vector(size_value, 2):
			_add(issues, "ERROR", "ROOM_GEOMETRY_INVALID", "У %s нужны position [x,y,z] и size [x,z]." % id)
			continue
		var size := Vector2(float(size_value[0]), float(size_value[1]))
		if size.x < MIN_ROOM_SIZE or size.y < MIN_ROOM_SIZE:
			_add(issues, "ERROR", "ROOM_TOO_SMALL", "Помещение %s меньше %.1f м." % [id, MIN_ROOM_SIZE])
			continue
		centers[id] = Vector3(float(position_value[0]), float(position_value[1]), float(position_value[2]))
		sizes[id] = size

	for id: String in model.locations:
		if not centers.has(id):
			_add(issues, "ERROR", "LOCATION_WITHOUT_ROOM", "Локация %s не имеет пространственного помещения." % id)

	var corridor_width := float(layout.get("corridor_width", 2.7))
	if not (corridor_width >= 1.2 and corridor_width <= 8.0):
		_add(issues, "ERROR", "CORRIDOR_WIDTH_INVALID", "Ширина коридора должна быть в диапазоне 1.2–8.0 м.")
	var wall_height := float(layout.get("wall_height", WALL_HEIGHT))
	if not (wall_height > 2.2 and wall_height < 8.0):
		_add(issues, "ERROR", "WALL_HEIGHT_INVALID", "Высота стен должна быть в диапазоне 2.2–8.0 м.")
		wall_height = WALL_HEIGHT

	var ids: Array = centers.keys()
	for i in range(ids.size()):
		for j in range(i + 1, ids.size()):
			var a_id := str(ids[i])
			var b_id := str(ids[j])
			var a: Vector3 = centers[a_id]
			var b: Vector3 = centers[b_id]
			var a_size: Vector2 = sizes[a_id]
			var b_size: Vector2 = sizes[b_id]
			var overlap_x := absf(a.x - b.x) < (a_size.x + b_size.x) * 0.5 - EPSILON
			var overlap_z := absf(a.z - b.z) < (a_size.y + b_size.y) * 0.5 - EPSILON
			var a_bottom := a.y - FLOOR_THICKNESS * 0.5
			var a_top := a.y + wall_height
			var b_bottom := b.y - FLOOR_THICKNESS * 0.5
			var b_top := b.y + wall_height
			var overlap_y := a_bottom < b_top - EPSILON and b_bottom < a_top - EPSILON
			if overlap_x and overlap_z and overlap_y:
				_add(issues, "ERROR", "ROOMS_OVERLAP", "Помещения %s и %s пересекаются в 3D." % [a_id, b_id])

	var routing: Dictionary = CorridorRouter.plan(model, layout)
	for route_issue: Dictionary in routing.get("issues", []):
		_add(
			issues,
			str(route_issue.get("severity", "ERROR")),
			str(route_issue.get("code", "ROUTE_INVALID")),
			str(route_issue.get("message", "Ошибка маршрутизации коридора."))
		)

	var positions: Variant = layout.get("entity_positions", {})
	if typeof(positions) != TYPE_DICTIONARY:
		_add(issues, "ERROR", "ENTITY_POSITIONS_INVALID", "entity_positions должен быть словарём.")
		positions = {}
	for id: String in model.entities:
		if not positions.has(id):
			_add(issues, "ERROR", "ENTITY_POSITION_MISSING", "Нет позиции сущности %s." % id)
			continue
		if not _valid_vector(positions[id], 3):
			_add(issues, "ERROR", "ENTITY_POSITION_INVALID", "Некорректная позиция сущности %s." % id)
			continue
		var entity: Dictionary = model.get_entity(id)
		if str(entity.get("type", "")) == "gate":
			continue # Gates are placed on the physical route by the builder.
		var location_id := str(entity.get("location_id", ""))
		if centers.has(location_id):
			var entity_position := Vector3(float(positions[id][0]), float(positions[id][1]), float(positions[id][2]))
			var room_center: Vector3 = centers[location_id]
			var room_size: Vector2 = sizes[location_id]
			if absf(entity_position.x - room_center.x) > room_size.x * 0.5 - 0.2 or absf(entity_position.z - room_center.z) > room_size.y * 0.5 - 0.2 or entity_position.y < room_center.y - 0.05 or entity_position.y > room_center.y + wall_height:
				_add(issues, "ERROR", "ENTITY_OUTSIDE_ROOM", "Сущность %s находится вне помещения %s." % [id, location_id])

	var spawn: Variant = layout.get("player_spawn", null)
	if not _valid_vector(spawn, 3):
		_add(issues, "ERROR", "PLAYER_SPAWN_INVALID", "player_spawn должен содержать [x,y,z].")
	elif centers.has(str(model.start_location_id)):
		var player_spawn := Vector3(float(spawn[0]), float(spawn[1]), float(spawn[2]))
		var start_center: Vector3 = centers[str(model.start_location_id)]
		var start_size: Vector2 = sizes[str(model.start_location_id)]
		if absf(player_spawn.x - start_center.x) > start_size.x * 0.5 or absf(player_spawn.z - start_center.z) > start_size.y * 0.5 or player_spawn.y < start_center.y or player_spawn.y > start_center.y + wall_height:
			_add(issues, "ERROR", "PLAYER_SPAWN_OUTSIDE_START", "Точка появления вне стартового помещения.")

	return issues

static func _valid_vector(value: Variant, count: int) -> bool:
	if typeof(value) != TYPE_ARRAY or value.size() != count:
		return false
	for component: Variant in value:
		if typeof(component) != TYPE_INT and typeof(component) != TYPE_FLOAT:
			return false
		var number := float(component)
		if not (number > -100000.0 and number < 100000.0):
			return false
	return true

static func _add(issues: Array, severity: String, code: String, message: String) -> void:
	issues.append({"severity": severity, "code": code, "message": message})
