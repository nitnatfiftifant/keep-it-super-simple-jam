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
		push_error("Spatial layout: rooms должен быть непустым массивом."); return false
	for raw: Variant in rooms_value:
		if typeof(raw) != TYPE_DICTIONARY: continue
		var room: Dictionary = raw
		var id := str(room.get("id", "")); var p: Variant = room.get("position", []); var s: Variant = room.get("size", [])
		if id.is_empty() or not model.locations.has(id) or typeof(p) != TYPE_ARRAY or p.size() != 3 or typeof(s) != TYPE_ARRAY or s.size() != 2:
			push_error("Spatial layout: некорректное помещение " + id); return false
		room_centers[id] = Vector3(float(p[0]), float(p[1]), float(p[2]))
		room_sizes[id] = Vector2(float(s[0]), float(s[1]))

	var width := float(layout.get("corridor_width", CORRIDOR_WIDTH)); var height := float(layout.get("wall_height", WALL_HEIGHT))
	var wall_color := Color(0.27, 0.30, 0.31); var floor_color := Color(0.16, 0.18, 0.19)
	var connections := _unique_connections(model)
	var side_edges: Dictionary = {}
	for edge: Dictionary in connections:
		var a_id := str(edge["from"]); var b_id := str(edge["to"])
		if not room_centers.has(a_id) or not room_centers.has(b_id):
			push_error("Spatial layout: нет помещения для ребра %s -> %s" % [a_id, b_id]); return false
		var delta: Vector3 = room_centers[b_id] - room_centers[a_id]
		var side_a := _side_from_delta(delta); var side_b := _opposite(side_a)
		edge["side_a"] = side_a; edge["side_b"] = side_b
		_register_side_edge(side_edges, a_id, side_a, edge, true)
		_register_side_edge(side_edges, b_id, side_b, edge, false)
	_assign_port_offsets(side_edges, connections, width)

	var openings: Dictionary = {}
	for room_id: String in side_edges:
		openings[room_id] = {}
		for side: String in side_edges[room_id]:
			openings[room_id][side] = []
			for item: Dictionary in side_edges[room_id][side]:
				var edge: Dictionary = item["edge"]
				var offset := float(edge["from_offset"]) if bool(item["is_from"]) else float(edge["to_offset"])
				openings[room_id][side].append(offset)
	for id: String in room_centers:
		_build_room(id, room_centers[id], room_sizes[id], openings.get(id, {}), width, height, wall_color, floor_color)
	for edge: Dictionary in connections:
		var points := _edge_endpoints(edge)
		_build_corridor(edge, points[0], points[1], width, height, wall_color, floor_color)
		var gate_id := str(edge.get("gate_id", ""))
		if not gate_id.is_empty(): _build_gate(gate_id, edge, points[0], points[1], width, height)
	_build_room_triggers()
	var positions: Variant = layout.get("entity_positions", {})
	if typeof(positions) == TYPE_DICTIONARY: entity_positions = positions
	for entity_id: String in model.entities:
		if entity_positions.has(entity_id):
			var entity: Dictionary = model.get_entity(entity_id)
			var entity_position := _to_vector3(entity_positions[entity_id])
			if str(entity.get("type", "")) == "gate" and gate_bodies.has(entity_id):
				entity_position = gate_bodies[entity_id].position
			_build_entity(entity, entity_id, entity_position)
	return true

func _clear_state() -> void:
	for child in get_children(): child.queue_free()
	room_areas.clear(); entity_areas.clear(); gate_bodies.clear(); room_centers.clear(); room_sizes.clear(); entity_positions.clear()

func _unique_connections(model: Variant) -> Array:
	var result: Array = []; var seen: Dictionary = {}
	for from_id: String in model.locations:
		var location: Dictionary = model.get_location(from_id)
		for raw: Variant in location.get("connections", []):
			var connection: Dictionary = {"to": str(raw)} if typeof(raw) == TYPE_STRING else raw
			if typeof(connection) != TYPE_DICTIONARY: continue
			var to_id := str(connection.get("to", "")); if to_id.is_empty(): continue
			var key := "|".join([from_id, to_id] if from_id < to_id else [to_id, from_id])
			if seen.has(key): continue
			seen[key] = true
			var merged := connection.duplicate(true); var reverse: Dictionary = model.get_connection(to_id, from_id)
			if not merged.has("gate_id") and not reverse.is_empty(): merged["gate_id"] = reverse.get("gate_id", "")
			merged["from"] = from_id; merged["to"] = to_id; result.append(merged)
	return result

func _register_side_edge(map: Dictionary, room_id: String, side: String, edge: Dictionary, is_from: bool) -> void:
	if not map.has(room_id): map[room_id] = {}
	if not map[room_id].has(side): map[room_id][side] = []
	map[room_id][side].append({"key": str(edge["from"]) + "|" + str(edge["to"]), "edge": edge, "is_from": is_from})

func _assign_port_offsets(side_edges: Dictionary, edges: Array, width: float) -> void:
	for room_id: String in side_edges:
		for side: String in side_edges[room_id]:
			var items: Array = side_edges[room_id][side]
			items.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return str(a["key"]) < str(b["key"]))
			var extent: float = room_sizes[room_id].x if side == "north" or side == "south" else room_sizes[room_id].y
			var spacing := minf(width + 0.45, (extent - width) / maxf(float(items.size() - 1), 1.0))
			for i in range(items.size()):
				var offset := (float(i) - (float(items.size()) - 1.0) * 0.5) * spacing
				var edge: Dictionary = items[i]["edge"]
				if bool(items[i]["is_from"]): edge["from_offset"] = offset
				else: edge["to_offset"] = offset

func _side_from_delta(delta: Vector3) -> String:
	if absf(delta.x) >= absf(delta.z): return "east" if delta.x > 0.0 else "west"
	return "south" if delta.z > 0.0 else "north"

func _opposite(side: String) -> String:
	match side:
		"east": return "west"
		"west": return "east"
		"north": return "south"
		_: return "north"

func _edge_endpoints(edge: Dictionary) -> Array:
	var a_id := str(edge["from"]); var b_id := str(edge["to"])
	var a: Vector3 = room_centers[a_id]; var b: Vector3 = room_centers[b_id]
	var side_a := str(edge["side_a"]); var side_b := str(edge["side_b"])
	var ao := float(edge.get("from_offset", 0.0)); var bo := float(edge.get("to_offset", 0.0))
	var pa := a; var pb := b
	match side_a:
		"east": pa.x += room_sizes[a_id].x * 0.5; pa.z += ao
		"west": pa.x -= room_sizes[a_id].x * 0.5; pa.z += ao
		"north": pa.z -= room_sizes[a_id].y * 0.5; pa.x += ao
		"south": pa.z += room_sizes[a_id].y * 0.5; pa.x += ao
	match side_b:
		"east": pb.x += room_sizes[b_id].x * 0.5; pb.z += bo
		"west": pb.x -= room_sizes[b_id].x * 0.5; pb.z += bo
		"north": pb.z -= room_sizes[b_id].y * 0.5; pb.x += bo
		"south": pb.z += room_sizes[b_id].y * 0.5; pb.x += bo
	return [pa, pb]

func _build_room(id: String, center: Vector3, size: Vector2, openings: Dictionary, gap: float, wall_height: float, wall_color: Color, floor_color: Color) -> void:
	_add_box("Floor_" + id, center + Vector3(0, -FLOOR_THICKNESS * 0.5, 0), Vector3(size.x, FLOOR_THICKNESS, size.y), floor_color, true)
	_build_wall(id + "_north", center + Vector3(0, 0, -size.y * 0.5), size.x, "x", openings.get("north", []), gap, wall_height, wall_color)
	_build_wall(id + "_south", center + Vector3(0, 0, size.y * 0.5), size.x, "x", openings.get("south", []), gap, wall_height, wall_color)
	_build_wall(id + "_west", center + Vector3(-size.x * 0.5, 0, 0), size.y, "z", openings.get("west", []), gap, wall_height, wall_color)
	_build_wall(id + "_east", center + Vector3(size.x * 0.5, 0, 0), size.y, "z", openings.get("east", []), gap, wall_height, wall_color)
	_add_box("CeilingLight_" + id, center + Vector3(0, wall_height - 0.12, 0), Vector3(2.0, 0.08, 0.45), Color(0.65, 0.72, 0.69), false)

func _build_wall(id: String, center: Vector3, extent: float, axis: String, raw_openings: Array, gap: float, height: float, color: Color) -> void:
	var offsets: Array = raw_openings.duplicate(); offsets.sort()
	var cursor := -extent * 0.5
	for offset_value: Variant in offsets:
		var offset := clampf(float(offset_value), -extent * 0.5 + gap * 0.5, extent * 0.5 - gap * 0.5)
		var opening_start := offset - gap * 0.5; var opening_end := offset + gap * 0.5
		if opening_start > cursor + 0.05: _wall_segment(id, center, axis, cursor, opening_start, height, color)
		cursor = maxf(cursor, opening_end)
	if cursor < extent * 0.5 - 0.05: _wall_segment(id, center, axis, cursor, extent * 0.5, height, color)

func _wall_segment(id: String, center: Vector3, axis: String, start: float, finish: float, height: float, color: Color) -> void:
	var length := finish - start; var pos := center + Vector3(0, height * 0.5, 0)
	var size: Vector3
	if axis == "x": pos.x += (start + finish) * 0.5; size = Vector3(length, height, WALL_THICKNESS)
	else: pos.z += (start + finish) * 0.5; size = Vector3(WALL_THICKNESS, height, length)
	_add_box(id + "_" + str(snappedf(start, 0.01)), pos, size, color, true)

func _build_corridor(edge: Dictionary, a: Vector3, b: Vector3, width: float, wall_height: float, wall_color: Color, floor_color: Color) -> void:
	var horizontal := Vector3(b.x - a.x, 0.0, b.z - a.z)
	var horizontal_length := horizontal.length()
	if horizontal_length < 0.2:
		return
	var flat_forward := horizontal.normalized()
	var right := flat_forward.cross(Vector3.UP).normalized()
	var midpoint := (a + b) * 0.5
	var vertical := absf(b.y - a.y) > 0.01
	var edge_name := str(edge["from"]) + "_" + str(edge["to"])
	if vertical:
		# Extend the stair run into both rooms. This gives a much gentler slope
		# and creates flat transitions instead of starting the climb at the wall.
		const LANDING_EXTENSION := 2.0
		var stair_start := a - flat_forward * LANDING_EXTENSION
		var stair_end := b + flat_forward * LANDING_EXTENSION
		var stair_delta := stair_end - stair_start
		var stair_length := stair_delta.length()
		if stair_length < 0.2:
			return
		var forward3 := stair_delta.normalized()
		var side3 := forward3.cross(Vector3.UP).normalized()
		var up3 := side3.cross(forward3).normalized()
		var stair_basis := Basis(forward3, up3, side3)
		var stair_midpoint := (stair_start + stair_end) * 0.5
		# One continuous collision ramp carries the player. Individual treads are
		# visual only, so the character capsule cannot catch on every stair edge.
		_add_box_basis(
			"StairRamp_" + edge_name,
			stair_midpoint - up3 * 0.13,
			Vector3(stair_length, 0.26, width),
			floor_color.darkened(0.08),
			true,
			stair_basis
		)
		var rise := absf(stair_delta.y)
		var tread_count := maxi(8, int(ceil(stair_length / 0.55)))
		for i in range(tread_count):
			var t := (float(i) + 0.5) / float(tread_count)
			var tread_pos := stair_start.lerp(stair_end, t) + Vector3.UP * 0.025
			_add_oriented_box(
				"StairTread_" + edge_name + "_" + str(i),
				tread_pos,
				Vector3(stair_length / float(tread_count) * 0.92, 0.06, width * 0.98),
				floor_color.lightened(0.10),
				flat_forward,
				false
			)
		# Side rails follow the actual 3D slope and are offset along its local Z.
		for sign in [-1.0, 1.0]:
			var rail_pos = stair_midpoint + up3 * 0.48 + side3 * sign * (width * 0.5 + 0.06)
			_add_box_basis(
				"StairRail_" + edge_name + "_" + str(sign),
				rail_pos,
				Vector3(stair_length, 0.9, 0.12),
				wall_color,
				true,
				stair_basis
			)
		# Flat landing pads bridge the ramp into each room floor.
		_add_oriented_box(
			"StairLandingA_" + edge_name,
			stair_start + Vector3(0.0, -FLOOR_THICKNESS * 0.5, 0.0),
			Vector3(LANDING_EXTENSION + 0.25, FLOOR_THICKNESS, width),
			floor_color,
			flat_forward,
			true
		)
		_add_oriented_box(
			"StairLandingB_" + edge_name,
			stair_end + Vector3(0.0, -FLOOR_THICKNESS * 0.5, 0.0),
			Vector3(LANDING_EXTENSION + 0.25, FLOOR_THICKNESS, width),
			floor_color,
			flat_forward,
			true
		)
	else:
		_add_oriented_box("CorridorFloor_" + edge_name, midpoint + Vector3(0.0, -FLOOR_THICKNESS * 0.5, 0.0), Vector3(horizontal_length, FLOOR_THICKNESS, width), floor_color.darkened(0.12), flat_forward, true)
		for sign in [-1.0, 1.0]:
			var wall_pos = midpoint + Vector3(0.0, wall_height * 0.5, 0.0) + right * sign * width * 0.5
			_add_oriented_box("CorridorWall_" + edge_name + "_" + str(sign), wall_pos, Vector3(horizontal_length, wall_height, WALL_THICKNESS), wall_color.darkened(0.08), flat_forward, true)

func _build_gate(id: String, edge: Dictionary, a: Vector3, b: Vector3, width: float, height: float) -> void:
	var horizontal := Vector3(b.x - a.x, 0.0, b.z - a.z)
	if horizontal.length() < 0.001:
		return
	var forward := horizontal.normalized()
	var vertical_connection := absf(b.y - a.y) > 0.01
	# A gate on a stair connection belongs at the lower landing, never halfway
	# up the slope. Horizontal gates remain centered in their corridor.
	var gate_base := (a + b) * 0.5
	if vertical_connection:
		gate_base = a if a.y <= b.y else b
	var gate_position := gate_base + Vector3(0.0, height * 0.5, 0.0)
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
		var area := Area3D.new(); area.name = "RoomTrigger_" + id; area.position = room_centers[id] + Vector3(0, 0.1, 0)
		area.collision_layer = 0; area.collision_mask = 1
		var node := CollisionShape3D.new(); var shape := BoxShape3D.new(); var size: Vector2 = room_sizes[id]
		shape.size = Vector3(size.x - 0.8, 3.0, size.y - 0.8); node.shape = shape; area.add_child(node)
		area.set_meta("location_id", id); add_child(area); room_areas[id] = area

func _build_entity(entity: Dictionary, id: String, position: Vector3) -> void:
	var area := Area3D.new(); area.name = "Entity_" + id; area.position = position; area.collision_layer = 2; area.collision_mask = 0
	var shape_node := CollisionShape3D.new(); var shape := SphereShape3D.new(); shape.radius = 1.1; shape_node.shape = shape; area.add_child(shape_node)
	var kind := str(entity.get("type", "")); var visual_size := Vector3(0.55, 0.16, 0.38)
	if kind == "gate": visual_size = Vector3(0.5, 0.5, 0.25)
	elif kind == "mechanism": visual_size = Vector3(0.9, 1.35, 0.22)
	elif kind == "objective": visual_size = Vector3(0.65, 0.12, 0.45)
	area.add_child(_make_box_mesh(visual_size, _entity_color(kind)))
	var label := Label3D.new(); label.text = str(entity.get("name", id)); label.position.y = 0.85; label.font_size = 28; label.pixel_size = 0.004; label.modulate = Color(0.85, 0.9, 0.88)
	area.add_child(label); area.set_meta("entity_id", id); add_child(area); entity_areas[id] = area

func _entity_color(kind: String) -> Color:
	if kind.begins_with("item_"): return Color(0.22, 0.72, 0.85)
	match kind:
		"gate": return Color(0.72, 0.32, 0.24)
		"mechanism": return Color(0.35, 0.56, 0.48)
		"objective": return Color(0.78, 0.74, 0.58)
		_: return Color(0.65, 0.68, 0.7)

func _to_vector3(value: Variant) -> Vector3:
	if typeof(value) == TYPE_ARRAY and value.size() == 3: return Vector3(float(value[0]), float(value[1]), float(value[2]))
	return Vector3.ZERO

func _flat_basis(forward: Vector3) -> Basis:
	var f := Vector3(forward.x, 0, forward.z).normalized(); var r := f.cross(Vector3.UP).normalized()
	return Basis(f, Vector3.UP, r)

func _add_oriented_box(id: String, position: Vector3, size: Vector3, color: Color, forward: Vector3, collision: bool) -> Node3D:
	return _add_box_basis(id, position, size, color, collision, _flat_basis(forward))

func _add_box_basis(id: String, position: Vector3, size: Vector3, color: Color, collision: bool, basis: Basis) -> Node3D:
	var root := Node3D.new(); root.name = id; root.transform = Transform3D(basis, position)
	var mesh_instance := MeshInstance3D.new(); var mesh := BoxMesh.new(); mesh.size = size
	mesh_instance.mesh = mesh; mesh_instance.material_override = _material(color); root.add_child(mesh_instance)
	if collision:
		var body := StaticBody3D.new(); var shape_node := CollisionShape3D.new(); var shape := BoxShape3D.new(); shape.size = size
		shape_node.shape = shape; body.add_child(shape_node); root.add_child(body)
	add_child(root); return root

func _add_box(id: String, position: Vector3, size: Vector3, color: Color, collision: bool) -> Node3D:
	return _add_box_basis(id, position, size, color, collision, Basis.IDENTITY)

func _make_box_mesh(size: Vector3, color: Color) -> MeshInstance3D:
	var instance := MeshInstance3D.new(); var mesh := BoxMesh.new(); mesh.size = size; instance.mesh = mesh; instance.material_override = _material(color); return instance

func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new(); material.albedo_color = color; material.roughness = 0.92; return material
