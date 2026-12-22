extends RefCounted
class_name PolygonalArchitecturalCeilingBuilder

const LegacyBuilder = preload(
	"res://gameplay/architectural_ceiling_builder.gd"
)

const CEILING_THICKNESS := 0.12
const CEILING_COLOR := Color(0.27, 0.30, 0.32, 0.38)
const EPSILON := 0.01


static func build(
	root: Node3D,
	design: LevelDesignModel,
	layout: Dictionary
) -> Dictionary:
	if not bool(layout.get("polygonal_geometry", false)):
		return LegacyBuilder.build(root, design, layout)

	var stats := {"room_panels": 0, "connector_panels": 0, "cutouts": 0}
	var default_wall_height := float(layout.get("wall_height", 3.2))
	var wall_height_by_space: Dictionary = layout.get("wall_height_by_space", {})
	var spaces_by_id: Dictionary = {}
	for raw_space: Variant in layout.get("spaces", []):
		if typeof(raw_space) != TYPE_DICTIONARY:
			continue
		var indexed_space: Dictionary = raw_space
		var indexed_space_id := str(indexed_space.get("space_id", ""))
		if not indexed_space_id.is_empty():
			spaces_by_id[indexed_space_id] = indexed_space

	var lower_space_by_upper: Dictionary = {}
	for raw_vertical: Variant in layout.get("vertical_transitions", []):
		if typeof(raw_vertical) != TYPE_DICTIONARY:
			continue
		var vertical: Dictionary = raw_vertical
		var transition: Dictionary = design.transitions.get(str(vertical.get("transition_id", "")), {})
		if transition.is_empty():
			continue
		var from_id := str(transition.get("from_space_id", ""))
		var to_id := str(transition.get("to_space_id", ""))
		if not spaces_by_id.has(from_id) or not spaces_by_id.has(to_id):
			continue
		var from_center: Array = spaces_by_id[from_id].get("center", [])
		var to_center: Array = spaces_by_id[to_id].get("center", [])
		if from_center.size() != 3 or to_center.size() != 3:
			continue
		var from_y := float(from_center[1])
		var to_y := float(to_center[1])
		if from_y < to_y:
			lower_space_by_upper[to_id] = from_id
		else:
			lower_space_by_upper[from_id] = to_id

	var openings_by_space: Dictionary = {}
	for raw_opening: Variant in layout.get("ceiling_openings", []):
		if typeof(raw_opening) == TYPE_DICTIONARY:
			_add_opening(openings_by_space, str(raw_opening.get("space_id", "")), raw_opening)
	for raw_opening: Variant in layout.get("floor_openings", []):
		if typeof(raw_opening) != TYPE_DICTIONARY:
			continue
		var opening: Dictionary = raw_opening
		var upper_id := str(opening.get("space_id", ""))
		if lower_space_by_upper.has(upper_id):
			_add_opening(openings_by_space, str(lower_space_by_upper[upper_id]), opening)

	for space_id: String in spaces_by_id:
		var space: Dictionary = spaces_by_id[space_id]
		if str(space.get("ceiling_mode", "enclosed")) in ["open", "none", "uncovered"]:
			continue
		var center_data: Array = space.get("center", [])
		if center_data.size() != 3:
			continue
		var floor_y := float(center_data[1])
		var room_wall_height := float(wall_height_by_space.get(space_id, default_wall_height))
		var ceiling_y := floor_y + room_wall_height - CEILING_THICKNESS * 0.5
		var boundary := _to_polygon(space.get("boundary", []))
		if boundary.size() < 3:
			continue
		var polygons: Array[PackedVector2Array] = [boundary]
		for raw_opening: Variant in openings_by_space.get(space_id, []):
			if typeof(raw_opening) != TYPE_DICTIONARY:
				continue
			var room_opening: Dictionary = raw_opening
			var c: Array = room_opening.get("center_xz", [])
			var s: Array = room_opening.get("size", [])
			if c.size() != 2 or s.size() != 2:
				continue
			var hole := Rect2(
				Vector2(float(c[0]) - float(s[0]) * 0.5, float(c[1]) - float(s[1]) * 0.5),
				Vector2(float(s[0]), float(s[1]))
			)
			polygons = _subtract_rectangular_hole(polygons, hole)
		_add_panels(root, "PolygonCeiling_%s" % space_id, polygons, ceiling_y)
		stats.room_panels += polygons.size()
		stats.cutouts += openings_by_space.get(space_id, []).size()

	for connector: Dictionary in layout.get("connectors", []):
		if str(connector.get("ceiling_mode", "enclosed")) in ["open", "none", "uncovered"]:
			continue
		var footprint := _to_polygon(connector.get("footprint", []))
		if footprint.size() < 3:
			continue
		var start: Array = connector.get("start", [])
		if start.size() != 3:
			continue
		var wall_height := float(connector.get("wall_height", default_wall_height))
		_add_panels(
			root,
			"PolygonConnectorCeiling_%s" % str(connector.get("connector_id", "unknown")),
			[footprint],
			float(start[1]) + wall_height - CEILING_THICKNESS * 0.5
		)
		stats.connector_panels += 1

	print("[POLYGONAL CEILING] spaces=%d connector_panels=%d openings=%d" % [
		stats.room_panels, stats.connector_panels, stats.cutouts
	])
	return stats


static func _subtract_rectangular_hole(
	polygons: Array[PackedVector2Array],
	hole: Rect2
) -> Array[PackedVector2Array]:
	var output: Array[PackedVector2Array] = []
	for source_polygon: PackedVector2Array in polygons:
		if source_polygon.size() < 3:
			continue
		var min_x := INF
		var min_z := INF
		var max_x := -INF
		var max_z := -INF
		for point: Vector2 in source_polygon:
			min_x = minf(min_x, point.x)
			min_z = minf(min_z, point.y)
			max_x = maxf(max_x, point.x)
			max_z = maxf(max_z, point.y)
		var bounds := Rect2(Vector2(min_x, min_z), Vector2(max_x - min_x, max_z - min_z))
		var x0 := clampf(hole.position.x, bounds.position.x, bounds.end.x)
		var x1 := clampf(hole.end.x, bounds.position.x, bounds.end.x)
		var z0 := clampf(hole.position.y, bounds.position.y, bounds.end.y)
		var z1 := clampf(hole.end.y, bounds.position.y, bounds.end.y)
		if x1 <= x0 + EPSILON or z1 <= z0 + EPSILON:
			output.append(source_polygon)
			continue
		var regions: Array[Rect2] = [
			Rect2(bounds.position, Vector2(x0 - bounds.position.x, bounds.size.y)),
			Rect2(Vector2(x1, bounds.position.y), Vector2(bounds.end.x - x1, bounds.size.y)),
			Rect2(Vector2(x0, bounds.position.y), Vector2(x1 - x0, z0 - bounds.position.y)),
			Rect2(Vector2(x0, z1), Vector2(x1 - x0, bounds.end.y - z1))
		]
		for region: Rect2 in regions:
			if region.size.x <= EPSILON or region.size.y <= EPSILON:
				continue
			var clipped_parts := Geometry2D.intersect_polygons(
				source_polygon,
				PackedVector2Array([
					region.position,
					Vector2(region.end.x, region.position.y),
					region.end,
					Vector2(region.position.x, region.end.y)
				])
			)
			for clipped: PackedVector2Array in clipped_parts:
				if clipped.size() >= 3:
					output.append(clipped)
	return output


static func _add_opening(target: Dictionary, space_id: String, opening: Dictionary) -> void:
	if space_id.is_empty():
		return
	if not target.has(space_id):
		target[space_id] = []
	target[space_id].append(opening)


static func _add_panels(
	root: Node3D,
	name_prefix: String,
	polygons: Array[PackedVector2Array],
	y: float
) -> void:
	for polygon_index in range(polygons.size()):
		var polygon: PackedVector2Array = polygons[polygon_index]
		var indices := Geometry2D.triangulate_polygon(polygon)
		if indices.is_empty():
			continue
		var vertices := PackedVector3Array()
		var normals := PackedVector3Array()
		for i in range(0, indices.size(), 3):
			var a := polygon[indices[i]]
			var b := polygon[indices[i + 1]]
			var c := polygon[indices[i + 2]]
			var va := Vector3(a.x, y, a.y)
			var vb := Vector3(b.x, y, b.y)
			var vc := Vector3(c.x, y, c.y)
			if (vb - va).cross(vc - va).y < 0.0:
				var swap := vb
				vb = vc
				vc = swap
			vertices.append(va)
			vertices.append(vb)
			vertices.append(vc)
			normals.append(Vector3.UP)
			normals.append(Vector3.UP)
			normals.append(Vector3.UP)
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_NORMAL] = normals
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var panel := MeshInstance3D.new()
		panel.name = "%s_%02d" % [name_prefix, polygon_index]
		panel.mesh = mesh
		panel.material_override = _make_material()
		root.add_child(panel)


static func _to_polygon(value: Variant) -> PackedVector2Array:
	var result := PackedVector2Array()
	if typeof(value) != TYPE_ARRAY:
		return result
	for raw: Variant in value:
		if typeof(raw) == TYPE_ARRAY and raw.size() == 2:
			result.append(Vector2(float(raw[0]), float(raw[1])))
		elif raw is Vector2:
			result.append(raw)
	return result


static func _make_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = CEILING_COLOR
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.roughness = 0.92
	return material
