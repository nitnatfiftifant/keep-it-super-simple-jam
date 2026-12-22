extends RefCounted
class_name SpatialLayoutGenerator

const GRID_STEP := 14.0
const ROOM_SIZE := 10.0
const ROOM_Y := 0.0
const CORRIDOR_WIDTH := 2.7
const WALL_HEIGHT := 3.2
const DIRECTIONS := [
	{"id": "north", "offset": Vector2i(0, -1)},
	{"id": "east", "offset": Vector2i(1, 0)},
	{"id": "south", "offset": Vector2i(0, 1)},
	{"id": "west", "offset": Vector2i(-1, 0)}
]

static func generate(model: Variant) -> Dictionary:
	if model == null or model.locations.is_empty():
		return _failure("Невозможно создать раскладку: в модели нет локаций.")
	if not model.locations.has(str(model.start_location_id)):
		return _failure("Стартовая локация не найдена в графе.")

	var adjacency := _build_adjacency(model)
	for location_id: String in adjacency:
		if adjacency[location_id].size() > 4:
			return _failure("Локация %s имеет %d выходов. Текущая геометрия поддерживает максимум четыре направления." % [location_id, adjacency[location_id].size()])

	var start_id := str(model.start_location_id)
	var grid_positions: Dictionary = {start_id: Vector2i.ZERO}
	var occupied: Dictionary = {Vector2i.ZERO: str(model.start_location_id)}
	if not _place_remaining(adjacency, grid_positions, occupied):
		return _failure("Граф не удалось уложить на ортогональную сетку без пересечений и конфликтующих проёмов. Для этой топологии потребуется более сложная маршрутизация коридоров.")

	if grid_positions.size() != model.locations.size():
		var unreachable: Array[String] = []
		for location_id: String in model.locations:
			if not grid_positions.has(location_id): unreachable.append(location_id)
		return _failure("Граф содержит несвязанные с начальной локацией помещения: %s." % ", ".join(unreachable))

	var rooms: Array = []
	var centers: Dictionary = {}
	for location_id: String in model.locations:
		var cell: Vector2i = grid_positions[location_id]
		var center := Vector3(float(cell.x) * GRID_STEP, ROOM_Y, float(cell.y) * GRID_STEP)
		centers[location_id] = center
		rooms.append({"id": location_id, "position": [center.x, center.y, center.z], "size": [ROOM_SIZE, ROOM_SIZE]})

	var entity_positions: Dictionary = {}
	var entities_by_room: Dictionary = {}
	for entity_id: String in model.entities:
		var entity: Dictionary = model.get_entity(entity_id)
		var room_id := str(entity.get("location_id", ""))
		if not centers.has(room_id):
			return _failure("Сущность %s ссылается на локацию %s, для которой нет помещения." % [entity_id, room_id])
		if not entities_by_room.has(room_id): entities_by_room[room_id] = []
		entities_by_room[room_id].append(entity_id)
		if str(entity.get("type", "")) == "gate":
			var gate_center: Variant = _find_gate_center(model, entity_id, centers)
			if gate_center != null:
				entity_positions[entity_id] = [gate_center.x, 1.0, gate_center.z]

	for room_id: String in entities_by_room:
		var ids: Array = entities_by_room[room_id]
		ids.sort()
		var center: Vector3 = centers[room_id]
		var offsets := [Vector2(-2.2, -2.0), Vector2(2.2, -2.0), Vector2(-2.2, 2.0), Vector2(2.2, 2.0), Vector2(0.0, -3.0), Vector2(3.0, 0.0), Vector2(0.0, 3.0), Vector2(-3.0, 0.0)]
		var slot := 0
		for entity_id: String in ids:
			if entity_positions.has(entity_id): continue
			var offset: Vector2 = offsets[slot % offsets.size()]
			var entity: Dictionary = model.get_entity(entity_id)
			var y := 0.45
			if str(entity.get("type", "")) == "mechanism": y = 1.15
			entity_positions[entity_id] = [center.x + offset.x, y, center.z + offset.y]
			slot += 1

	var start_center: Vector3 = centers[start_id]
	return {
		"ok": true,
		"layout": {
			"schema_version": 1,
			"rooms": rooms,
			"corridor_width": CORRIDOR_WIDTH,
			"wall_height": WALL_HEIGHT,
			"player_spawn": [start_center.x, 0.95, start_center.z + 2.0],
			"entity_positions": entity_positions
		},
		"diagnostics": ["Автоматически размещено помещений: %d." % rooms.size(), "Размер сеточного шага: %.1f м." % GRID_STEP]
	}


static func _place_remaining(adjacency: Dictionary, positions: Dictionary, occupied: Dictionary) -> bool:
	if positions.size() == adjacency.size():
		return true
	var selected_id := ""
	var selected_score := -1
	for location_id: String in adjacency:
		if positions.has(location_id): continue
		var score := 0
		for neighbor_id: String in adjacency[location_id]:
			if positions.has(neighbor_id): score += 1
		if score > selected_score:
			selected_score = score
			selected_id = location_id
	if selected_id.is_empty() or selected_score <= 0:
		return false
	var placed_neighbors: Array[String] = []
	for neighbor_id: String in adjacency[selected_id]:
		if positions.has(neighbor_id): placed_neighbors.append(neighbor_id)
	var anchor: Vector2i = positions[placed_neighbors[0]]
	for direction: Dictionary in DIRECTIONS:
		var candidate: Vector2i = anchor + direction["offset"]
		if occupied.has(candidate): continue
		var valid := true
		for neighbor_id: String in placed_neighbors:
			if not _are_cardinal_neighbors(candidate, positions[neighbor_id]):
				valid = false
				break
		if not valid: continue
		positions[selected_id] = candidate
		occupied[candidate] = selected_id
		if _place_remaining(adjacency, positions, occupied):
			return true
		positions.erase(selected_id)
		occupied.erase(candidate)
	return false

static func _build_adjacency(model: Variant) -> Dictionary:
	var result: Dictionary = {}
	for location_id: String in model.locations:
		result[location_id] = []
	for location_id: String in model.locations:
		var location: Dictionary = model.get_location(location_id)
		for raw: Variant in location.get("connections", []):
			var to_id := str(raw.get("to", "")) if typeof(raw) == TYPE_DICTIONARY else str(raw)
			if to_id.is_empty() or not result.has(to_id): continue
			if not result[location_id].has(to_id): result[location_id].append(to_id)
			if not result[to_id].has(location_id): result[to_id].append(location_id)
	return result

static func _are_cardinal_neighbors(a: Vector2i, b: Vector2i) -> bool:
	var delta := b - a
	return absi(delta.x) + absi(delta.y) == 1

static func _find_gate_center(model: Variant, gate_id: String, centers: Dictionary) -> Variant:
	for from_id: String in model.locations:
		var location: Dictionary = model.get_location(from_id)
		for raw: Variant in location.get("connections", []):
			if typeof(raw) != TYPE_DICTIONARY: continue
			var connection: Dictionary = raw
			if str(connection.get("gate_id", "")) != gate_id: continue
			var to_id := str(connection.get("to", ""))
			if centers.has(from_id) and centers.has(to_id):
				return (centers[from_id] + centers[to_id]) * 0.5
	return null

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message, "layout": {}, "diagnostics": []}
