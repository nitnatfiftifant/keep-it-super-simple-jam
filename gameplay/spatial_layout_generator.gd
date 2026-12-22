extends RefCounted
class_name SpatialLayoutGenerator

# 3D grid: four horizontal directions and two stair directions.
const GRID_XZ := 14.0
const FLOOR_HEIGHT := 3.5
const ROOM_SIZE := 10.0
const CORRIDOR_WIDTH := 2.7
const WALL_HEIGHT := 3.2
const DIRECTIONS := [
	{"id": "north", "offset": Vector3i(0, 0, -1)},
	{"id": "east", "offset": Vector3i(1, 0, 0)},
	{"id": "south", "offset": Vector3i(0, 0, 1)},
	{"id": "west", "offset": Vector3i(-1, 0, 0)},
	{"id": "up", "offset": Vector3i(1, 1, 0)},
	{"id": "down", "offset": Vector3i(-1, -1, 0)}
]

static func generate(model: Variant) -> Dictionary:
	if model == null or model.locations.is_empty():
		return _failure("В модели нет локаций.")
	var start_id := str(model.start_location_id)
	if not model.locations.has(start_id):
		return _failure("Стартовая локация не найдена в графе.")
	var adjacency := _build_adjacency(model)
	for id: String in adjacency:
		if adjacency[id].size() > DIRECTIONS.size():
			return _failure("Локация %s имеет %d выходов. Максимум для текущей 3D-сетки — шесть." % [id, adjacency[id].size()])

	var grid_positions: Dictionary = {start_id: Vector3i.ZERO}
	var occupied: Dictionary = {Vector3i.ZERO: start_id}
	if not _place_remaining(adjacency, grid_positions, occupied):
		grid_positions = {start_id: Vector3i.ZERO}
		occupied = {Vector3i.ZERO: start_id}
		if not _place_spanning_tree(adjacency, grid_positions, occupied):
			return _failure("Не удалось разместить граф на 3D-сетке. Проверьте связность и степень узлов.")
	if grid_positions.size() != model.locations.size():
		var missing: Array[String] = []
		for id: String in model.locations:
			if not grid_positions.has(id): missing.append(id)
		return _failure("Есть помещения вне компоненты старта: %s." % ", ".join(missing))

	var rooms: Array = []
	var centers: Dictionary = {}
	for id: String in model.locations:
		var cell: Vector3i = grid_positions[id]
		var center := Vector3(float(cell.x) * GRID_XZ, float(cell.y) * FLOOR_HEIGHT, float(cell.z) * GRID_XZ)
		centers[id] = center
		rooms.append({"id": id, "position": [center.x, center.y, center.z], "size": [ROOM_SIZE, ROOM_SIZE]})

	var entity_positions: Dictionary = {}
	var entities_by_room: Dictionary = {}
	for entity_id: String in model.entities:
		var entity: Dictionary = model.get_entity(entity_id)
		var room_id := str(entity.get("location_id", ""))
		if not centers.has(room_id):
			return _failure("Сущность %s ссылается на неизвестную пространственную локацию %s." % [entity_id, room_id])
		if not entities_by_room.has(room_id): entities_by_room[room_id] = []
		entities_by_room[room_id].append(entity_id)
		if str(entity.get("type", "")) == "gate":
			var gate_center: Variant = _find_gate_center(model, entity_id, centers)
			if gate_center != null:
				entity_positions[entity_id] = [gate_center.x, gate_center.y + 1.0, gate_center.z]

	for room_id: String in entities_by_room:
		var ids: Array = entities_by_room[room_id]
		ids.sort()
		var center: Vector3 = centers[room_id]
		var offsets := [Vector2(-2.2, -2.0), Vector2(2.2, -2.0), Vector2(-2.2, 2.0), Vector2(2.2, 2.0), Vector2(0.0, -3.0), Vector2(3.0, 0.0), Vector2(0.0, 3.0), Vector2(-3.0, 0.0)]
		var slot := 0
		for entity_id: String in ids:
			if entity_positions.has(entity_id): continue
			var entity: Dictionary = model.get_entity(entity_id)
			var offset: Vector2 = offsets[slot % offsets.size()]
			var y := 0.45
			if str(entity.get("type", "")) == "mechanism": y = 1.15
			entity_positions[entity_id] = [center.x + offset.x, center.y + y, center.z + offset.y]
			slot += 1

	var start_center: Vector3 = centers[start_id]
	return {
		"ok": true,
		"layout": {
			"schema_version": 2,
			"rooms": rooms,
			"corridor_width": CORRIDOR_WIDTH,
			"wall_height": WALL_HEIGHT,
			"player_spawn": [start_center.x, start_center.y + 0.95, start_center.z + 2.0],
			"entity_positions": entity_positions
		},
		"diagnostics": ["Размещено помещений: %d." % rooms.size(), "Используется 3D-сетка: X/Z %.1f м, этаж %.1f м." % [GRID_XZ, FLOOR_HEIGHT], "Максимальная степень узла: %d/6." % _max_degree(adjacency)]
	}

static func _place_remaining(adjacency: Dictionary, positions: Dictionary, occupied: Dictionary) -> bool:
	if positions.size() == adjacency.size(): return true
	var selected_id := ""
	var selected_score := -1
	for id: String in adjacency:
		if positions.has(id): continue
		var score := 0
		for neighbor: String in adjacency[id]:
			if positions.has(neighbor): score += 1
		if score > selected_score:
			selected_score = score
			selected_id = id
	if selected_id.is_empty() or selected_score <= 0: return false
	var anchors: Array[String] = []
	for neighbor: String in adjacency[selected_id]:
		if positions.has(neighbor): anchors.append(neighbor)
	anchors.sort()
	var anchor: Vector3i = positions[anchors[0]]
	for direction: Dictionary in DIRECTIONS:
		var direction_offset: Vector3i = direction["offset"]
		var candidate: Vector3i = anchor + direction_offset
		if occupied.has(candidate): continue
		var valid := true
		for neighbor: String in anchors:
			if not _are_neighbors(candidate, positions[neighbor]):
				valid = false
				break
		if not valid: continue
		positions[selected_id] = candidate
		occupied[candidate] = selected_id
		if _place_remaining(adjacency, positions, occupied): return true
		positions.erase(selected_id)
		occupied.erase(candidate)
	return false


static func _place_spanning_tree(adjacency: Dictionary, positions: Dictionary, occupied: Dictionary) -> bool:
	# Fallback for graphs with cycles that cannot be embedded as a unit-edge grid graph.
	while positions.size() < adjacency.size():
		var selected_id := ""
		var anchor_id := ""
		for id: String in adjacency:
			if positions.has(id): continue
			for neighbor: String in adjacency[id]:
				if positions.has(neighbor):
					selected_id = id
					anchor_id = neighbor
					break
			if not selected_id.is_empty(): break
		if selected_id.is_empty(): return false
		var anchor: Vector3i = positions[anchor_id]
		var placed := false
		for direction: Dictionary in DIRECTIONS:
			var direction_offset: Vector3i = direction["offset"]
			var candidate: Vector3i = anchor + direction_offset
			if occupied.has(candidate): continue
			positions[selected_id] = candidate
			occupied[candidate] = selected_id
			placed = true
			break
		if not placed: return false
	return true

static func _build_adjacency(model: Variant) -> Dictionary:
	var result: Dictionary = {}
	for id: String in model.locations: result[id] = []
	for id: String in model.locations:
		var location: Dictionary = model.get_location(id)
		for raw: Variant in location.get("connections", []):
			var to_id := str(raw.get("to", "")) if typeof(raw) == TYPE_DICTIONARY else str(raw)
			if to_id.is_empty() or not result.has(to_id): continue
			if not result[id].has(to_id): result[id].append(to_id)
			if not result[to_id].has(id): result[to_id].append(id)
	for id: String in result: result[id].sort()
	return result

static func _are_neighbors(a: Vector3i, b: Vector3i) -> bool:
	var d := b - a
	for direction: Dictionary in DIRECTIONS:
		var direction_offset: Vector3i = direction["offset"]
		if d == direction_offset: return true
	return false

static func _find_gate_center(model: Variant, gate_id: String, centers: Dictionary) -> Variant:
	for from_id: String in model.locations:
		var location: Dictionary = model.get_location(from_id)
		for raw: Variant in location.get("connections", []):
			if typeof(raw) != TYPE_DICTIONARY: continue
			if str(raw.get("gate_id", "")) != gate_id: continue
			var to_id := str(raw.get("to", ""))
			if centers.has(from_id) and centers.has(to_id): return (centers[from_id] + centers[to_id]) * 0.5
	return null

static func _max_degree(adjacency: Dictionary) -> int:
	var result := 0
	for id: String in adjacency: result = maxi(result, adjacency[id].size())
	return result

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message, "layout": {}, "diagnostics": []}
