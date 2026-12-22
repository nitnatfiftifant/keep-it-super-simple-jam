extends Node3D
class_name SpatialLevelBuilder

const WALL_HEIGHT := 3.2
const WALL_THICKNESS := 0.35
const FLOOR_THICKNESS := 0.4
const CORRIDOR_WIDTH := 2.7

var room_areas: Dictionary = {}
var entity_areas: Dictionary = {}
var gate_bodies: Dictionary = {}
var room_centers: Dictionary = {}
var room_sizes: Dictionary = {}
var entity_positions: Dictionary = {}

func build(model: Variant, layout: Dictionary) -> bool:
	_clear_state()
	var rooms_value: Variant = layout.get("rooms", [])
	if typeof(rooms_value) != TYPE_ARRAY or rooms_value.is_empty():
		push_error("Spatial layout: rooms должен быть непустым массивом.")
		return false
	for raw_room: Variant in rooms_value:
		if typeof(raw_room) != TYPE_DICTIONARY:
			continue
		var room: Dictionary = raw_room
		var room_id := str(room.get("id", ""))
		if room_id.is_empty() or not model.locations.has(room_id):
			push_error("Spatial layout: неизвестная локация " + room_id)
			return false
		var p: Array = room.get("position", [0, 0, 0])
		var s: Array = room.get("size", [10, 10])
		if p.size() != 3 or s.size() != 2 or float(s[0]) < 4.0 or float(s[1]) < 4.0:
			push_error("Spatial layout: некорректные position/size для " + room_id)
			return false
		room_centers[room_id] = Vector3(float(p[0]), float(p[1]), float(p[2]))
		room_sizes[room_id] = Vector2(float(s[0]), float(s[1]))
	var corridor_width := float(layout.get("corridor_width", CORRIDOR_WIDTH))
	var wall_height := float(layout.get("wall_height", WALL_HEIGHT))
	var wall_color := Color(0.27, 0.30, 0.31)
	var floor_color := Color(0.16, 0.18, 0.19)
	var openings: Dictionary = {}
	var connections: Array = _unique_connections(model)
	for edge: Dictionary in connections:
		var a := str(edge["from"])
		var b := str(edge["to"])
		if not room_centers.has(a) or not room_centers.has(b):
			push_error("Spatial layout: отсутствует помещение для перехода %s -> %s" % [a, b])
			return false
		var delta: Vector3 = room_centers[b] - room_centers[a]
		if absf(delta.x) > 0.01 and absf(delta.z) > 0.01:
			push_error("Пока поддерживаются только прямые переходы по X/Z: %s -> %s" % [a, b])
			return false
		var side_a := _side_from_delta(delta)
		var side_b := _opposite(side_a)
		if not openings.has(a): openings[a] = []
		if not openings.has(b): openings[b] = []
		openings[a].append(side_a)
		openings[b].append(side_b)
	for room_id: String in room_centers:
		_build_room(room_id, room_centers[room_id], room_sizes[room_id], openings.get(room_id, []), corridor_width, wall_height, wall_color, floor_color)
	for edge: Dictionary in connections:
		_build_corridor(edge, room_centers, room_sizes, corridor_width, wall_height, wall_color, floor_color)
		var gate_id := str(edge.get("gate_id", ""))
		if not gate_id.is_empty():
			_build_gate(gate_id, edge, room_centers, room_sizes, corridor_width, wall_height)
	_build_room_triggers()
	var positions_value: Variant = layout.get("entity_positions", {})
	if typeof(positions_value) == TYPE_DICTIONARY:
		entity_positions = positions_value
	for entity_id: String in model.entities:
		if entity_positions.has(entity_id):
			_build_entity(model.get_entity(entity_id), entity_id, _to_vector3(entity_positions[entity_id]))
	return true

func _clear_state() -> void:
	for child in get_children():
		child.queue_free()
	room_areas.clear()
	entity_areas.clear()
	gate_bodies.clear()
	room_centers.clear()
	room_sizes.clear()
	entity_positions.clear()

func _unique_connections(model: Variant) -> Array:
	var result: Array = []
	var seen: Dictionary = {}
	for from_id: String in model.locations:
		var location: Dictionary = model.get_location(from_id)
		for raw: Variant in location.get("connections", []):
			var connection: Dictionary = {"to": str(raw)} if typeof(raw) == TYPE_STRING else raw
			var to_id := str(connection.get("to", ""))
			if to_id.is_empty(): continue
			var key := "|".join([from_id, to_id] if from_id < to_id else [to_id, from_id])
			if seen.has(key): continue
			seen[key] = true
			var reverse: Dictionary = model.get_connection(to_id, from_id)
			var merged := connection.duplicate(true)
			if not merged.has("gate_id") and not reverse.is_empty():
				merged["gate_id"] = reverse.get("gate_id", "")
			merged["from"] = from_id
			merged["to"] = to_id
			result.append(merged)
	return result

func _side_from_delta(delta: Vector3) -> String:
	if absf(delta.x) >= absf(delta.z): return "east" if delta.x > 0.0 else "west"
	return "south" if delta.z > 0.0 else "north"

func _opposite(side: String) -> String:
	match side:
		"east": return "west"
		"west": return "east"
		"north": return "south"
		_: return "north"

func _build_room(room_id: String, center: Vector3, size: Vector2, openings: Array, corridor_width: float, wall_height: float, wall_color: Color, floor_color: Color) -> void:
	_add_box("Floor_" + room_id, center + Vector3(0, -FLOOR_THICKNESS * 0.5, 0), Vector3(size.x, FLOOR_THICKNESS, size.y), floor_color, true)
	var half_x := size.x * 0.5
	var half_z := size.y * 0.5
	var gap := corridor_width
	for side in ["north", "south"]:
		var z := -half_z if side == "north" else half_z
		if openings.has(side):
			var segment := (size.x - gap) * 0.5
			_add_box(room_id + "_" + side + "_a", center + Vector3(-(gap + segment) * 0.5, wall_height * 0.5, z), Vector3(segment, wall_height, WALL_THICKNESS), wall_color, true)
			_add_box(room_id + "_" + side + "_b", center + Vector3((gap + segment) * 0.5, wall_height * 0.5, z), Vector3(segment, wall_height, WALL_THICKNESS), wall_color, true)
		else:
			_add_box(room_id + "_" + side, center + Vector3(0, wall_height * 0.5, z), Vector3(size.x, wall_height, WALL_THICKNESS), wall_color, true)
	for side in ["west", "east"]:
		var x := -half_x if side == "west" else half_x
		if openings.has(side):
			var segment := (size.y - gap) * 0.5
			_add_box(room_id + "_" + side + "_a", center + Vector3(x, wall_height * 0.5, -(gap + segment) * 0.5), Vector3(WALL_THICKNESS, wall_height, segment), wall_color, true)
			_add_box(room_id + "_" + side + "_b", center + Vector3(x, wall_height * 0.5, (gap + segment) * 0.5), Vector3(WALL_THICKNESS, wall_height, segment), wall_color, true)
		else:
			_add_box(room_id + "_" + side, center + Vector3(x, wall_height * 0.5, 0), Vector3(WALL_THICKNESS, wall_height, size.y), wall_color, true)
	_add_box("CeilingLight_" + room_id, center + Vector3(0, wall_height - 0.12, 0), Vector3(2.0, 0.08, 0.45), Color(0.65, 0.72, 0.69), false)

func _build_corridor(edge: Dictionary, centers: Dictionary, sizes: Dictionary, width: float, wall_height: float, wall_color: Color, floor_color: Color) -> void:
	var a: Vector3 = centers[edge["from"]]
	var b: Vector3 = centers[edge["to"]]
	var delta := b - a
	var horizontal := absf(delta.x) > 0.01
	var length := absf(delta.x) - (float(sizes[edge["from"]].x) + float(sizes[edge["to"]].x)) * 0.5 if horizontal else absf(delta.z) - (float(sizes[edge["from"]].y) + float(sizes[edge["to"]].y)) * 0.5
	length = maxf(length, 0.2)
	var midpoint := (a + b) * 0.5
	var floor_size := Vector3(length, FLOOR_THICKNESS, width) if horizontal else Vector3(width, FLOOR_THICKNESS, length)
	_add_box("CorridorFloor_" + str(edge["from"]) + "_" + str(edge["to"]), midpoint + Vector3(0, -FLOOR_THICKNESS * 0.5, 0), floor_size, floor_color.darkened(0.12), true)
	var wall_size := Vector3(length, wall_height, WALL_THICKNESS) if horizontal else Vector3(WALL_THICKNESS, wall_height, length)
	# Высота задаётся отдельно и одинаково для обеих стен. В offset остаётся только боковое смещение.
	var side_offset := Vector3(0, 0, width * 0.5) if horizontal else Vector3(width * 0.5, 0, 0)
	var wall_center := midpoint + Vector3(0, wall_height * 0.5, 0)
	_add_box("CorridorWallA_" + str(edge["from"]) + "_" + str(edge["to"]), wall_center + side_offset, wall_size, wall_color.darkened(0.08), true)
	_add_box("CorridorWallB_" + str(edge["from"]) + "_" + str(edge["to"]), wall_center - side_offset, wall_size, wall_color.darkened(0.08), true)

func _build_gate(gate_id: String, edge: Dictionary, centers: Dictionary, sizes: Dictionary, width: float, wall_height: float) -> void:
	var a: Vector3 = centers[edge["from"]]
	var b: Vector3 = centers[edge["to"]]
	var midpoint := (a + b) * 0.5
	var horizontal := absf(b.x - a.x) > 0.01
	var body := StaticBody3D.new()
	body.name = "Gate_" + gate_id
	body.position = midpoint + Vector3(0, wall_height * 0.5, 0)
	var box_size := Vector3(width - 0.2, wall_height - 0.1, 0.35) if horizontal else Vector3(0.35, wall_height - 0.1, width - 0.2)
	var shape_node := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = box_size
	shape_node.shape = shape
	body.add_child(shape_node)
	var mesh_node := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = box_size
	mesh_node.mesh = mesh
	mesh_node.material_override = _material(Color(0.42, 0.20, 0.17))
	body.add_child(mesh_node)
	add_child(body)
	gate_bodies[gate_id] = body

func _build_room_triggers() -> void:
	for room_id: String in room_centers:
		var area := Area3D.new()
		area.name = "RoomTrigger_" + room_id
		area.position = room_centers[room_id] + Vector3(0, 0.1, 0)
		area.collision_layer = 0
		area.collision_mask = 1
		var shape_node := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		var size: Vector2 = room_sizes[room_id]
		shape.size = Vector3(size.x - 0.8, 3.0, size.y - 0.8)
		shape_node.shape = shape
		area.add_child(shape_node)
		area.set_meta("location_id", room_id)
		add_child(area)
		room_areas[room_id] = area

func _build_entity(entity: Dictionary, entity_id: String, position: Vector3) -> void:
	var area := Area3D.new()
	area.name = "Entity_" + entity_id
	area.position = position
	area.collision_layer = 2
	area.collision_mask = 0
	var shape_node := CollisionShape3D.new()
	var shape := SphereShape3D.new()
	shape.radius = 1.1
	shape_node.shape = shape
	area.add_child(shape_node)
	var color := _entity_color(str(entity.get("type", "")))
	var visual_size := Vector3(0.55, 0.16, 0.38)
	if str(entity.get("type", "")) == "gate": visual_size = Vector3(0.5, 0.5, 0.25)
	elif str(entity.get("type", "")) == "mechanism": visual_size = Vector3(0.9, 1.35, 0.22)
	elif str(entity.get("type", "")) == "objective": visual_size = Vector3(0.65, 0.12, 0.45)
	var visual := _make_box_mesh(visual_size, color)
	area.add_child(visual)
	var label := Label3D.new()
	label.text = str(entity.get("name", entity_id))
	label.position.y = 0.85
	label.font_size = 28
	label.pixel_size = 0.004
	label.modulate = Color(0.85, 0.9, 0.88)
	area.add_child(label)
	area.set_meta("entity_id", entity_id)
	add_child(area)
	entity_areas[entity_id] = area

func _entity_color(entity_type: String) -> Color:
	if entity_type.begins_with("item_"): return Color(0.22, 0.72, 0.85)
	match entity_type:
		"gate": return Color(0.72, 0.32, 0.24)
		"mechanism": return Color(0.35, 0.56, 0.48)
		"objective": return Color(0.78, 0.74, 0.58)
		_: return Color(0.65, 0.68, 0.7)

func _to_vector3(value: Variant) -> Vector3:
	if typeof(value) == TYPE_ARRAY and value.size() == 3:
		return Vector3(float(value[0]), float(value[1]), float(value[2]))
	return Vector3.ZERO

func _add_box(label: String, position: Vector3, size: Vector3, color: Color, collision: bool) -> void:
	var root := Node3D.new()
	root.name = label
	root.position = position
	var mesh_instance := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh_instance.mesh = mesh
	mesh_instance.material_override = _material(color)
	root.add_child(mesh_instance)
	if collision:
		var body := StaticBody3D.new()
		var shape_node := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = size
		shape_node.shape = shape
		body.add_child(shape_node)
		root.add_child(body)
	add_child(root)

func _make_box_mesh(size: Vector3, color: Color) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	instance.mesh = mesh
	instance.material_override = _material(color)
	return instance

func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.92
	return material
