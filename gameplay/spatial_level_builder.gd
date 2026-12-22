extends Node3D
class_name SpatialLevelBuilder

const CorridorRouter = preload("res://gameplay/spatial_corridor_router.gd")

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
	for raw: Variant in rooms_value:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var room: Dictionary = raw
		var id := str(room.get("id", ""))
		var position_value: Variant = room.get("position", [])
		var size_value: Variant = room.get("size", [])
		if id.is_empty() or not model.locations.has(id) or typeof(position_value) != TYPE_ARRAY or position_value.size() != 3 or typeof(size_value) != TYPE_ARRAY or size_value.size() != 2:
			push_error("Spatial layout: некорректное помещение " + id)
			return false
		room_centers[id] = Vector3(float(position_value[0]), float(position_value[1]), float(position_value[2]))
		room_sizes[id] = Vector2(float(size_value[0]), float(size_value[1]))

	var routing: Dictionary = CorridorRouter.plan(model, layout)
	if not bool(routing.get("ok", false)):
		for issue: Dictionary in routing.get("issues", []):
			push_error("Spatial layout: " + str(issue.get("message", "Ошибка маршрутизации.")))
		return false

	var width := float(layout.get("corridor_width", CORRIDOR_WIDTH))
	var height := float(layout.get("wall_height", WALL_HEIGHT))
	var wall_color := Color(0.27, 0.30, 0.31)
	var floor_color := Color(0.16, 0.18, 0.19)
	var openings: Dictionary = routing.get("openings", {})
	for id: String in room_centers:
		_build_room(id, room_centers[id], room_sizes[id], openings.get(id, {}), width, height, wall_color, floor_color)

	var routes: Array = routing.get("routes", [])
	for route: Dictionary in routes:
		var pieces: Array = route.get("pieces", [])
		if pieces.is_empty():
			pieces = [{"type": str(route.get("type", "corridor")), "points": route.get("points", [])}]
		for piece_index in range(pieces.size()):
			var piece: Dictionary = pieces[piece_index]
			var piece_route := {"key": str(route.get("key", "route")) + "_" + str(piece_index), "points": piece.get("points", [])}
			if str(piece.get("type", "corridor")) == "stairwell":
				_build_stairwell(piece_route, width, wall_color, floor_color)
			else:
				_build_corridor(piece_route, width, height, wall_color, floor_color)
		var gate_id := str(route.get("gate_id", ""))
		if not gate_id.is_empty():
			var gate_entity: Dictionary = model.get_entity(gate_id)
			_build_gate(gate_id, route, width, height, str(gate_entity.get("location_id", "")))

	_build_room_triggers()
	var positions: Variant = layout.get("entity_positions", {})
	if typeof(positions) == TYPE_DICTIONARY:
		entity_positions = positions
	for entity_id: String in model.entities:
		if not entity_positions.has(entity_id):
			continue
		var entity: Dictionary = model.get_entity(entity_id)
		var entity_position := _to_vector3(entity_positions[entity_id])
		if str(entity.get("type", "")) == "gate" and gate_bodies.has(entity_id):
			entity_position = gate_bodies[entity_id].position
		_build_entity(entity, entity_id, entity_position)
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

func _build_room(id: String, center: Vector3, size: Vector2, openings: Dictionary, gap: float, wall_height: float, wall_color: Color, floor_color: Color) -> void:
	_add_box("Floor_" + id, center + Vector3(0.0, -FLOOR_THICKNESS * 0.5, 0.0), Vector3(size.x, FLOOR_THICKNESS, size.y), floor_color, true)
	_build_wall(id + "_north", center + Vector3(0.0, 0.0, -size.y * 0.5), size.x, "x", openings.get("north", []), gap, wall_height, wall_color)
	_build_wall(id + "_south", center + Vector3(0.0, 0.0, size.y * 0.5), size.x, "x", openings.get("south", []), gap, wall_height, wall_color)
	_build_wall(id + "_west", center + Vector3(-size.x * 0.5, 0.0, 0.0), size.y, "z", openings.get("west", []), gap, wall_height, wall_color)
	_build_wall(id + "_east", center + Vector3(size.x * 0.5, 0.0, 0.0), size.y, "z", openings.get("east", []), gap, wall_height, wall_color)
	_add_box("CeilingLight_" + id, center + Vector3(0.0, wall_height - 0.12, 0.0), Vector3(2.0, 0.08, 0.45), Color(0.65, 0.72, 0.69), false)

func _build_wall(id: String, center: Vector3, extent: float, axis: String, raw_openings: Array, gap: float, height: float, color: Color) -> void:
	var offsets: Array = raw_openings.duplicate()
	offsets.sort()
	var cursor := -extent * 0.5
	for offset_value: Variant in offsets:
		var offset := clampf(float(offset_value), -extent * 0.5 + gap * 0.5, extent * 0.5 - gap * 0.5)
		var opening_start := offset - gap * 0.5
		var opening_end := offset + gap * 0.5
		if opening_start > cursor + 0.05:
			_wall_segment(id, center, axis, cursor, opening_start, height, color)
		cursor = maxf(cursor, opening_end)
	if cursor < extent * 0.5 - 0.05:
		_wall_segment(id, center, axis, cursor, extent * 0.5, height, color)

func _wall_segment(id: String, center: Vector3, axis: String, start: float, finish: float, height: float, color: Color) -> void:
	var length := finish - start
	if length <= 0.05:
		return
	var position := center + Vector3(0.0, height * 0.5, 0.0)
	var size: Vector3
	if axis == "x":
		position.x += (start + finish) * 0.5
		size = Vector3(length, height, WALL_THICKNESS)
	else:
		position.z += (start + finish) * 0.5
		size = Vector3(WALL_THICKNESS, height, length)
	_add_box(id + "_" + str(snappedf(start, 0.01)), position, size, color, true)

func _build_corridor(route: Dictionary, width: float, wall_height: float, wall_color: Color, floor_color: Color) -> void:
	var points: Array = route.get("points", [])
	if points.size() < 2:
		return
	var edge_name := str(route.get("key", str(route.get("from", "")) + "_" + str(route.get("to", ""))))
	for i in range(points.size() - 1):
		var a: Vector3 = points[i]
		var b: Vector3 = points[i + 1]
		var direction := Vector3(b.x - a.x, 0.0, b.z - a.z)
		var length := direction.length()
		if length < 0.1:
			continue
		var forward := direction / length
		var right := forward.cross(Vector3.UP).normalized()
		var midpoint := (a + b) * 0.5
		_add_oriented_box(
			"CorridorFloor_" + edge_name + "_" + str(i),
			midpoint + Vector3(0.0, -FLOOR_THICKNESS * 0.5, 0.0),
			Vector3(length, FLOOR_THICKNESS, width),
			floor_color.darkened(0.12),
			forward,
			true
		)
		for sign in [-1.0, 1.0]:
			var wall_start := a
			var wall_finish := b
			if i > 0:
				var previous: Vector3 = points[i - 1]
				var previous_direction := Vector2(a.x - previous.x, a.z - previous.z).normalized()
				var start_current_direction := Vector2(forward.x, forward.z)
				var start_turn := previous_direction.cross(start_current_direction)
				if absf(start_turn) > 0.01:
					var start_inner_side := signf(start_turn)
					wall_start += forward * width * 0.5 * (1.0 if sign == start_inner_side else -1.0)
			if i < points.size() - 2:
				var following: Vector3 = points[i + 2]
				var next_direction := Vector2(following.x - b.x, following.z - b.z).normalized()
				var end_current_direction := Vector2(forward.x, forward.z)
				var end_turn := end_current_direction.cross(next_direction)
				if absf(end_turn) > 0.01:
					var end_inner_side := signf(end_turn)
					wall_finish += forward * width * 0.5 * (-1.0 if sign == end_inner_side else 1.0)
			var wall_length := Vector2(wall_finish.x - wall_start.x, wall_finish.z - wall_start.z).length()
			if wall_length < 0.05:
				continue
			var wall_midpoint := (wall_start + wall_finish) * 0.5
			var wall_position = wall_midpoint + Vector3(0.0, wall_height * 0.5, 0.0) + right * sign * width * 0.5
			_add_oriented_box(
				"CorridorWall_" + edge_name + "_" + str(i) + "_" + str(sign),
				wall_position,
				Vector3(wall_length, wall_height, WALL_THICKNESS),
				wall_color.darkened(0.08),
				forward,
				true
			)
	# A square floor pad at each route bend closes the outside corner and keeps
	# the walkable surface continuous for a capsule collider.
	for i in range(1, points.size() - 1):
		var corner: Vector3 = points[i]
		_add_box(
			"CorridorCorner_" + edge_name + "_" + str(i),
			corner + Vector3(0.0, -FLOOR_THICKNESS * 0.5, 0.0),
			Vector3(width + 0.12, FLOOR_THICKNESS, width + 0.12),
			floor_color.darkened(0.12),
			true
		)

func _build_stairwell(route: Dictionary, width: float, wall_color: Color, floor_color: Color) -> void:
	var points: Array = route.get("points", [])
	if points.size() < 2:
		return
	var edge_name := str(route.get("key", "link"))
	for i in range(points.size() - 1):
		var start: Vector3 = points[i]
		var finish: Vector3 = points[i + 1]
		var delta := finish - start
		var length := delta.length()
		if length < 0.1:
			continue
		var forward3 := delta / length
		# With this right-handed basis, forward.cross(UP) gives the side axis
		# for both ascent and descent. Flipping it on descent would invert the
		# local up axis and put the ramp's top face underneath the route.
		var side3 := forward3.cross(Vector3.UP).normalized()
		var up3 := side3.cross(forward3).normalized()
		var stair_basis := Basis(forward3, up3, side3)
		var midpoint := (start + finish) * 0.5
		var tread_thickness := 0.22
		_add_box_basis(
			"StairRamp_" + edge_name + "_" + str(i),
			midpoint - up3 * (tread_thickness * 0.5),
			Vector3(length, tread_thickness, width),
			floor_color.darkened(0.08),
			true,
			stair_basis
		)

		var tread_count := maxi(2, int(ceil(length / 0.65)))
		for tread_index in range(tread_count):
			var t := (float(tread_index) + 0.5) / float(tread_count)
			var tread_position := start.lerp(finish, t) + up3 * 0.035
			_add_box_basis(
				"StairTread_" + edge_name + "_" + str(i) + "_" + str(tread_index),
				tread_position,
				Vector3(length / float(tread_count) * 0.9, 0.05, width * 0.98),
				floor_color.lightened(0.1),
				false,
				stair_basis
			)

		for sign in [-1.0, 1.0]:
			var rail_position = midpoint + up3 * 0.52 + side3 * sign * (width * 0.5 + 0.08)
			_add_box_basis(
				"StairRail_" + edge_name + "_" + str(i) + "_" + str(sign),
				rail_position,
				Vector3(length, 1.0, 0.12),
				wall_color,
				true,
				stair_basis
			)

	# Router supplies one straight flight only. Horizontal approaches provide
	# flat lower and upper landings without overlapping room floors.

func _build_gate(id: String, route: Dictionary, width: float, height: float, gate_room_id: String) -> void:
	var points: Array = route.get("points", [])
	if points.size() < 2:
		return
	var gate_position := Vector3.ZERO
	var forward := Vector3.ZERO
	if str(route.get("type", "corridor")) == "stairwell":
		var start: Vector3 = points[0]
		var finish: Vector3 = points[-1]
		var gate_at_start := gate_room_id == str(route.get("from", ""))
		var gate_at_finish := gate_room_id == str(route.get("to", ""))
		var endpoint: Vector3
		var adjacent: Vector3
		if gate_at_start or (not gate_at_finish and start.y <= finish.y):
			endpoint = start
			adjacent = points[1]
		else:
			endpoint = finish
			adjacent = points[points.size() - 2]
		forward = Vector3(adjacent.x - endpoint.x, 0.0, adjacent.z - endpoint.z).normalized()
		gate_position = endpoint + forward * 0.55 + Vector3.UP * height * 0.5
	else:
		var best_segment_length := -1.0
		for i in range(points.size() - 1):
			var a: Vector3 = points[i]
			var b: Vector3 = points[i + 1]
			var segment_length := Vector2(b.x - a.x, b.z - a.z).length()
			if segment_length > best_segment_length:
				best_segment_length = segment_length
				gate_position = a.lerp(b, 0.5) + Vector3.UP * height * 0.5
				forward = Vector3(b.x - a.x, 0.0, b.z - a.z).normalized()
	if forward.length() < 0.001:
		return

	var body := StaticBody3D.new()
	body.name = "Gate_" + id
	body.transform = Transform3D(_flat_basis(forward), gate_position)
	var box_size := Vector3(0.35, height - 0.1, width - 0.2)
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
	gate_bodies[id] = body

func _build_room_triggers() -> void:
	for id: String in room_centers:
		var area := Area3D.new()
		area.name = "RoomTrigger_" + id
		area.position = room_centers[id] + Vector3(0.0, 0.1, 0.0)
		area.collision_layer = 0
		area.collision_mask = 1
		var node := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		var size: Vector2 = room_sizes[id]
		shape.size = Vector3(size.x - 0.8, 3.0, size.y - 0.8)
		node.shape = shape
		area.add_child(node)
		area.set_meta("location_id", id)
		add_child(area)
		room_areas[id] = area

func _build_entity(entity: Dictionary, id: String, position: Vector3) -> void:
	var area := Area3D.new()
	area.name = "Entity_" + id
	area.position = position
	area.collision_layer = 2
	area.collision_mask = 0
	var shape_node := CollisionShape3D.new()
	var shape := SphereShape3D.new()
	shape.radius = 1.1
	shape_node.shape = shape
	area.add_child(shape_node)
	var kind := str(entity.get("type", ""))
	var visual_size := Vector3(0.55, 0.16, 0.38)
	if kind == "gate":
		visual_size = Vector3(0.5, 0.5, 0.25)
	elif kind == "mechanism":
		visual_size = Vector3(0.9, 1.35, 0.22)
	elif kind == "objective":
		visual_size = Vector3(0.65, 0.12, 0.45)
	area.add_child(_make_box_mesh(visual_size, _entity_color(kind)))
	var label := Label3D.new()
	label.text = str(entity.get("name", id))
	label.position.y = 0.85
	label.font_size = 28
	label.pixel_size = 0.004
	label.modulate = Color(0.85, 0.9, 0.88)
	area.add_child(label)
	area.set_meta("entity_id", id)
	add_child(area)
	entity_areas[id] = area

func _entity_color(kind: String) -> Color:
	if kind.begins_with("item_"):
		return Color(0.22, 0.72, 0.85)
	match kind:
		"gate": return Color(0.72, 0.32, 0.24)
		"mechanism": return Color(0.35, 0.56, 0.48)
		"objective": return Color(0.78, 0.74, 0.58)
		_: return Color(0.65, 0.68, 0.7)

func _to_vector3(value: Variant) -> Vector3:
	if typeof(value) == TYPE_ARRAY and value.size() == 3:
		return Vector3(float(value[0]), float(value[1]), float(value[2]))
	return Vector3.ZERO

func _flat_basis(forward: Vector3) -> Basis:
	var f := Vector3(forward.x, 0.0, forward.z).normalized()
	var r := f.cross(Vector3.UP).normalized()
	return Basis(f, Vector3.UP, r)

func _add_oriented_box(id: String, position: Vector3, size: Vector3, color: Color, forward: Vector3, collision: bool) -> Node3D:
	return _add_box_basis(id, position, size, color, collision, _flat_basis(forward))

func _add_box_basis(id: String, position: Vector3, size: Vector3, color: Color, collision: bool, basis: Basis) -> Node3D:
	var root := Node3D.new()
	root.name = id
	root.transform = Transform3D(basis, position)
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
	return root

func _add_box(id: String, position: Vector3, size: Vector3, color: Color, collision: bool) -> Node3D:
	return _add_box_basis(id, position, size, color, collision, Basis.IDENTITY)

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
