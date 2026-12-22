extends Node3D
class_name SpatialLevelBuilder

const Router = preload("res://gameplay/spatial_corridor_router.gd")
const WALL_HEIGHT := 3.2
const WALL_THICKNESS := 0.35
const FLOOR_THICKNESS := 0.4
const CORRIDOR_WIDTH := 2.7
const CELL := 0.9

var room_areas: Dictionary = {}
var entity_areas: Dictionary = {}
var gate_bodies: Dictionary = {}
var room_centers: Dictionary = {}
var room_sizes: Dictionary = {}
var entity_positions: Dictionary = {}

func build(model: Variant, layout: Dictionary) -> bool:
	_clear_state()
	var raw_rooms: Variant = layout.get("rooms", [])
	if typeof(raw_rooms) != TYPE_ARRAY or raw_rooms.is_empty():
		push_error("Spatial layout: rooms должен быть непустым массивом.")
		return false
	for raw: Variant in raw_rooms:
		if typeof(raw) != TYPE_DICTIONARY: continue
		var room: Dictionary = raw
		var id := str(room.get("id", "")); var p: Variant = room.get("position", []); var s: Variant = room.get("size", [])
		if id.is_empty() or not model.locations.has(id) or typeof(p) != TYPE_ARRAY or p.size() != 3 or typeof(s) != TYPE_ARRAY or s.size() != 2:
			push_error("Spatial layout: некорректное помещение " + id)
			return false
		room_centers[id] = Vector3(float(p[0]), float(p[1]), float(p[2]))
		room_sizes[id] = Vector2(float(s[0]), float(s[1]))
	var width := float(layout.get("corridor_width", CORRIDOR_WIDTH))
	var wall_height := float(layout.get("wall_height", WALL_HEIGHT))
	var connections := _unique_connections(model)
	var side_edges: Dictionary = {}
	for edge: Dictionary in connections:
		var a_id := str(edge["from"]); var b_id := str(edge["to"])
		if not room_centers.has(a_id) or not room_centers.has(b_id):
			push_error("Spatial layout: нет помещения для ребра %s -> %s" % [a_id, b_id]); return false
		var delta: Vector3 = room_centers[b_id] - room_centers[a_id]
		if absf(delta.y) > 0.01:
			# Vertical links remain a distinct legacy stair construction. Horizontal
			# corridor networking is intentionally solved independently first.
			edge["vertical"] = true
			continue
		var side_a := _side_from_delta(delta); var side_b := _opposite(side_a)
		edge["side_a"] = side_a; edge["side_b"] = side_b
		_register_side_edge(side_edges, a_id, side_a, edge, true)
		_register_side_edge(side_edges, b_id, side_b, edge, false)
	_assign_port_offsets(side_edges, width)
	var openings: Dictionary = {}
	for room_id: String in side_edges:
		openings[room_id] = {}
		for side: String in side_edges[room_id]:
			openings[room_id][side] = []
			for item: Dictionary in side_edges[room_id][side]:
				var edge: Dictionary = item["edge"]
				openings[room_id][side].append(float(edge["from_offset"]) if bool(item["is_from"]) else float(edge["to_offset"]))
	var wall_color := Color(0.27, 0.30, 0.31); var floor_color := Color(0.16, 0.18, 0.19)
	for id: String in room_centers:
		_build_room(id, room_centers[id], room_sizes[id], openings.get(id, {}), width, wall_height, wall_color, floor_color)
	var network_cells: Dictionary = {}
	var reserved_routes: Dictionary = {}
	var room_defs: Array = raw_rooms
	for edge: Dictionary in connections:
		if bool(edge.get("vertical", false)):
			continue
		var endpoints := _edge_endpoints(edge)
		var start: Vector3 = endpoints[0]; var finish: Vector3 = endpoints[1]
		var out_a: Vector3 = endpoints[2]; var out_b: Vector3 = endpoints[3]
		var routed: Dictionary = Router.route(out_a, out_b, room_defs, width, reserved_routes)
		if not bool(routed.get("ok", false)):
			push_error("Не удалось построить коридор %s -> %s: %s" % [edge["from"], edge["to"], routed.get("reason", "unknown")])
			return false
		var route_cells: Array = routed["cells"]
		if not route_cells.is_empty():
			var gate_cell: Vector2i = route_cells[int(route_cells.size() / 2)]
			edge["gate_position"] = Router.cell_center(gate_cell, start.y)
			var gate_dir := Vector3.RIGHT
			if route_cells.size() > 1:
				var before: Vector2i = route_cells[maxi(0, int(route_cells.size() / 2) - 1)]
				var after: Vector2i = route_cells[mini(route_cells.size() - 1, int(route_cells.size() / 2) + 1)]
				gate_dir = Vector3(float(after.x - before.x), 0.0, float(after.y - before.y)).normalized()
			edge["gate_forward"] = gate_dir
		var expanded: Dictionary = {}
		for cell: Vector2i in route_cells:
			reserved_routes[cell] = true
			for ox in range(-1, 2):
				for oz in range(-1, 2):
					expanded[cell + Vector2i(ox, oz)] = true
		# Rasterize the short door-to-router connectors as well.
		_add_line_cells(expanded, start, Router.cell_center(route_cells[0], start.y))
		_add_line_cells(expanded, finish, Router.cell_center(route_cells[route_cells.size() - 1], finish.y))
		for cell: Vector2i in expanded:
			network_cells[cell] = true
	_build_corridor_network(network_cells, room_defs, wall_color, floor_color, wall_height)
	# Vertical connections are still emitted as isolated ramps; they are not mixed
	# into the horizontal union until explicit stairwell topology is available.
	for edge: Dictionary in connections:
		if not bool(edge.get("vertical", false)): continue
		var points := _edge_endpoints(edge)
		_build_vertical_link(edge, points[0], points[1], width, wall_height, wall_color, floor_color)
		var gate_id := str(edge.get("gate_id", ""))
		if not gate_id.is_empty(): _build_gate(gate_id, edge, points[0], points[1], width, wall_height)
	for edge: Dictionary in connections:
		if bool(edge.get("vertical", false)): continue
		var gate_id := str(edge.get("gate_id", ""))
		if not gate_id.is_empty():
			var points := _edge_endpoints(edge)
			_build_gate(gate_id, edge, points[0], points[1], width, wall_height)
	_build_room_triggers()
	var positions: Variant = layout.get("entity_positions", {})
	if typeof(positions) == TYPE_DICTIONARY: entity_positions = positions
	for entity_id: String in model.entities:
		if entity_positions.has(entity_id):
			var entity: Dictionary = model.get_entity(entity_id)
			var entity_position := _to_vector3(entity_positions[entity_id])
			if str(entity.get("type", "")) == "gate" and gate_bodies.has(entity_id): entity_position = gate_bodies[entity_id].position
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

func _assign_port_offsets(side_edges: Dictionary, width: float) -> void:
	for room_id: String in side_edges:
		for side: String in side_edges[room_id]:
			var items: Array = side_edges[room_id][side]
			items.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return str(a["key"]) < str(b["key"]))
			var extent: float = room_sizes[room_id].x if side == "north" or side == "south" else room_sizes[room_id].y
			var spacing := minf(width + 1.0, (extent - width) / maxf(float(items.size() - 1), 1.0))
			for i in range(items.size()):
				var offset := (float(i) - (float(items.size()) - 1.0) * 0.5) * spacing
				var edge: Dictionary = items[i]["edge"]
				if bool(items[i]["is_from"]): edge["from_offset"] = offset
				else: edge["to_offset"] = offset

func _edge_endpoints(edge: Dictionary) -> Array:
	var a_id := str(edge["from"]); var b_id := str(edge["to"])
	var a: Vector3 = room_centers[a_id]; var b: Vector3 = room_centers[b_id]
	var side_a := _side_from_delta(b - a); var side_b := _opposite(side_a)
	var ao := float(edge.get("from_offset", 0.0)); var bo := float(edge.get("to_offset", 0.0))
	var pa := a; var pb := b; var na := Vector3.ZERO; var nb := Vector3.ZERO
	match side_a:
		"east": pa.x += room_sizes[a_id].x * 0.5; pa.z += ao; na = Vector3.RIGHT
		"west": pa.x -= room_sizes[a_id].x * 0.5; pa.z += ao; na = Vector3.LEFT
		"north": pa.z -= room_sizes[a_id].y * 0.5; pa.x += ao; na = Vector3.FORWARD
		"south": pa.z += room_sizes[a_id].y * 0.5; pa.x += ao; na = Vector3.BACK
	match side_b:
		"east": pb.x += room_sizes[b_id].x * 0.5; pb.z += bo; nb = Vector3.RIGHT
		"west": pb.x -= room_sizes[b_id].x * 0.5; pb.z += bo; nb = Vector3.LEFT
		"north": pb.z -= room_sizes[b_id].y * 0.5; pb.x += bo; nb = Vector3.FORWARD
		"south": pb.z += room_sizes[b_id].y * 0.5; pb.x += bo; nb = Vector3.BACK
	return [pa, pb, pa + na * (room_centers[a_id].y * 0.0 + 2.7), pb + nb * 2.7]

func _side_from_delta(delta: Vector3) -> String:
	if absf(delta.x) >= absf(delta.z): return "east" if delta.x > 0.0 else "west"
	return "south" if delta.z > 0.0 else "north"

func _opposite(side: String) -> String:
	match side:
		"east": return "west"
		"west": return "east"
		"north": return "south"
		_: return "north"

func _build_room(id: String, center: Vector3, size: Vector2, openings: Dictionary, gap: float, wall_height: float, wall_color: Color, floor_color: Color) -> void:
	_add_box("Floor_" + id, center + Vector3(0, -FLOOR_THICKNESS * 0.5, 0), Vector3(size.x, FLOOR_THICKNESS, size.y), floor_color, true)
	_build_wall(id + "_north", center + Vector3(0, 0, -size.y * 0.5), size.x, "x", openings.get("north", []), gap, wall_height, wall_color)
	_build_wall(id + "_south", center + Vector3(0, 0, size.y * 0.5), size.x, "x", openings.get("south", []), gap, wall_height, wall_color)
	_build_wall(id + "_west", center + Vector3(-size.x * 0.5, 0, 0), size.y, "z", openings.get("west", []), gap, wall_height, wall_color)
	_build_wall(id + "_east", center + Vector3(size.x * 0.5, 0, 0), size.y, "z", openings.get("east", []), gap, wall_height, wall_color)

func _build_wall(id: String, center: Vector3, extent: float, axis: String, raw_openings: Array, gap: float, height: float, color: Color) -> void:
	var offsets: Array = raw_openings.duplicate(); offsets.sort(); var cursor := -extent * 0.5
	for value: Variant in offsets:
		var offset := clampf(float(value), -extent * 0.5 + gap * 0.5, extent * 0.5 - gap * 0.5)
		var lo := offset - gap * 0.5; var hi := offset + gap * 0.5
		if lo > cursor + 0.05: _wall_segment(id, center, axis, cursor, lo, height, color)
		cursor = maxf(cursor, hi)
	if cursor < extent * 0.5 - 0.05: _wall_segment(id, center, axis, cursor, extent * 0.5, height, color)

func _wall_segment(id: String, center: Vector3, axis: String, start: float, finish: float, height: float, color: Color) -> void:
	var length := finish - start; var pos := center + Vector3(0, height * 0.5, 0); var size: Vector3
	if axis == "x": pos.x += (start + finish) * 0.5; size = Vector3(length, height, WALL_THICKNESS)
	else: pos.z += (start + finish) * 0.5; size = Vector3(WALL_THICKNESS, height, length)
	_add_box(id + "_" + str(snappedf(start, 0.01)), pos, size, color, true)

func _add_line_cells(target: Dictionary, a: Vector3, b: Vector3) -> void:
	var length := Vector2(b.x - a.x, b.z - a.z).length(); var count := maxi(1, int(ceil(length / (CELL * 0.35))))
	for i in range(count + 1):
		var p := a.lerp(b, float(i) / float(count)); var cell := Vector2i(roundi(p.x / CELL), roundi(p.z / CELL))
		for ox in range(-1, 2):
			for oz in range(-1, 2): target[cell + Vector2i(ox, oz)] = true

func _build_corridor_network(cells: Dictionary, room_values: Array, wall_color: Color, floor_color: Color, wall_height: float) -> void:
	var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	var edge_seen: Dictionary = {}
	for cell: Vector2i in cells:
		var center := Vector3(float(cell.x) * CELL, 0.0, float(cell.y) * CELL)
		_add_box("NetworkFloor_%d_%d" % [cell.x, cell.y], center + Vector3(0, -FLOOR_THICKNESS * 0.5, 0), Vector3(CELL + 0.02, FLOOR_THICKNESS, CELL + 0.02), floor_color.darkened(0.12), true)
		for direction: Vector2i in dirs:
			var neighbor := cell + direction
			if cells.has(neighbor): continue
			var key := "%d,%d:%d,%d" % [cell.x, cell.y, direction.x, direction.y]
			if edge_seen.has(key): continue
			edge_seen[key] = true
			var pos := center + Vector3(float(direction.x) * CELL * 0.5, wall_height * 0.5, float(direction.y) * CELL * 0.5)
			if _point_inside_room_xz(Vector2(pos.x, pos.z), room_values):
				continue
			var size := Vector3(CELL + WALL_THICKNESS, wall_height, WALL_THICKNESS) if direction.x == 0 else Vector3(WALL_THICKNESS, wall_height, CELL + WALL_THICKNESS)
			_add_box("NetworkWall_" + key.replace(",", "_"), pos, size, wall_color.darkened(0.08), true)


func _point_inside_room_xz(point: Vector2, room_values: Array) -> bool:
	for room: Dictionary in room_values:
		var p: Array = room.get("position", [])
		var s: Array = room.get("size", [])
		if p.size() != 3 or s.size() != 2: continue
		if absf(point.x - float(p[0])) <= float(s[0]) * 0.5 and absf(point.y - float(p[2])) <= float(s[1]) * 0.5:
			return true
	return false

func _build_vertical_link(edge: Dictionary, a: Vector3, b: Vector3, width: float, wall_height: float, wall_color: Color, floor_color: Color) -> void:
	var flat := Vector3(b.x - a.x, 0, b.z - a.z)
	if flat.length() < 0.1: return
	var forward := flat.normalized(); var midpoint := (a + b) * 0.5
	_add_oriented_box("VerticalLinkFloor_" + str(edge["from"]) + "_" + str(edge["to"]), midpoint + Vector3(0, -0.1, 0), Vector3(flat.length(), 0.2, width), floor_color, forward, true)
	for sign in [-1.0, 1.0]:
		_add_oriented_box("VerticalLinkWall_" + str(sign), midpoint + Vector3(0, wall_height * 0.5, 0) + forward.cross(Vector3.UP) * sign * width * 0.5, Vector3(flat.length(), wall_height, WALL_THICKNESS), wall_color, forward, true)

func _build_gate(id: String, edge: Dictionary, a: Vector3, b: Vector3, width: float, height: float) -> void:
	var delta := Vector3(b.x - a.x, 0, b.z - a.z)
	if delta.length() < 0.001: return
	var forward: Vector3 = edge.get("gate_forward", delta.normalized())
	var gate_position: Vector3 = edge.get("gate_position", (a + b) * 0.5)
	var body := StaticBody3D.new(); body.name = "Gate_" + id
	body.transform = Transform3D(_flat_basis(forward), gate_position + Vector3(0, height * 0.5, 0))
	var size := Vector3(0.35, height - 0.1, width - 0.2)
	var shape_node := CollisionShape3D.new(); var shape := BoxShape3D.new(); shape.size = size; shape_node.shape = shape; body.add_child(shape_node)
	var mesh_node := MeshInstance3D.new(); var mesh := BoxMesh.new(); mesh.size = size; mesh_node.mesh = mesh; mesh_node.material_override = _material(Color(0.42, 0.20, 0.17)); body.add_child(mesh_node)
	add_child(body); gate_bodies[id] = body

func _build_room_triggers() -> void:
	for id: String in room_centers:
		var area := Area3D.new(); area.name = "RoomTrigger_" + id; area.position = room_centers[id] + Vector3(0, 0.1, 0); area.collision_layer = 0; area.collision_mask = 1
		var node := CollisionShape3D.new(); var shape := BoxShape3D.new(); var size: Vector2 = room_sizes[id]; shape.size = Vector3(size.x - 0.8, 3.0, size.y - 0.8); node.shape = shape; area.add_child(node)
		area.set_meta("location_id", id); add_child(area); room_areas[id] = area

func _build_entity(entity: Dictionary, id: String, position: Vector3) -> void:
	var area := Area3D.new(); area.name = "Entity_" + id; area.position = position; area.collision_layer = 2; area.collision_mask = 0
	var shape_node := CollisionShape3D.new(); var shape := SphereShape3D.new(); shape.radius = 1.1; shape_node.shape = shape; area.add_child(shape_node)
	var kind := str(entity.get("type", "")); var size := Vector3(0.55, 0.16, 0.38)
	if kind == "gate": size = Vector3(0.5, 0.5, 0.25)
	elif kind == "mechanism": size = Vector3(0.9, 1.35, 0.22)
	elif kind == "objective": size = Vector3(0.65, 0.12, 0.45)
	area.add_child(_make_box_mesh(size, _entity_color(kind)))
	var label := Label3D.new(); label.text = str(entity.get("name", id)); label.position.y = 0.85; label.font_size = 28; label.pixel_size = 0.004; area.add_child(label); area.set_meta("entity_id", id); add_child(area); entity_areas[id] = area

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
	var mesh_instance := MeshInstance3D.new(); var mesh := BoxMesh.new(); mesh.size = size; mesh_instance.mesh = mesh; mesh_instance.material_override = _material(color); root.add_child(mesh_instance)
	if collision:
		var body := StaticBody3D.new(); var shape_node := CollisionShape3D.new(); var shape := BoxShape3D.new(); shape.size = size; shape_node.shape = shape; body.add_child(shape_node); root.add_child(body)
	add_child(root); return root

func _add_box(id: String, position: Vector3, size: Vector3, color: Color, collision: bool) -> Node3D:
	return _add_box_basis(id, position, size, color, collision, Basis.IDENTITY)

func _make_box_mesh(size: Vector3, color: Color) -> MeshInstance3D:
	var instance := MeshInstance3D.new(); var mesh := BoxMesh.new(); mesh.size = size; instance.mesh = mesh; instance.material_override = _material(color); return instance

func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new(); material.albedo_color = color; material.roughness = 0.92; return material
