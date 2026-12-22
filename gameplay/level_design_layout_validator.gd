extends RefCounted
class_name LevelDesignLayoutValidator

const EPSILON := 0.05
const MIN_SPACE_SIZE := 3.0
const MIN_TRANSITION_WIDTH := 0.9
const MAX_TRANSITION_WIDTH := 6.0
const VALID_SIDES := ["north", "east", "south", "west"]

static func validate(design: LevelDesignModel, layout: Dictionary, start_location_id: String = "") -> Array:
	var issues: Array = []
	if design == null:
		_add(issues, "ERROR", "DESIGN_MODEL_MISSING", "Для Spatial Layout требуется LevelDesignModel.")
		return issues

	if int(layout.get("schema_version", 0)) != 1:
		_add(issues, "ERROR", "LAYOUT_SCHEMA_UNSUPPORTED", "Поддерживается Spatial Layout schema_version=1.")
	var wall_height := float(layout.get("wall_height", 3.2))
	var wall_thickness := float(layout.get("wall_thickness", 0.22))
	var floor_thickness := float(layout.get("floor_thickness", 0.28))
	if wall_height < 2.4 or wall_height > 8.0:
		_add(issues, "ERROR", "LAYOUT_WALL_HEIGHT_INVALID", "wall_height должен быть в диапазоне 2.4–8.0 м.")
	if wall_thickness < 0.08 or wall_thickness > 0.8:
		_add(issues, "ERROR", "LAYOUT_WALL_THICKNESS_INVALID", "wall_thickness должен быть в диапазоне 0.08–0.8 м.")
	if floor_thickness < 0.08 or floor_thickness > 0.8:
		_add(issues, "ERROR", "LAYOUT_FLOOR_THICKNESS_INVALID", "floor_thickness должен быть в диапазоне 0.08–0.8 м.")

	var raw_spaces: Variant = layout.get("spaces", null)
	if typeof(raw_spaces) != TYPE_ARRAY or raw_spaces.is_empty():
		_add(issues, "ERROR", "LAYOUT_SPACES_MISSING", "Spatial Layout должен содержать непустой массив spaces.")
		return issues

	var space_layouts: Dictionary = {}
	for index in range(raw_spaces.size()):
		var raw_space: Variant = raw_spaces[index]
		if typeof(raw_space) != TYPE_DICTIONARY:
			_add(issues, "ERROR", "LAYOUT_SPACE_INVALID", "spaces[%d] должно быть объектом." % index)
			continue
		var entry: Dictionary = raw_space
		var space_id := str(entry.get("space_id", ""))
		if space_id.is_empty() or not design.spaces.has(space_id):
			_add(issues, "ERROR", "LAYOUT_SPACE_UNKNOWN", "Spatial Layout содержит неизвестный space_id '%s'." % space_id)
			continue
		if space_layouts.has(space_id):
			_add(issues, "ERROR", "LAYOUT_SPACE_DUPLICATE", "Spatial Layout повторяет LevelSpace %s." % space_id)
			continue
		if not _valid_vector(entry.get("center", null), 3) or not _valid_vector(entry.get("size", null), 2):
			_add(issues, "ERROR", "LAYOUT_SPACE_GEOMETRY_INVALID", "LevelSpace %s должен иметь center [x,y,z] и size [width,depth]." % space_id)
			continue
		var raw_size: Array = entry["size"]
		var size := Vector2(float(raw_size[0]), float(raw_size[1]))
		if size.x < MIN_SPACE_SIZE or size.y < MIN_SPACE_SIZE:
			_add(issues, "ERROR", "LAYOUT_SPACE_TOO_SMALL", "LevelSpace %s меньше минимального размера %.1f м." % [space_id, MIN_SPACE_SIZE])
			continue
		space_layouts[space_id] = entry

	for space_id: String in design.spaces:
		if not space_layouts.has(space_id):
			_add(issues, "ERROR", "LAYOUT_SPACE_MISSING", "Для LevelSpace %s не задана физическая компоновка." % space_id)

	_validate_space_overlaps(space_layouts, issues)

	var raw_transitions: Variant = layout.get("transitions", null)
	if typeof(raw_transitions) != TYPE_ARRAY:
		_add(issues, "ERROR", "LAYOUT_TRANSITIONS_INVALID", "Spatial Layout должен содержать массив transitions.")
		raw_transitions = []
	var transition_layouts: Dictionary = {}
	var openings_by_space_side: Dictionary = {}
	for index in range(raw_transitions.size()):
		var raw_transition: Variant = raw_transitions[index]
		if typeof(raw_transition) != TYPE_DICTIONARY:
			_add(issues, "ERROR", "LAYOUT_TRANSITION_INVALID", "transitions[%d] должно быть объектом." % index)
			continue
		var entry: Dictionary = raw_transition
		var transition_id := str(entry.get("transition_id", ""))
		if transition_id.is_empty() or not design.transitions.has(transition_id):
			_add(issues, "ERROR", "LAYOUT_TRANSITION_UNKNOWN", "Spatial Layout содержит неизвестный transition_id '%s'." % transition_id)
			continue
		if transition_layouts.has(transition_id):
			_add(issues, "ERROR", "LAYOUT_TRANSITION_DUPLICATE", "Spatial Layout повторяет Transition %s." % transition_id)
			continue
		transition_layouts[transition_id] = entry
		var transition: Dictionary = design.transitions[transition_id]
		var from_id := str(transition.get("from_space_id", ""))
		var to_id := str(transition.get("to_space_id", ""))
		if not space_layouts.has(from_id) or not space_layouts.has(to_id):
			continue
		var from_side := str(entry.get("from_side", ""))
		var to_side := str(entry.get("to_side", ""))
		if not VALID_SIDES.has(from_side) or not VALID_SIDES.has(to_side):
			_add(issues, "ERROR", "LAYOUT_TRANSITION_SIDE_INVALID", "Transition %s должен задавать from_side и to_side из north/east/south/west." % transition_id)
			continue
		if _opposite(from_side) != to_side:
			_add(issues, "ERROR", "LAYOUT_TRANSITION_SIDES_NOT_OPPOSITE", "Transition %s: для первой версии Blockout стороны должны быть противоположными." % transition_id)
		var directionality := str(transition.get("directionality", "bidirectional"))
		if directionality != "bidirectional":
			_add(issues, "ERROR", "LAYOUT_ONE_WAY_NOT_SUPPORTED", "Blockout v0.1 пока не реализует физически односторонний Transition %s." % transition_id)
		var width := float(entry.get("width", 0.0))
		if width < MIN_TRANSITION_WIDTH or width > MAX_TRANSITION_WIDTH:
			_add(issues, "ERROR", "LAYOUT_TRANSITION_WIDTH_INVALID", "Ширина Transition %s должна быть %.1f–%.1f м." % [transition_id, MIN_TRANSITION_WIDTH, MAX_TRANSITION_WIDTH])
			continue
		var transition_height := float(entry.get("height", 2.5))
		if transition_height < 1.8 or transition_height > wall_height - 0.05:
			_add(issues, "ERROR", "LAYOUT_TRANSITION_HEIGHT_INVALID", "Высота проёма Transition %s должна быть 1.8 м или больше и не доходить до верха стены." % transition_id)
		var from_offset := float(entry.get("from_offset", 0.0))
		var to_offset := float(entry.get("to_offset", 0.0))
		if not _port_fits(space_layouts[from_id], from_side, from_offset, width):
			_add(issues, "ERROR", "LAYOUT_TRANSITION_FROM_PORT_OUTSIDE", "Порт Transition %s выходит за границы LevelSpace %s." % [transition_id, from_id])
		if not _port_fits(space_layouts[to_id], to_side, to_offset, width):
			_add(issues, "ERROR", "LAYOUT_TRANSITION_TO_PORT_OUTSIDE", "Порт Transition %s выходит за границы LevelSpace %s." % [transition_id, to_id])
		var from_port := _port_position(space_layouts[from_id], from_side, from_offset)
		var to_port := _port_position(space_layouts[to_id], to_side, to_offset)
		if from_port.distance_to(to_port) > EPSILON:
			_add(issues, "ERROR", "LAYOUT_TRANSITION_PORTS_NOT_ALIGNED", "Порты Transition %s не совпадают: расстояние %.3f м." % [transition_id, from_port.distance_to(to_port)])
		if absf(from_port.y - to_port.y) > EPSILON:
			_add(issues, "ERROR", "LAYOUT_VERTICAL_TRANSITION_UNSUPPORTED", "Transition %s меняет высоту; вертикальные переходы будут добавлены отдельным этапом." % transition_id)
		_register_opening(openings_by_space_side, from_id, from_side, from_offset, width, transition_id)
		_register_opening(openings_by_space_side, to_id, to_side, to_offset, width, transition_id)

	for transition_id: String in design.transitions:
		if not transition_layouts.has(transition_id):
			_add(issues, "ERROR", "LAYOUT_TRANSITION_MISSING", "Для Transition %s не задана физическая компоновка." % transition_id)
	_validate_opening_overlaps(openings_by_space_side, issues)
	_validate_layout_connectivity(design, transition_layouts, str(layout.get("start_space_id", "")), issues)

	_validate_anchor_positions(design, layout, space_layouts, issues)
	_validate_landmark_positions(design, layout, space_layouts, issues)
	_validate_player_spawn(design, layout, space_layouts, start_location_id, issues)
	return issues

static func _validate_space_overlaps(space_layouts: Dictionary, issues: Array) -> void:
	var ids: Array = space_layouts.keys()
	for i in range(ids.size()):
		for j in range(i + 1, ids.size()):
			var a: Dictionary = space_layouts[str(ids[i])]
			var b: Dictionary = space_layouts[str(ids[j])]
			var ac := _vector3(a["center"])
			var bc := _vector3(b["center"])
			var asize := _vector2(a["size"])
			var bsize := _vector2(b["size"])
			var overlap_x := absf(ac.x - bc.x) < (asize.x + bsize.x) * 0.5 - EPSILON
			var overlap_z := absf(ac.z - bc.z) < (asize.y + bsize.y) * 0.5 - EPSILON
			if overlap_x and overlap_z and absf(ac.y - bc.y) < 0.1:
				_add(issues, "ERROR", "LAYOUT_SPACES_OVERLAP", "LevelSpaces %s и %s пересекаются в плане." % [str(ids[i]), str(ids[j])])

static func _validate_anchor_positions(design: LevelDesignModel, layout: Dictionary, space_layouts: Dictionary, issues: Array) -> void:
	var raw_positions: Variant = layout.get("anchor_positions", {})
	if typeof(raw_positions) != TYPE_DICTIONARY:
		_add(issues, "ERROR", "LAYOUT_ANCHOR_POSITIONS_INVALID", "anchor_positions должен быть словарём.")
		return
	for placement_id: String in design.event_placements:
		var placement: Dictionary = design.event_placements[placement_id]
		var anchor_id := str(placement.get("anchor_id", ""))
		if anchor_id.is_empty():
			continue
		if not raw_positions.has(anchor_id):
			_add(issues, "ERROR", "LAYOUT_ANCHOR_POSITION_MISSING", "Для Anchor %s из EventPlacement %s не задана физическая позиция." % [anchor_id, placement_id])
			continue
		var raw_anchor: Variant = raw_positions[anchor_id]
		if typeof(raw_anchor) != TYPE_DICTIONARY or not _valid_vector(raw_anchor.get("position", null), 3):
			_add(issues, "ERROR", "LAYOUT_ANCHOR_POSITION_INVALID", "Anchor %s должен иметь position [x,y,z]." % anchor_id)
			continue
		var space_id := str(placement.get("space_id", ""))
		if not space_layouts.has(space_id):
			continue
		var center := _vector3(space_layouts[space_id]["center"])
		var size := _vector2(space_layouts[space_id]["size"])
		var pos := _vector3(raw_anchor["position"])
		if absf(pos.x - center.x) > size.x * 0.5 + EPSILON or absf(pos.z - center.z) > size.y * 0.5 + EPSILON or pos.y < center.y - 0.1 or pos.y > center.y + float(layout.get("wall_height", 3.2)):
			_add(issues, "ERROR", "LAYOUT_ANCHOR_OUTSIDE_SPACE", "Anchor %s находится вне LevelSpace %s." % [anchor_id, space_id])

static func _validate_landmark_positions(design: LevelDesignModel, layout: Dictionary, space_layouts: Dictionary, issues: Array) -> void:
	var raw_positions: Variant = layout.get("landmark_positions", {})
	if typeof(raw_positions) != TYPE_DICTIONARY:
		_add(issues, "ERROR", "LAYOUT_LANDMARK_POSITIONS_INVALID", "landmark_positions должен быть словарём.")
		return
	for landmark_id: String in design.landmarks:
		if not raw_positions.has(landmark_id):
			_add(issues, "ERROR", "LAYOUT_LANDMARK_POSITION_MISSING", "Для Landmark %s не задана физическая позиция." % landmark_id)
			continue
		var raw_position: Variant = raw_positions[landmark_id]
		if not _valid_vector(raw_position, 3):
			_add(issues, "ERROR", "LAYOUT_LANDMARK_POSITION_INVALID", "Позиция Landmark %s должна быть [x,y,z]." % landmark_id)
			continue
		var space_id := str(design.landmarks[landmark_id].get("space_id", ""))
		if not space_layouts.has(space_id):
			continue
		var center := _vector3(space_layouts[space_id]["center"])
		var size := _vector2(space_layouts[space_id]["size"])
		var pos := _vector3(raw_position)
		if absf(pos.x - center.x) > size.x * 0.5 or absf(pos.z - center.z) > size.y * 0.5:
			_add(issues, "ERROR", "LAYOUT_LANDMARK_OUTSIDE_SPACE", "Landmark %s находится вне LevelSpace %s." % [landmark_id, space_id])

static func _validate_player_spawn(design: LevelDesignModel, layout: Dictionary, space_layouts: Dictionary, start_location_id: String, issues: Array) -> void:
	var start_space_id := str(layout.get("start_space_id", ""))
	if not design.spaces.has(start_space_id):
		_add(issues, "ERROR", "LAYOUT_START_SPACE_MISSING", "start_space_id должен ссылаться на существующий LevelSpace.")
		return
	var start_space: Dictionary = design.spaces[start_space_id]
	if str(start_space.get("quest_location_id", "")) != start_location_id:
		_add(issues, "ERROR", "LAYOUT_START_SPACE_QUEST_MISMATCH", "Стартовый LevelSpace не относится к стартовой Quest Location.")
	if not space_layouts.has(start_space_id):
		return
	var spawn: Variant = layout.get("player_spawn", null)
	if not _valid_vector(spawn, 3):
		_add(issues, "ERROR", "LAYOUT_PLAYER_SPAWN_INVALID", "player_spawn должен содержать [x,y,z].")
		return
	var center := _vector3(space_layouts[start_space_id]["center"])
	var size := _vector2(space_layouts[start_space_id]["size"])
	var pos := _vector3(spawn)
	if absf(pos.x - center.x) > size.x * 0.5 - 0.35 or absf(pos.z - center.z) > size.y * 0.5 - 0.35 or pos.y < center.y or pos.y > center.y + float(layout.get("wall_height", 3.2)):
		_add(issues, "ERROR", "LAYOUT_PLAYER_SPAWN_OUTSIDE_START", "Точка появления игрока находится вне стартового LevelSpace.")

static func _validate_layout_connectivity(design: LevelDesignModel, transition_layouts: Dictionary, start_space_id: String, issues: Array) -> void:
	if not design.spaces.has(start_space_id):
		return
	var adjacency: Dictionary = {}
	for space_id: String in design.spaces:
		adjacency[space_id] = {}
	for transition_id: String in transition_layouts:
		var transition: Dictionary = design.transitions.get(transition_id, {})
		var from_id := str(transition.get("from_space_id", ""))
		var to_id := str(transition.get("to_space_id", ""))
		if adjacency.has(from_id) and adjacency.has(to_id):
			adjacency[from_id][to_id] = true
			adjacency[to_id][from_id] = true
	var visited: Dictionary = {start_space_id: true}
	var queue: Array[String] = [start_space_id]
	var head := 0
	while head < queue.size():
		var current := queue[head]
		head += 1
		var neighbors: Dictionary = adjacency[current]
		for neighbor: String in neighbors:
			if visited.has(neighbor):
				continue
			visited[neighbor] = true
			queue.append(neighbor)
	for space_id: String in design.spaces:
		if not visited.has(space_id):
			_add(issues, "ERROR", "LAYOUT_SPACE_UNREACHABLE", "LevelSpace %s физически не связан со стартовым пространством %s." % [space_id, start_space_id])

static func _register_opening(target: Dictionary, space_id: String, side: String, offset: float, width: float, transition_id: String) -> void:
	var key := "%s|%s" % [space_id, side]
	if not target.has(key):
		target[key] = []
	target[key].append({"offset": offset, "width": width, "transition_id": transition_id})

static func _validate_opening_overlaps(openings: Dictionary, issues: Array) -> void:
	for key: String in openings:
		var values: Array = openings[key]
		values.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["offset"]) < float(b["offset"]))
		for i in range(1, values.size()):
			var previous: Dictionary = values[i - 1]
			var current: Dictionary = values[i]
			var previous_end := float(previous["offset"]) + float(previous["width"]) * 0.5
			var current_start := float(current["offset"]) - float(current["width"]) * 0.5
			if current_start < previous_end - EPSILON:
				_add(issues, "ERROR", "LAYOUT_OPENINGS_OVERLAP", "Порты %s и %s накладываются на одной стороне %s." % [str(previous["transition_id"]), str(current["transition_id"]), key])

static func _port_fits(space_layout: Dictionary, side: String, offset: float, width: float) -> bool:
	var size := _vector2(space_layout["size"])
	var extent := size.x if side in ["north", "south"] else size.y
	return absf(offset) + width * 0.5 <= extent * 0.5 - 0.05

static func _port_position(space_layout: Dictionary, side: String, offset: float) -> Vector3:
	var center := _vector3(space_layout["center"])
	var size := _vector2(space_layout["size"])
	match side:
		"north": return center + Vector3(offset, 0.0, -size.y * 0.5)
		"south": return center + Vector3(offset, 0.0, size.y * 0.5)
		"east": return center + Vector3(size.x * 0.5, 0.0, offset)
		"west": return center + Vector3(-size.x * 0.5, 0.0, offset)
	return center

static func _opposite(side: String) -> String:
	match side:
		"north": return "south"
		"south": return "north"
		"east": return "west"
		"west": return "east"
	return ""

static func _valid_vector(value: Variant, count: int) -> bool:
	if typeof(value) != TYPE_ARRAY or value.size() != count:
		return false
	for component: Variant in value:
		if typeof(component) != TYPE_INT and typeof(component) != TYPE_FLOAT:
			return false
		var number := float(component)
		if number <= -100000.0 or number >= 100000.0:
			return false
	return true

static func _vector3(value: Array) -> Vector3:
	return Vector3(float(value[0]), float(value[1]), float(value[2]))

static func _vector2(value: Array) -> Vector2:
	return Vector2(float(value[0]), float(value[1]))

static func _add(issues: Array, severity: String, code: String, message: String) -> void:
	issues.append({"severity": severity, "code": code, "message": message, "entity_ids": []})
