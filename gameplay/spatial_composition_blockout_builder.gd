
extends Node3D
class_name SpatialCompositionBlockoutBuilder

## Builds physical 3D geometry directly from SpatialCompositionModel.
## Coordinates: composition XY -> world XZ.
## Region polygons become rooms; ports become wall openings;
## connector polylines become walkable corridor strips.

@export var wall_height := 3.4
@export var wall_thickness := 0.22
@export var floor_thickness := 0.25
@export var corridor_wall_height := 3.0
@export var build_corridor_walls := true

var region_nodes: Dictionary = {}
var connector_nodes: Dictionary = {}
var generated_counts := {
	"regions": 0,
	"walls": 0,
	"openings": 0,
	"connectors": 0
}

const FLOOR_MATERIAL_COLOR := Color(0.25, 0.28, 0.29)
const WALL_MATERIAL_COLOR := Color(0.38, 0.41, 0.42)
const CORRIDOR_COLOR := Color(0.30, 0.32, 0.33)


func build_from_model(model: SpatialCompositionModel) -> bool:
	clear_generated()

	if model == null:
		push_error("[SPATIAL BLOCKOUT] SpatialCompositionModel is null.")
		return false

	if model.regions.is_empty():
		push_error("[SPATIAL BLOCKOUT] Composition has no regions.")
		return false

	var ports_by_region := _group_ports(model)

	for region_id: String in model.regions:
		var region: Dictionary = model.regions[region_id]
		var polygon := _read_polygon(region.get("polygon", []))

		if polygon.size() < 3:
			push_warning("[SPATIAL BLOCKOUT] Invalid polygon: " + region_id)
			continue

		var region_root := Node3D.new()
		region_root.name = "Region_" + region_id
		region_root.set_meta("region_id", region_id)
		region_root.set_meta("source_node_id", str(region.get("source_node_id", "")))
		region_root.set_meta("semantic_tags", region.get("semantic_tags", []))
		add_child(region_root)

		_build_region_floor(region_root, polygon, region_id)

		var region_ports: Array = ports_by_region.get(region_id, [])
		_build_region_walls(region_root, polygon, region_ports, region_id)

		region_nodes[region_id] = region_root
		generated_counts["regions"] += 1

	for connector_id: String in model.connectors:
		var connector: Dictionary = model.connectors[connector_id]
		_build_connector(connector, model)
	
	print(
		"[SPATIAL BLOCKOUT] Built: regions=%d walls=%d openings=%d connectors=%d"
		% [
			generated_counts["regions"],
			generated_counts["walls"],
			generated_counts["openings"],
			generated_counts["connectors"]
		]
	)

	return generated_counts["regions"] > 0


func clear_generated() -> void:
	for child in get_children():
		child.queue_free()

	region_nodes.clear()
	connector_nodes.clear()

	generated_counts = {
		"regions": 0,
		"walls": 0,
		"openings": 0,
		"connectors": 0
	}


func _group_ports(model: SpatialCompositionModel) -> Dictionary:
	var result: Dictionary = {}

	for port_id: String in model.ports:
		var port: Dictionary = model.ports[port_id]
		var region_id := str(port.get("region_id", ""))

		if region_id.is_empty():
			continue

		if not result.has(region_id):
			result[region_id] = []

		result[region_id].append(port)

	return result


func _read_polygon(raw: Variant) -> PackedVector2Array:
	var result := PackedVector2Array()

	if typeof(raw) != TYPE_ARRAY:
		return result

	for point: Variant in raw:
		if typeof(point) != TYPE_ARRAY or point.size() < 2:
			continue

		result.append(Vector2(float(point[0]), float(point[1])))

	return result


func _read_polyline(raw: Variant) -> PackedVector2Array:
	return _read_polygon(raw)


func _build_region_floor(
	parent: Node3D,
	polygon: PackedVector2Array,
	region_id: String
) -> void:
	var triangles := Geometry2D.triangulate_polygon(polygon)

	if triangles.is_empty():
		push_warning("[SPATIAL BLOCKOUT] Cannot triangulate region: " + region_id)
		return

	var vertices := PackedVector3Array()
	var faces := PackedVector3Array()

	for index in triangles:
		var point := polygon[index]
		vertices.append(Vector3(point.x, 0.0, point.y))

	# Collision faces must be expanded, not indexed.
	for i in range(0, triangles.size(), 3):
		var a: Vector2 = polygon[triangles[i]]
		var b: Vector2 = polygon[triangles[i + 1]]
		var c: Vector2 = polygon[triangles[i + 2]]

		faces.append(Vector3(a.x, 0.0, a.y))
		faces.append(Vector3(c.x, 0.0, c.y))
		faces.append(Vector3(b.x, 0.0, b.y))

	var mesh := ArrayMesh.new()
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_INDEX] = triangles
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

	var body := StaticBody3D.new()
	body.name = "Floor_" + region_id

	var collision := CollisionShape3D.new()
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	collision.shape = shape
	body.add_child(collision)

	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	visual.material_override = _make_material(FLOOR_MATERIAL_COLOR)
	body.add_child(visual)

	parent.add_child(body)


func _build_region_walls(
	parent: Node3D,
	polygon: PackedVector2Array,
	ports: Array,
	region_id: String
) -> void:
	for edge_index in range(polygon.size()):
		var a := polygon[edge_index]
		var b := polygon[(edge_index + 1) % polygon.size()]
		var edge := b - a
		var length := edge.length()

		if length < 0.05:
			continue

		var direction := edge / length
		var outward := Vector2(direction.y, -direction.x)
		var openings: Array[Dictionary] = []

		for port: Dictionary in ports:
			var position := _read_point(port.get("position", []))
			var normal := _read_point(port.get("normal", []))
			var width := float(port.get("width", 2.2))

			if normal.length_squared() < 0.001:
				continue

			normal = normal.normalized()

			# Only ports facing this edge are considered.
			if normal.dot(outward) < 0.65:
				continue

			var distance := _distance_to_segment(position, a, b)
			if distance > 0.25:
				continue

			var offset := (position - a).dot(direction)

			if offset - width * 0.5 < -0.05:
				continue
			if offset + width * 0.5 > length + 0.05:
				continue

			openings.append({
				"start": offset - width * 0.5,
				"end": offset + width * 0.5,
				"port_id": str(port.get("id", ""))
			})

		openings.sort_custom(
			func(x: Dictionary, y: Dictionary) -> bool:
				return float(x["start"]) < float(y["start"])
		)

		var cursor := 0.0

		for opening in openings:
			var opening_start: float = maxf(cursor, float(opening["start"]))
			var opening_end: float = float(opening["end"])

			if opening_start > cursor + 0.02:
				_build_wall_segment(
					parent,
					a + direction * cursor,
					a + direction * opening_start,
					region_id
				)

			cursor = maxf(cursor, opening_end)
			generated_counts["openings"] += 1

		if cursor < length - 0.02:
			_build_wall_segment(
				parent,
				a + direction * cursor,
				b,
				region_id
			)


func _build_wall_segment(
	parent: Node3D,
	start: Vector2,
	finish: Vector2,
	region_id: String
) -> void:
	var delta := finish - start
	var length := delta.length()

	if length < 0.05:
		return

	var midpoint := (start + finish) * 0.5
	var angle := atan2(-delta.y, delta.x)

	var body := StaticBody3D.new()
	body.name = "Wall_%03d" % generated_counts["walls"]
	body.position = Vector3(midpoint.x, wall_height * 0.5, midpoint.y)
	body.rotation.y = angle
	body.set_meta("region_id", region_id)

	var box_size := Vector3(length, wall_height, wall_thickness)

	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = box_size
	collision.shape = shape
	body.add_child(collision)

	var visual := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = box_size
	visual.mesh = mesh
	visual.material_override = _make_material(WALL_MATERIAL_COLOR)
	body.add_child(visual)

	parent.add_child(body)
	generated_counts["walls"] += 1


func _build_connector(
	connector: Dictionary,
	model: SpatialCompositionModel
) -> void:
	var connector_id := str(connector.get("id", ""))
	var path := _read_polyline(connector.get("path", []))
	var width := float(connector.get("width", 2.2))

	if path.size() < 2:
		push_warning("[SPATIAL BLOCKOUT] Invalid connector path: " + connector_id)
		return

	var root := Node3D.new()
	root.name = "Connector_" + connector_id
	root.set_meta("connector_id", connector_id)
	root.set_meta("source_from_node_id", str(connector.get("source_from_node_id", "")))
	root.set_meta("source_to_node_id", str(connector.get("source_to_node_id", "")))
	root.set_meta("connector_kind", str(connector.get("kind", "")))
	add_child(root)

	for i in range(path.size() - 1):
		var start := path[i]
		var finish := path[i + 1]
		_build_corridor_segment(root, start, finish, width, connector_id)

	connector_nodes[connector_id] = root
	generated_counts["connectors"] += 1


func _build_corridor_segment(
	parent: Node3D,
	start: Vector2,
	finish: Vector2,
	width: float,
	connector_id: String
) -> void:
	var delta := finish - start
	var length := delta.length()

	if length < 0.05:
		return

	var direction := delta / length
	var side := Vector2(-direction.y, direction.x) * width * 0.5

	var quad := PackedVector2Array([
		start + side,
		finish + side,
		finish - side,
		start - side
	])

	_build_polygon_floor(
		parent,
		quad,
		"CorridorFloor_" + connector_id,
		CORRIDOR_COLOR
	)

	if not build_corridor_walls:
		return

	var wall_offset := width * 0.5
	var side_a := side.normalized() * wall_offset
	var side_b := -side.normalized() * wall_offset

	_build_wall_segment(
		parent,
		start + side_a,
		finish + side_a,
		connector_id
	)

	_build_wall_segment(
		parent,
		start + side_b,
		finish + side_b,
		connector_id
	)


func _build_polygon_floor(
	parent: Node3D,
	polygon: PackedVector2Array,
	node_name: String,
	color: Color
) -> void:
	var indices := Geometry2D.triangulate_polygon(polygon)

	if indices.is_empty():
		return

	var vertices := PackedVector3Array()
	var faces := PackedVector3Array()

	for index in indices:
		var p := polygon[index]
		vertices.append(Vector3(p.x, 0.0, p.y))

	for i in range(0, indices.size(), 3):
		for j in [0, 2, 1]:
			var p: Vector2 = polygon[indices[i + j]]
			faces.append(Vector3(p.x, 0.0, p.y))

	var mesh := ArrayMesh.new()
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_INDEX] = indices
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

	var body := StaticBody3D.new()
	body.name = node_name

	var collision := CollisionShape3D.new()
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	collision.shape = shape
	body.add_child(collision)

	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	visual.material_override = _make_material(color)
	body.add_child(visual)

	parent.add_child(body)


func _read_point(raw: Variant) -> Vector2:
	if typeof(raw) != TYPE_ARRAY or raw.size() < 2:
		return Vector2.ZERO

	return Vector2(float(raw[0]), float(raw[1]))


func _distance_to_segment(point: Vector2, a: Vector2, b: Vector2) -> float:
	var edge := b - a
	var length_squared := edge.length_squared()

	if length_squared < 0.0001:
		return point.distance_to(a)

	var t := clampf((point - a).dot(edge) / length_squared, 0.0, 1.0)
	return point.distance_to(a + edge * t)


func _make_material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 1.0
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return material
