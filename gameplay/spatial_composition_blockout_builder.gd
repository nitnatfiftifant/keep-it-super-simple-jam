
extends Node3D
class_name SpatialCompositionBlockoutBuilder

@export var wall_height := 3.4
@export var wall_thickness := 0.22
@export var build_corridor_walls := true
@export var corridor_wall_height := 3.0

const FLOOR_COLOR := Color(0.25, 0.28, 0.29)
const WALL_COLOR := Color(0.38, 0.41, 0.42)
const CORRIDOR_COLOR := Color(0.30, 0.32, 0.33)

var generated_counts := {
	"regions": 0,
	"walls": 0,
	"openings": 0,
	"connectors": 0
}


func build_from_model(model: SpatialCompositionModel) -> bool:
	clear_generated()

	if model == null or model.regions.is_empty():
		push_error("[BLOCKOUT] Empty composition.")
		return false

	var ports_by_region := _group_ports(model)

	for region_id: String in model.regions:
		var region: Dictionary = model.regions[region_id]
		var polygon := _read_polygon(region.get("polygon", []))

		if polygon.size() < 3:
			push_warning("[BLOCKOUT] Invalid region polygon: " + region_id)
			continue

		var root := Node3D.new()
		root.name = "Region_" + region_id
		root.set_meta("region_id", region_id)
		root.set_meta("source_node_id", str(region.get("source_node_id", "")))
		root.set_meta("source_role", str(region.get("source_role", "")))
		root.set_meta("semantic_tags", region.get("semantic_tags", []))
		root.set_meta("tension", float(region.get("semantic_tension", 0.0)))
		root.set_meta("openness", float(region.get("semantic_openness", 0.0)))
		add_child(root)

		_build_floor(root, polygon, "Floor_" + region_id, FLOOR_COLOR)
		_build_region_walls(
			root,
			polygon,
			ports_by_region.get(region_id, []),
			region_id
		)

		generated_counts["regions"] += 1

	for connector_id: String in model.connectors:
		_build_connector(
			model.connectors[connector_id],
			model,
			connector_id
		)

	print(
		"[BLOCKOUT] Regions: %d | Walls: %d | Openings: %d | Connectors: %d"
		% [
			generated_counts.regions,
			generated_counts.walls,
			generated_counts.openings,
			generated_counts.connectors
		]
	)

	return generated_counts.regions == model.regions.size()


func clear_generated() -> void:
	for child in get_children():
		remove_child(child)
		child.free()

	generated_counts = {
		"regions": 0,
		"walls": 0,
		"openings": 0,
		"connectors": 0
	}


func _group_ports(model: SpatialCompositionModel) -> Dictionary:
	var result := {}

	for port_id: String in model.ports:
		var port: Dictionary = model.ports[port_id]
		var region_id := str(port.get("region_id", ""))

		if not result.has(region_id):
			result[region_id] = []

		result[region_id].append(port)

	return result


func _read_polygon(raw: Variant) -> PackedVector2Array:
	var result := PackedVector2Array()

	if typeof(raw) != TYPE_ARRAY:
		return result

	for point: Variant in raw:
		if typeof(point) == TYPE_ARRAY and point.size() >= 2:
			result.append(Vector2(float(point[0]), float(point[1])))

	return result


func _read_point(raw: Variant) -> Vector2:
	if typeof(raw) == TYPE_ARRAY and raw.size() >= 2:
		return Vector2(float(raw[0]), float(raw[1]))

	return Vector2.ZERO


func _build_floor(
	parent: Node3D,
	polygon: PackedVector2Array,
	node_name: String,
	color: Color
) -> void:
	var indices := Geometry2D.triangulate_polygon(polygon)

	if indices.is_empty():
		push_warning("[BLOCKOUT] Triangulation failed: " + node_name)
		return

	# Keep the original polygon vertices. Triangulation indices refer to them.
	var vertices := PackedVector3Array()
	for point in polygon:
		vertices.append(Vector3(point.x, 0.0, point.y))

	# Collision faces are expanded and reversed to face upward in XZ space.
	var faces := PackedVector3Array()
	for i in range(0, indices.size(), 3):
		var a: Vector2 = polygon[indices[i]]
		var b: Vector2 = polygon[indices[i + 2]]
		var c: Vector2 = polygon[indices[i + 1]]

		faces.append(Vector3(a.x, 0.0, a.y))
		faces.append(Vector3(b.x, 0.0, b.y))
		faces.append(Vector3(c.x, 0.0, c.y))

	var mesh := ArrayMesh.new()
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices

	var upward_indices := PackedInt32Array()
	for i in range(0, indices.size(), 3):
		upward_indices.append(indices[i])
		upward_indices.append(indices[i + 2])
		upward_indices.append(indices[i + 1])

	arrays[Mesh.ARRAY_INDEX] = upward_indices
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


func _build_region_walls(
	parent: Node3D,
	polygon: PackedVector2Array,
	ports: Array,
	region_id: String
) -> void:
	for i in range(polygon.size()):
		var a := polygon[i]
		var b := polygon[(i + 1) % polygon.size()]
		var edge := b - a
		var length := edge.length()

		if length < 0.05:
			continue

		var direction := edge / length
		var outward := Vector2(direction.y, -direction.x)
		var openings: Array[Dictionary] = []

		for port_value: Variant in ports:
			var port: Dictionary = port_value
			var position := _read_point(port.get("position", []))
			var normal := _read_point(port.get("normal", []))
			var width := float(port.get("width", 2.2))

			if normal.length_squared() < 0.001:
				continue

			normal = normal.normalized()

			if normal.dot(outward) < 0.65:
				continue

			if _distance_to_segment(position, a, b) > 0.25:
				continue

			var offset := (position - a).dot(direction)
			var start := offset - width * 0.5
			var finish := offset + width * 0.5

			if start < -0.05 or finish > length + 0.05:
				continue

			openings.append({
				"start": start,
				"end": finish
			})

		openings.sort_custom(
			func(x: Dictionary, y: Dictionary) -> bool:
				return float(x.start) < float(y.start)
		)

		var cursor := 0.0

		for opening in openings:
			var opening_start := maxf(cursor, float(opening.start))
			var opening_end := maxf(opening_start, float(opening.end))

			if opening_start > cursor + 0.02:
				_build_wall_segment(
					parent,
					a + direction * cursor,
					a + direction * opening_start,
					region_id,
					wall_height
				)

			cursor = maxf(cursor, opening_end)
			generated_counts.openings += 1

		if cursor < length - 0.02:
			_build_wall_segment(
				parent,
				a + direction * cursor,
				b,
				region_id,
				wall_height
			)


func _build_wall_segment(
	parent: Node3D,
	start: Vector2,
	finish: Vector2,
	source_id: String,
	height: float
) -> void:
	var delta := finish - start
	var length := delta.length()

	if length < 0.05:
		return

	var midpoint := (start + finish) * 0.5
	var angle := atan2(-delta.y, delta.x)
	var size := Vector3(length, height, wall_thickness)

	var body := StaticBody3D.new()
	body.name = "Wall_%03d" % generated_counts.walls
	body.position = Vector3(midpoint.x, height * 0.5, midpoint.y)
	body.rotation.y = angle
	body.set_meta("source_id", source_id)

	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	body.add_child(collision)

	var visual := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	visual.mesh = mesh
	visual.material_override = _make_material(WALL_COLOR)
	body.add_child(visual)

	parent.add_child(body)
	generated_counts.walls += 1


func _build_connector(
	connector: Dictionary,
	model: SpatialCompositionModel,
	connector_id: String
) -> void:
	var path := _read_polygon(connector.get("path", []))
	var width := float(connector.get("width", 2.2))

	if path.size() < 2:
		push_warning("[BLOCKOUT] Invalid connector: " + connector_id)
		return

	var root := Node3D.new()
	root.name = "Connector_" + connector_id
	root.set_meta("connector_id", connector_id)
	root.set_meta("kind", str(connector.get("kind", "")))
	root.set_meta("source_from_node_id", str(connector.get("source_from_node_id", "")))
	root.set_meta("source_to_node_id", str(connector.get("source_to_node_id", "")))
	root.set_meta("semantic_tension", float(connector.get("semantic_tension", 0.0)))
	add_child(root)

	for i in range(path.size() - 1):
		_build_corridor_segment(
			root,
			path[i],
			path[i + 1],
			width,
			connector_id
		)

	generated_counts.connectors += 1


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

	_build_floor(
		parent,
		quad,
		"CorridorFloor_" + connector_id,
		CORRIDOR_COLOR
	)

	if not build_corridor_walls:
		return

	_build_wall_segment(
		parent,
		start + side,
		finish + side,
		connector_id,
		corridor_wall_height
	)

	_build_wall_segment(
		parent,
		start - side,
		finish - side,
		connector_id,
		corridor_wall_height
	)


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
