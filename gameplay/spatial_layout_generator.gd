extends RefCounted
class_name SpatialLayoutGenerator

# Automatic layout keeps ordinary connections on the same floor.
# Floors change only when a Quest connection explicitly declares spatial_type.
const GRID_XZ := 20.0
const ROOM_SIZE := 10.0
const FLOOR_HEIGHT := 3.5
const CORRIDOR_WIDTH := 2.7
const WALL_HEIGHT := 3.2
const STAIR_TYPES := ["stairwell", "stairs", "stair"]
const DIRECTIONS := [
	Vector2i(0, -1),
	Vector2i(1, 0),
	Vector2i(0, 1),
	Vector2i(-1, 0)
]

static func generate(model: Variant) -> Dictionary:
	if model == null or model.locations.is_empty():
		return _failure("В модели нет локаций.")
	var start_id := str(model.start_location_id)
	if not model.locations.has(start_id):
		return _failure("Стартовая локация не найдена в графе.")
	var adjacency := _build_adjacency(model)
	var grid_positions: Dictionary = {start_id: Vector2i.ZERO}
	var occupied: Dictionary = {Vector2i.ZERO: start_id}
	var use_spanning_layout := _max_degree(adjacency) > 4 or _cycle_rank(adjacency) > 0
	var placed := _place_spanning_tree(adjacency, grid_positions, occupied) if use_spanning_layout else _place_remaining(adjacency, grid_positions, occupied)
	if not placed:
		grid_positions = {start_id: Vector2i.ZERO}
		occupied = {Vector2i.ZERO: start_id}
		if not _place_spanning_tree(adjacency, grid_positions, occupied):
			return _failure("Не удалось разместить граф на плоской сетке. Проверьте связность графа.")
	if grid_positions.size() != model.locations.size():
		var missing: Array[String] = []
		for id: String in model.locations:
			if not grid_positions.has(id):
				missing.append(id)
		return _failure("Есть помещения вне компоненты старта: %s." % ", ".join(missing))

	var level_result := _build_levels(model)
	if not bool(level_result.get("ok", false)):
		return _failure(str(level_result.get("error", "Некорректная вертикальная структура.")))
	var levels: Dictionary = level_result.get("levels", {})

	var rooms: Array = []
	var centers: Dictionary = {}
	for id: String in model.locations:
		var cell: Vector2i = grid_positions[id]
		var floor_level := int(levels.get(id, 0))
		var center := Vector3(float(cell.x) * GRID_XZ, float(floor_level) * FLOOR_HEIGHT, float(cell.y) * GRID_XZ)
		centers[id] = center
		rooms.append({"id": id, "position": [center.x, center.y, center.z], "size": [ROOM_SIZE, ROOM_SIZE]})

	var entity_positions: Dictionary = {}
	var entities_by_room: Dictionary = {}
	for entity_id: String in model.entities:
		var entity: Dictionary = model.get_entity(entity_id)
		var room_id := str(entity.get("location_id", ""))
		if not centers.has(room_id):
			return _failure("Сущность %s ссылается на неизвестную пространственную локацию %s." % [entity_id, room_id])
		if not entities_by_room.has(room_id):
			entities_by_room[room_id] = []
		entities_by_room[room_id].append(entity_id)
		if str(entity.get("type", "")) == "gate":
			var gate_center: Variant = _find_gate_center(model, entity_id, centers)
			if gate_center != null:
				entity_positions[entity_id] = [gate_center.x, gate_center.y + 1.0, gate_center.z]

	for room_id: String in entities_by_room:
		var ids: Array = entities_by_room[room_id]
		ids.sort()
		var center: Vector3 = centers[room_id]
		var offsets: Array[Vector2] = [
			Vector2(-2.2, -2.0), Vector2(2.2, -2.0),
			Vector2(-2.2, 2.0), Vector2(2.2, 2.0),
			Vector2(0.0, -3.0), Vector2(3.0, 0.0),
			Vector2(0.0, 3.0), Vector2(-3.0, 0.0)
		]
		var slot := 0
		for entity_id: String in ids:
			if entity_positions.has(entity_id):
				continue
			var entity: Dictionary = model.get_entity(entity_id)
			var offset: Vector2 = offsets[slot % offsets.size()]
			var y := 0.45
			if str(entity.get("type", "")) == "mechanism":
				y = 1.15
			entity_positions[entity_id] = [center.x + offset.x, center.y + y, center.z + offset.y]
			slot += 1

	var start_center: Vector3 = centers[start_id]
	return {
		"ok": true,
		"layout": {
			"schema_version": 3,
			"rooms": rooms,
			"corridor_width": CORRIDOR_WIDTH,
			"wall_height": WALL_HEIGHT,
			"player_spawn": [start_center.x, start_center.y + 0.95, start_center.z + 2.0],
			"entity_positions": entity_positions,
			"vertical_connections": []
		},
		"diagnostics": [
			"Размещено помещений: %d." % rooms.size(),
			"Планировка использует плоскую сетку X/Z с шагом %.1f м и этажностью по явным spatial_type." % GRID_XZ,
			"Высота этажа: %.1f м. Дополнительные связи прокладываются маршрутизатором в обход помещений." % FLOOR_HEIGHT
		]
	}

static func _build_levels(model: Variant) -> Dictionary:
	var constraints: Dictionary = {}
	for id: String in model.locations:
		constraints[id] = []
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
			if to_id.is_empty() or not constraints.has(to_id):
				continue
			var key := from_id + "|" + to_id if from_id < to_id else to_id + "|" + from_id
			if seen.has(key):
				continue
			seen[key] = true
			var reverse: Dictionary = model.get_connection(to_id, from_id)
			var declared_here := connection.has("spatial_type")
			var spatial_type := str(connection.get("spatial_type", reverse.get("spatial_type", ""))).to_lower()
			var level_delta := 0
			if STAIR_TYPES.has(spatial_type):
				var raw_delta: Variant = connection.get("spatial_level_delta", 1) if declared_here else reverse.get("spatial_level_delta", 1)
				if typeof(raw_delta) != TYPE_INT and typeof(raw_delta) != TYPE_FLOAT:
					return {"ok": false, "error": "Связь %s → %s имеет некорректный spatial_level_delta." % [from_id, to_id]}
				var magnitude := int(raw_delta)
				if float(raw_delta) != float(magnitude):
					return {"ok": false, "error": "Связь %s → %s должна задавать целый spatial_level_delta." % [from_id, to_id]}
				if magnitude == 0 or abs(magnitude) > 8:
					return {"ok": false, "error": "Связь %s → %s должна менять этаж на 1–8 уровней." % [from_id, to_id]}
				level_delta = magnitude if declared_here else -magnitude
			elif not spatial_type.is_empty():
				return {"ok": false, "error": "Связь %s → %s использует неподдерживаемый тип spatial_type '%s'." % [from_id, to_id, spatial_type]}
			constraints[from_id].append({"to": to_id, "delta": level_delta})
			constraints[to_id].append({"to": from_id, "delta": -level_delta})

	var start_id := str(model.start_location_id)
	var levels: Dictionary = {start_id: 0}
	var queue: Array[String] = [start_id]
	while not queue.is_empty():
		var current = queue.pop_front()
		for link: Dictionary in constraints[current]:
			var neighbor := str(link["to"])
			var expected := int(levels[current]) + int(link["delta"])
			if abs(expected) > 8:
				return {"ok": false, "error": "Вертикальная раскладка превысила восемь этажей у локации %s." % neighbor}
			if not levels.has(neighbor):
				levels[neighbor] = expected
				queue.append(neighbor)
			elif int(levels[neighbor]) != expected:
				return {"ok": false, "error": "Конфликт этажей у связи %s → %s. Проверьте spatial_level_delta на вертикальных переходах." % [current, neighbor]}
	for id: String in model.locations:
		if not levels.has(id):
			return {"ok": false, "error": "Локация %s не связана со стартом." % id}
	return {"ok": true, "levels": levels}

static func _place_remaining(adjacency: Dictionary, positions: Dictionary, occupied: Dictionary) -> bool:
	if positions.size() == adjacency.size():
		return true
	var selected_id := ""
	var selected_score := -1
	for id: String in adjacency:
		if positions.has(id):
			continue
		var score := 0
		for neighbor: String in adjacency[id]:
			if positions.has(neighbor):
				score += 1
		if score > selected_score:
			selected_score = score
			selected_id = id
	if selected_id.is_empty() or selected_score <= 0:
		return false
	var anchors: Array[String] = []
	for neighbor: String in adjacency[selected_id]:
		if positions.has(neighbor):
			anchors.append(neighbor)
	anchors.sort()
	var anchor: Vector2i = positions[anchors[0]]
	for direction: Vector2i in DIRECTIONS:
		var candidate := anchor + direction
		if occupied.has(candidate):
			continue
		var valid := true
		for neighbor: String in anchors:
			if not _are_neighbors(candidate, positions[neighbor]):
				valid = false
				break
		if not valid:
			continue
		positions[selected_id] = candidate
		occupied[candidate] = selected_id
		if _place_remaining(adjacency, positions, occupied):
			return true
		positions.erase(selected_id)
		occupied.erase(candidate)
	return false

static func _place_spanning_tree(adjacency: Dictionary, positions: Dictionary, occupied: Dictionary) -> bool:
	while positions.size() < adjacency.size():
		var selected_id := ""
		var anchor_id := ""
		for id: String in adjacency:
			if positions.has(id):
				continue
			for neighbor: String in adjacency[id]:
				if positions.has(neighbor):
					selected_id = id
					anchor_id = neighbor
					break
			if not selected_id.is_empty():
				break
		if selected_id.is_empty():
			return false
		var anchor: Vector2i = positions[anchor_id]
		var candidate := _find_nearest_free_cell(anchor, occupied)
		if candidate == anchor:
			return false
		positions[selected_id] = candidate
		occupied[candidate] = selected_id
	return true

static func _find_nearest_free_cell(anchor: Vector2i, occupied: Dictionary) -> Vector2i:
	for direction: Vector2i in DIRECTIONS:
		var adjacent := anchor + direction
		if not occupied.has(adjacent):
			return adjacent
	# Once the four cardinal cells are occupied, use diagonal neighbours before
	# jumping to a distant ring. This keeps high-degree hubs spatially compact.
	for diagonal: Vector2i in [Vector2i(-1, -1), Vector2i(1, -1), Vector2i(1, 1), Vector2i(-1, 1)]:
		var diagonal_cell := anchor + diagonal
		if not occupied.has(diagonal_cell):
			return diagonal_cell
	for radius in range(2, 128):
		# Stable clockwise perimeter walk. Rooms may be farther than one cell
		# from their graph parent; the corridor router connects them afterwards.
		for x in range(-radius, radius + 1):
			var north := anchor + Vector2i(x, -radius)
			if not occupied.has(north):
				return north
		for z in range(-radius + 1, radius + 1):
			var east := anchor + Vector2i(radius, z)
			if not occupied.has(east):
				return east
		for x in range(radius - 1, -radius - 1, -1):
			var south := anchor + Vector2i(x, radius)
			if not occupied.has(south):
				return south
		for z in range(radius - 1, -radius, -1):
			var west := anchor + Vector2i(-radius, z)
			if not occupied.has(west):
				return west
	return anchor

static func _build_adjacency(model: Variant) -> Dictionary:
	var result: Dictionary = {}
	for id: String in model.locations:
		result[id] = []
	for id: String in model.locations:
		var location: Dictionary = model.get_location(id)
		for raw: Variant in location.get("connections", []):
			var to_id := str(raw.get("to", "")) if typeof(raw) == TYPE_DICTIONARY else str(raw)
			if to_id.is_empty() or not result.has(to_id):
				continue
			if not result[id].has(to_id):
				result[id].append(to_id)
			if not result[to_id].has(id):
				result[to_id].append(id)
	for id: String in result:
		result[id].sort()
	return result

static func _max_degree(adjacency: Dictionary) -> int:
	var result := 0
	for id: String in adjacency:
		result = maxi(result, adjacency[id].size())
	return result

static func _cycle_rank(adjacency: Dictionary) -> int:
	var directed_edge_count := 0
	for id: String in adjacency:
		directed_edge_count += adjacency[id].size()
	return maxi(0, int(directed_edge_count / 2) - adjacency.size() + 1)

static func _are_neighbors(a: Vector2i, b: Vector2i) -> bool:
	var delta := b - a
	return absi(delta.x) + absi(delta.y) == 1

static func _find_gate_center(model: Variant, gate_id: String, centers: Dictionary) -> Variant:
	for from_id: String in model.locations:
		var location: Dictionary = model.get_location(from_id)
		for raw: Variant in location.get("connections", []):
			if typeof(raw) != TYPE_DICTIONARY:
				continue
			if str(raw.get("gate_id", "")) != gate_id:
				continue
			var to_id := str(raw.get("to", ""))
			if centers.has(from_id) and centers.has(to_id):
				return (centers[from_id] + centers[to_id]) * 0.5
	return null

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message, "layout": {}, "diagnostics": []}
