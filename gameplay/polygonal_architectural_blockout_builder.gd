extends "res://gameplay/architectural_blockout_builder.gd"
class_name PolygonalArchitecturalBlockoutBuilder

## Polygon-aware implementation of the existing architectural synthesis contract.
## Legacy center/size layouts continue to be handled by the parent builder.

const POLYGON_EPSILON := 0.0001
const SeamValidator = preload(
    "res://gameplay/polygonal_connector_seam_validator.gd"
)

func build_architecture(
	quest_model: Variant,
	design: LevelDesignModel,
	layout: Dictionary
) -> bool:
	if not bool(layout.get("polygonal_geometry", false)):
		return super.build_architecture(quest_model, design, layout)

	_clear_state()
	floor_piece_records.clear()
	vertical_transition_nodes.clear()
	connector_nodes.clear()

	architecture_issues = validate_polygonal_architecture(design, layout)
	if not architecture_issues.is_empty():
		for issue: String in architecture_issues:
			push_error("[POLYGONAL ARCHITECTURE] " + issue)
		return false

	_active_design = design
	_active_layout_spaces = layout.get("spaces", []).duplicate(true)
	var openings_by_space_side := _collect_openings(layout)

	var floor_thickness := float(layout.get("floor_thickness", DEFAULT_FLOOR_THICKNESS))
	var wall_thickness := float(layout.get("wall_thickness", DEFAULT_WALL_THICKNESS))
	var default_wall_height := float(layout.get("wall_height", DEFAULT_WALL_HEIGHT))
	var wall_height_by_space: Dictionary = layout.get("wall_height_by_space", {})

	for raw_space: Variant in layout.get("spaces", []):
		if typeof(raw_space) != TYPE_DICTIONARY:
			continue
		var space: Dictionary = raw_space
		var space_id := str(space.get("space_id", ""))
		var center := _to_vector3(space.get("center", []))
		var size := _to_vector2(space.get("size", []))
		var boundary := _to_polygon(space.get("boundary", []))
		var wall_height := float(wall_height_by_space.get(space_id, default_wall_height))

		space_centers[space_id] = center
		space_sizes[space_id] = size
		space_quest_locations[space_id] = str(
			design.spaces[space_id].get("quest_location_id", "")
		)

		_build_polygon_floor_with_openings(
			space_id,
			boundary,
			center.y,
			floor_thickness,
			layout.get("floor_openings", [])
		)

		var boundary_mode := str(space.get("boundary_mode", "architectural"))
		if boundary_mode == "vegetation":
			_build_polygon_boundary_obstacles(
				space_id, boundary, center, size, design, layout.get("transitions", [])
			)
		elif boundary_mode not in ["none", "open", "unbounded"]:
			var boundary_color := WALL_COLOR
			var boundary_thickness := wall_thickness
			if boundary_mode == "natural":
				boundary_color = Color(0.29, 0.28, 0.25)
				boundary_thickness = maxf(wall_thickness, 0.42)
			_build_polygon_space_walls(
				space_id,
				boundary,
				center,
				size,
				wall_height,
				boundary_thickness,
				boundary_color,
				openings_by_space_side
			)

		_build_polygon_space_area(space_id, center, size)

	_build_polygon_connectors(layout, wall_thickness, floor_thickness)
	_build_floor_opening_rails(layout)

	for transition_layout: Dictionary in layout.get("transitions", []):
		var transition_id := str(transition_layout.get("transition_id", ""))
		var transition: Dictionary = design.transitions.get(transition_id, {})
		transition_ports[transition_id] = _get_transition_port(transition, transition_layout)
		var gate_id := str(transition.get("gate_id", ""))
		if not gate_id.is_empty():
			_build_gate(
				gate_id,
				transition,
				transition_layout,
				default_wall_height,
				wall_thickness
			)

	for vertical_layout: Dictionary in layout.get("vertical_transitions", []):
		_build_stair_transition(vertical_layout)

	_build_landmarks(design, layout)
	_build_placed_entities(quest_model, design, layout)

	var camera_layout := _camera_layout_with_connector_bounds(layout)
	_build_architecture_environment(camera_layout)

	print(
		"[POLYGONAL ARCHITECTURE] Built: spaces=%d connectors=%d wall_segments=%d floor_pieces=%d vertical=%d" % [
			space_areas.size(),
			connector_nodes.size(),
			_generated_wall_records.size(),
			floor_piece_records.size(),
			vertical_transition_nodes.size()
		]
	)
	return true


static func validate_polygonal_architecture(
	design: LevelDesignModel,
	layout: Dictionary
) -> Array[String]:
	var issues: Array[String] = []
	if design == null:
		issues.append("LevelDesignModel отсутствует.")
		return issues

	# The old validator still checks graph completeness, room bounds, explicit
	# transitions, gates, stair openings and legacy connector endpoints.
	var legacy_issues: Array = ArchitecturalBlockoutBuilder.validate_architecture(
		design,
		layout
	)
	for issue_value: Variant in legacy_issues:
		var message := str(issue_value)
		# The legacy validator checks the straight endpoint-to-endpoint corridor
		# rectangle. V4 replaces that physical footprint with a routed polygon and
		# validates it below, so retaining these old broad-phase errors would
		# reject a valid detour around an intervening room.
		if message.begins_with("Соединитель ") and message.contains("пересекает постороннее пространство"):
			continue
		if message.begins_with("Соединители ") and message.contains("пересекаются"):
			continue
		issues.append(message)

	var seen: Dictionary = {}
	for raw_space: Variant in layout.get("spaces", []):
		if typeof(raw_space) != TYPE_DICTIONARY:
			continue
		var space_entry: Dictionary = raw_space
		var space_id := str(space_entry.get("space_id", ""))
		if space_id.is_empty() or seen.has(space_id):
			issues.append("Пустой или повторяющийся space_id в Polygonal Layout: %s." % space_id)
			continue
		seen[space_id] = true
		var boundary := _to_polygon_static(space_entry.get("boundary", []))
		if boundary.size() < 4:
			issues.append("Контур пространства %s содержит меньше четырёх вершин." % space_id)
			continue
		if _has_self_intersections_static(boundary):
			issues.append("Контур пространства %s самопересекается." % space_id)
		if Geometry2D.triangulate_polygon(boundary).is_empty():
			issues.append("Контур пространства %s не триангулируется." % space_id)
		var area := absf(_signed_area_static(boundary))
		if area < 1.0:
			issues.append("Площадь контура пространства %s слишком мала." % space_id)

	for space_id: String in design.spaces:
		if not seen.has(space_id):
			issues.append("Для LevelSpace %s отсутствует полигональный контур." % space_id)

	var connector_footprints: Array[Dictionary] = []
	for raw_connector: Variant in layout.get("connectors", []):
		if typeof(raw_connector) != TYPE_DICTIONARY:
			continue
		var connector: Dictionary = raw_connector
		if not connector.has("footprint"):
			issues.append("Соединитель %s не содержит полигонального footprint." % str(connector.get("connector_id", "?")))
			continue
		var footprint := _to_polygon_static(connector.footprint)
		var connector_id := str(connector.get("connector_id", "?"))
		if footprint.size() < 4 or _has_self_intersections_static(footprint):
			issues.append("Контур соединителя %s некорректен." % connector_id)
			continue
		if Geometry2D.triangulate_polygon(footprint).is_empty():
			issues.append("Контур соединителя %s не триангулируется." % connector_id)
			continue
		var connector_start: Array = connector.get("start", [])
		var connector_floor_y := float(connector_start[1]) if connector_start.size() == 3 else 0.0
		connector_footprints.append({
			"id": connector_id,
			"polygon": footprint,
			"floor_y": connector_floor_y,
			"transition_id": str(connector.get("transition_id", ""))
		})

	# Curved connector footprints are checked against the actual polygonal room
	# contours. The rectangular parent validator still performs broad-phase
	# checks for legacy endpoints and graph connectivity.
	for connector_entry: Dictionary in connector_footprints:
		var transition_id := str(connector_entry.transition_id)
		if not design.transitions.has(transition_id):
			continue
		var transition: Dictionary = design.transitions[transition_id]
		var from_id := str(transition.get("from_space_id", ""))
		var to_id := str(transition.get("to_space_id", ""))
		var connector_polygon: PackedVector2Array = connector_entry.polygon
		for raw_space: Variant in layout.get("spaces", []):
			if typeof(raw_space) != TYPE_DICTIONARY:
				continue
			var unrelated_space: Dictionary = raw_space
			var unrelated_space_id := str(unrelated_space.get("space_id", ""))
			if unrelated_space_id in [from_id, to_id]:
				continue
			var room_center: Array = unrelated_space.get("center", [])
			if room_center.size() != 3 or absf(float(room_center[1]) - float(connector_entry.floor_y)) > 0.05:
				continue
			var room_polygon := _to_polygon_static(unrelated_space.get("boundary", []))
			if room_polygon.size() >= 3 and not Geometry2D.intersect_polygons(connector_polygon, room_polygon).is_empty():
				issues.append("Соединитель %s пересекает постороннее пространство %s." % [str(connector_entry.id), unrelated_space_id])

	for i in range(connector_footprints.size()):
		var a: Dictionary = connector_footprints[i]
		var a_transition: Dictionary = design.transitions.get(str(a.transition_id), {})
		for j in range(i + 1, connector_footprints.size()):
			var b: Dictionary = connector_footprints[j]
			if absf(float(a.floor_y) - float(b.floor_y)) > 0.05:
				continue
			var b_transition: Dictionary = design.transitions.get(str(b.transition_id), {})
			var shares_space := (
				str(a_transition.get("from_space_id", "")) in [str(b_transition.get("from_space_id", "")), str(b_transition.get("to_space_id", ""))]
				or str(a_transition.get("to_space_id", "")) in [str(b_transition.get("from_space_id", "")), str(b_transition.get("to_space_id", ""))]
			)
			if not Geometry2D.intersect_polygons(a.polygon, b.polygon).is_empty():
				issues.append("Соединители %s и %s пересекаются." % [str(a.id), str(b.id)])
	issues.append_array(
		SeamValidator.validate(design, layout)
	)

	return issues


func _build_polygon_floor_with_openings(
	space_id: String,
	boundary: PackedVector2Array,
	floor_y: float,
	thickness: float,
	openings: Array
) -> void:
	var polygons: Array[PackedVector2Array] = [boundary]
	for raw_opening: Variant in openings:
		if typeof(raw_opening) != TYPE_DICTIONARY:
			continue
		var opening: Dictionary = raw_opening
		if str(opening.get("space_id", "")) != space_id:
			continue
		var center_data: Array = opening.get("center_xz", [])
		var size_data: Array = opening.get("size", [])
		if center_data.size() != 2 or size_data.size() != 2:
			continue
		var hole := Rect2(
			Vector2(
				float(center_data[0]) - float(size_data[0]) * 0.5,
				float(center_data[1]) - float(size_data[1]) * 0.5
			),
			Vector2(float(size_data[0]), float(size_data[1]))
		)
		polygons = _subtract_rectangular_hole(polygons, hole)

	_build_polygon_floor(space_id, polygons, floor_y, thickness)


func _subtract_rectangular_hole(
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
		if x1 <= x0 + POLYGON_EPSILON or z1 <= z0 + POLYGON_EPSILON:
			output.append(source_polygon)
			continue

		var regions: Array[Rect2] = [
			Rect2(bounds.position, Vector2(x0 - bounds.position.x, bounds.size.y)),
			Rect2(Vector2(x1, bounds.position.y), Vector2(bounds.end.x - x1, bounds.size.y)),
			Rect2(Vector2(x0, bounds.position.y), Vector2(x1 - x0, z0 - bounds.position.y)),
			Rect2(Vector2(x0, z1), Vector2(x1 - x0, bounds.end.y - z1))
		]
		for region: Rect2 in regions:
			if region.size.x <= POLYGON_EPSILON or region.size.y <= POLYGON_EPSILON:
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
				if clipped.size() >= 3 and absf(_signed_area_static(clipped)) > 0.001:
					output.append(clipped)
	return output


func _build_polygon_floor(
	space_id: String,
	polygons: Array[PackedVector2Array],
	floor_y: float,
	thickness: float
) -> void:
	# Build a closed slab rather than a zero-thickness, single-sided triangle
	# sheet. A flat sheet is easy to cull from the wrong side and gives the
	# physics engine no robust edge volume. floor_y is the walkable top surface.
	var slab_thickness := maxf(thickness, 0.05)
	var faces := _extruded_polygon_faces(
		polygons,
		floor_y,
		slab_thickness
	)
	if faces.is_empty():
		push_error("[POLYGONAL ARCHITECTURE] Не удалось триангулировать пол %s." % space_id)
		return

	var body := StaticBody3D.new()
	body.name = "PolygonFloor_%s" % space_id
	body.collision_layer = 1
	body.collision_mask = 1

	var collision := CollisionShape3D.new()
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	collision.shape = shape
	body.add_child(collision)

	var visual := MeshInstance3D.new()
	var mesh := _mesh_from_faces(faces)
	if mesh.get_surface_count() == 0:
		push_error("[POLYGONAL ARCHITECTURE] Mesh пола %s не содержит поверхностей." % space_id)
		body.free()
		return
	visual.mesh = mesh
	var floor_material := _material(FLOOR_COLOR)
	floor_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	visual.material_override = floor_material
	body.add_child(visual)
	add_child(body)

	floor_piece_records.append({
		"space_id": space_id,
		"node": body,
		"polygon": true,
		"thickness": slab_thickness,
		"triangle_count": int(faces.size() / 3),
		"surface_count": mesh.get_surface_count()
	})
	print(
		"[POLYGONAL FLOOR] %s | triangles=%d surfaces=%d top_y=%.2f thickness=%.2f" % [
			space_id,
			int(faces.size() / 3),
			mesh.get_surface_count(),
			floor_y,
			slab_thickness
		]
	)


func _build_polygon_space_walls(
	space_id: String,
	boundary: PackedVector2Array,
	center: Vector3,
	size: Vector2,
	wall_height: float,
	wall_thickness: float,
	wall_color: Color,
	openings_by_space_side: Dictionary
) -> void:
	for edge_index in range(boundary.size()):
		var a := boundary[edge_index]
		var b := boundary[(edge_index + 1) % boundary.size()]
		if a.distance_to(b) <= 0.05:
			continue
		var side := _edge_side(a, b, center, size)
		var openings: Array = []
		if not side.is_empty():
			openings = openings_by_space_side.get("%s|%s" % [space_id, side], [])
		if side.is_empty() or openings.is_empty():
			_build_polygon_wall_segment(
				"Wall_%s_%02d" % [space_id, edge_index], a, b, center.y, wall_height, wall_thickness, wall_color, self
			)
			continue

		var intervals := _solid_edge_intervals(a, b, side, center, openings)
		var axis_a := _edge_axis_value(a, side)
		var axis_b := _edge_axis_value(b, side)
		var denominator := axis_b - axis_a
		if absf(denominator) > POLYGON_EPSILON:
			for interval_index in range(intervals.size()):
				var interval: Vector2 = intervals[interval_index]
				var t0 := (interval.x - axis_a) / denominator
				var t1 := (interval.y - axis_a) / denominator
				var p0 := a.lerp(b, clampf(t0, 0.0, 1.0))
				var p1 := a.lerp(b, clampf(t1, 0.0, 1.0))
				_build_polygon_wall_segment(
					"Wall_%s_%02d_%02d" % [space_id, edge_index, interval_index], p0, p1, center.y, wall_height, wall_thickness, wall_color, self
				)

		# Preserve the legacy opening height contract: the lower part stays open,
		# while the remaining wall is restored as a lintel above the portal.
		var origin := center.x if side in ["north", "south"] else center.z
		for opening_index in range(openings.size()):
			var opening: Dictionary = openings[opening_index]
			var opening_height := clampf(
				float(opening.get("height", wall_height)), 0.0, wall_height
			)
			var lintel_height := wall_height - opening_height
			if lintel_height <= 0.02:
				continue
			var opening_center := origin + float(opening.get("offset", 0.0))
			var half_width := float(opening.get("width", 0.0)) * 0.5
			var lintel_start := Vector2.ZERO
			var lintel_end := Vector2.ZERO
			if side in ["north", "south"]:
				var fixed_z := center.z + (-size.y * 0.5 if side == "north" else size.y * 0.5)
				lintel_start = Vector2(opening_center - half_width, fixed_z)
				lintel_end = Vector2(opening_center + half_width, fixed_z)
			else:
				var fixed_x := center.x + (size.x * 0.5 if side == "east" else -size.x * 0.5)
				lintel_start = Vector2(fixed_x, opening_center - half_width)
				lintel_end = Vector2(fixed_x, opening_center + half_width)
			var edge_low := minf(axis_a, axis_b)
			var edge_high := maxf(axis_a, axis_b)
			var low := maxf(edge_low, opening_center - half_width)
			var high := minf(edge_high, opening_center + half_width)
			if high <= low + 0.02:
				continue
			if side in ["north", "south"]:
				lintel_start.x = low
				lintel_end.x = high
			else:
				lintel_start.y = low
				lintel_end.y = high
			_build_polygon_wall_segment(
				"WallLintel_%s_%02d_%02d" % [space_id, edge_index, opening_index],
				lintel_start,
				lintel_end,
				center.y + opening_height,
				lintel_height,
				wall_thickness,
				wall_color,
				self
			)


func _add_side_opening(target: Dictionary, side: String, offset: float, width: float) -> void:
	if not target.has(side) or width <= 0.0:
		return
	target[side].append({"offset": offset, "width": width})


func _edge_side(a: Vector2, b: Vector2, center: Vector3, size: Vector2) -> String:
	var north_z := center.z - size.y * 0.5
	var south_z := center.z + size.y * 0.5
	var west_x := center.x - size.x * 0.5
	var east_x := center.x + size.x * 0.5
	if absf(a.y - north_z) < 0.002 and absf(b.y - north_z) < 0.002:
		return "north"
	if absf(a.y - south_z) < 0.002 and absf(b.y - south_z) < 0.002:
		return "south"
	if absf(a.x - east_x) < 0.002 and absf(b.x - east_x) < 0.002:
		return "east"
	if absf(a.x - west_x) < 0.002 and absf(b.x - west_x) < 0.002:
		return "west"
	return ""


func _edge_axis_value(point: Vector2, side: String) -> float:
	return point.x if side in ["north", "south"] else point.y


func _solid_edge_intervals(
	a: Vector2,
	b: Vector2,
	side: String,
	center: Vector3,
	openings: Array
) -> Array[Vector2]:
	var axis_a := _edge_axis_value(a, side)
	var axis_b := _edge_axis_value(b, side)
	var low := minf(axis_a, axis_b)
	var high := maxf(axis_a, axis_b)
	var blocked: Array[Vector2] = []
	for opening: Dictionary in openings:
		var origin := center.x if side in ["north", "south"] else center.z
		var opening_center := origin + float(opening.get("offset", 0.0))
		var half_width := float(opening.get("width", 0.0)) * 0.5
		var clipped_start := maxf(low, opening_center - half_width)
		var clipped_end := minf(high, opening_center + half_width)
		if clipped_end > clipped_start + 0.001:
			blocked.append(Vector2(clipped_start, clipped_end))
	blocked.sort_custom(func(x: Vector2, y: Vector2) -> bool: return x.x < y.x)
	var merged: Array[Vector2] = []
	for interval: Vector2 in blocked:
		if merged.is_empty() or interval.x > merged.back().y + 0.001:
			merged.append(interval)
		else:
			var previous: Vector2 = merged.pop_back()
			merged.append(Vector2(previous.x, maxf(previous.y, interval.y)))
	var solid: Array[Vector2] = []
	var cursor := low
	for interval: Vector2 in merged:
		if interval.x > cursor + 0.01:
			solid.append(Vector2(cursor, interval.x))
		cursor = maxf(cursor, interval.y)
	if cursor < high - 0.01:
		solid.append(Vector2(cursor, high))
	if axis_a > axis_b:
		var reversed: Array[Vector2] = []
		for interval: Vector2 in solid:
			reversed.append(Vector2(interval.y, interval.x))
		solid = reversed
	return solid


func _build_polygon_wall_segment(
	node_name: String,
	start: Vector2,
	finish: Vector2,
	floor_y: float,
	height: float,
	thickness: float,
	color: Color,
	parent: Node3D
) -> void:
	var delta := finish - start
	var length := delta.length()
	if length < 0.04:
		return
	var body := StaticBody3D.new()
	body.name = node_name
	body.position = Vector3((start.x + finish.x) * 0.5, floor_y + height * 0.5, (start.y + finish.y) * 0.5)
	body.rotation.y = atan2(delta.x, delta.y)
	body.collision_layer = 1
	body.collision_mask = 1
	var dimensions := Vector3(thickness, height, length + thickness * 0.75)
	var collision := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = dimensions
	collision.shape = box
	body.add_child(collision)
	var visual := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = dimensions
	visual.mesh = mesh
	visual.material_override = _material(color)
	body.add_child(visual)
	parent.add_child(body)
	_generated_wall_records.append({"node": body, "position": body.position, "size": dimensions, "polygon_segment": true})


func _build_polygon_connectors(
	layout: Dictionary,
	wall_thickness: float,
	floor_thickness: float
) -> void:
	for entry: Dictionary in layout.get("connectors", []):
		var connector_id := str(entry.get("connector_id", ""))
		var footprint := _to_polygon(entry.get("footprint", []))
		var left := _to_polygon(entry.get("left_boundary", []))
		var right := _to_polygon(entry.get("right_boundary", []))
		if footprint.size() < 4 or left.size() < 2 or right.size() < 2:
			continue
		var start := _to_vector3(entry.get("start", []))
		var wall_height := float(entry.get("wall_height", DEFAULT_WALL_HEIGHT))
		var floor_polygons: Array[PackedVector2Array] = [footprint]
		_build_polygon_floor("connector_%s" % connector_id, floor_polygons, start.y, floor_thickness)
		var root := Node3D.new()
		root.name = "Connector_%s" % connector_id
		add_child(root)
		var boundary_mode := str(entry.get("boundary_mode", "architectural"))
		if boundary_mode == "vegetation":
			_build_connector_vegetation_edge(
				root, "ConnectorTrees_L_%s" % connector_id, left, 1.0, start.y, int(connector_id.hash())
			)
			_build_connector_vegetation_edge(
				root, "ConnectorTrees_R_%s" % connector_id, right, -1.0, start.y, int(connector_id.hash()) + 31
			)
		elif boundary_mode not in ["open", "none", "unbounded"]:
			var connector_color := WALL_COLOR
			var connector_thickness := wall_thickness
			if boundary_mode == "natural":
				connector_color = Color(0.29, 0.28, 0.25)
				connector_thickness = maxf(wall_thickness, 0.42)
			for i in range(left.size() - 1):
				_build_polygon_wall_segment(
					"ConnectorWall_L_%s_%02d" % [connector_id, i], left[i], left[i + 1], start.y, wall_height, connector_thickness, connector_color, root
				)
			for i in range(right.size() - 1):
				_build_polygon_wall_segment(
					"ConnectorWall_R_%s_%02d" % [connector_id, i], right[i], right[i + 1], start.y, wall_height, connector_thickness, connector_color, root
				)
		connector_nodes[connector_id] = root


func _build_connector_vegetation_edge(
	parent: Node3D,
	name_prefix: String,
	points: PackedVector2Array,
	outward_sign: float,
	floor_y: float,
	seed: int
) -> void:
	var index := 0
	for segment_index in range(points.size() - 1):
		var a := points[segment_index]
		var b := points[segment_index + 1]
		var delta := b - a
		var length := delta.length()
		if length < 0.9:
			continue
		var tangent := delta / length
		var outward := Vector2(-tangent.y, tangent.x) * outward_sign
		var count := maxi(1, ceili(length / 2.8))
		for sample_index in range(count):
			var t := (float(sample_index) + 0.5) / float(count)
			var rng := RandomNumberGenerator.new()
			rng.seed = absi(seed + segment_index * 193 + sample_index * 17)
			var point := a.lerp(b, t) + outward * rng.randf_range(0.35, 0.85)
			var radius := rng.randf_range(0.20, 0.38)
			var height := rng.randf_range(2.0, 3.2)
			var body := StaticBody3D.new()
			body.name = "%s_%03d" % [name_prefix, index]
			body.position = Vector3(point.x, floor_y + height * 0.5, point.y)
			body.collision_layer = 1
			body.collision_mask = 1
			var collision := CollisionShape3D.new()
			var cylinder := CylinderShape3D.new()
			cylinder.radius = radius
			cylinder.height = height
			collision.shape = cylinder
			body.add_child(collision)
			var visual := MeshInstance3D.new()
			var mesh := CylinderMesh.new()
			mesh.top_radius = radius * 0.8
			mesh.bottom_radius = radius
			mesh.height = height
			visual.mesh = mesh
			visual.material_override = _material(Color(0.20, 0.25, 0.19))
			body.add_child(visual)
			parent.add_child(body)
			index += 1


func _build_polygon_boundary_obstacles(
	space_id: String,
	boundary: PackedVector2Array,
	center: Vector3,
	size: Vector2,
	design: LevelDesignModel,
	transition_layouts: Array
) -> void:
	var portals: Array[Dictionary] = []
	for raw_entry: Variant in transition_layouts:
		if typeof(raw_entry) != TYPE_DICTIONARY:
			continue
		var entry: Dictionary = raw_entry
		var transition_id := str(entry.get("transition_id", ""))
		if not design.transitions.has(transition_id):
			continue
		var transition: Dictionary = design.transitions[transition_id]
		if str(transition.get("from_space_id", "")) == space_id:
			portals.append({"side": str(entry.get("from_side", "")), "offset": float(entry.get("from_offset", 0.0)), "width": float(entry.get("width", 0.0))})
		if str(transition.get("to_space_id", "")) == space_id:
			portals.append({"side": str(entry.get("to_side", "")), "offset": float(entry.get("to_offset", 0.0)), "width": float(entry.get("width", 0.0))})

	var obstacle_index := 0
	for edge_index in range(boundary.size()):
		var a := boundary[edge_index]
		var b := boundary[(edge_index + 1) % boundary.size()]
		var edge := b - a
		var length := edge.length()
		if length < 1.0:
			continue
		var side := _edge_side(a, b, center, size)
		var count := maxi(1, ceili(length / 2.4))
		for sample_index in range(count):
			var t := (float(sample_index) + 0.5) / float(count)
			if not side.is_empty() and _point_near_portal(side, _edge_axis_value(a.lerp(b, t), side), center, portals):
				continue
			var point := a.lerp(b, t)
			var rng := RandomNumberGenerator.new()
			rng.seed = absi(int(space_id.hash()) + edge_index * 97 + sample_index * 13)
			var radius := rng.randf_range(0.22, 0.42)
			var height := rng.randf_range(2.2, 3.4)
			var body := StaticBody3D.new()
			body.name = "BoundaryTree_%s_%03d" % [space_id, obstacle_index]
			body.position = Vector3(point.x, center.y + height * 0.5, point.y)
			body.collision_layer = 1
			body.collision_mask = 1
			var collision := CollisionShape3D.new()
			var cylinder := CylinderShape3D.new()
			cylinder.radius = radius
			cylinder.height = height
			collision.shape = cylinder
			body.add_child(collision)
			var visual := MeshInstance3D.new()
			var mesh := CylinderMesh.new()
			mesh.top_radius = radius * 0.8
			mesh.bottom_radius = radius
			mesh.height = height
			visual.mesh = mesh
			visual.material_override = _material(Color(0.20, 0.25, 0.19))
			body.add_child(visual)
			add_child(body)
			obstacle_index += 1


func _point_near_portal(side: String, world_axis: float, center: Vector3, portals: Array) -> bool:
	var origin := center.x if side in ["north", "south"] else center.z
	for portal: Dictionary in portals:
		if str(portal.get("side", "")) != side:
			continue
		var portal_center := origin + float(portal.get("offset", 0.0))
		var half_width := float(portal.get("width", 0.0)) * 0.5 + 0.65
		if absf(world_axis - portal_center) <= half_width:
			return true
	return false


func _build_polygon_space_area(space_id: String, center: Vector3, size: Vector2) -> void:
	# This trigger is intentionally a broad-phase box. Physical floors and walls
	# use the real polygon; the legacy Area3D API remains compatible.
	var area := Area3D.new()
	area.name = "SpaceArea_%s" % space_id
	area.collision_layer = 0
	area.collision_mask = 1
	var collision := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(maxf(0.5, size.x - 0.12), 2.2, maxf(0.5, size.y - 0.12))
	collision.shape = box
	area.add_child(collision)
	area.position = center + Vector3(0.0, 1.1, 0.0)
	area.set_meta("space_id", space_id)
	add_child(area)
	space_areas[space_id] = area


func _camera_layout_with_connector_bounds(layout: Dictionary) -> Dictionary:
	var result: Dictionary = layout.duplicate(true)
	var spaces: Array = result.get("spaces", []).duplicate(true)
	for connector: Dictionary in result.get("connectors", []):
		var footprint := _to_polygon(connector.get("footprint", []))
		if footprint.is_empty():
			continue
		var min_x := INF
		var min_z := INF
		var max_x := -INF
		var max_z := -INF
		for point: Vector2 in footprint:
			min_x = minf(min_x, point.x)
			min_z = minf(min_z, point.y)
			max_x = maxf(max_x, point.x)
			max_z = maxf(max_z, point.y)
		spaces.append({
			"center": [(min_x + max_x) * 0.5, float(connector.start[1]), (min_z + max_z) * 0.5],
			"size": [max_x - min_x, max_z - min_z]
		})
	result["spaces"] = spaces
	return result


func _extruded_polygon_faces(
	polygons: Array[PackedVector2Array],
	top_y: float,
	thickness: float
) -> PackedVector3Array:
	var faces := PackedVector3Array()
	var bottom_y := top_y - thickness

	for polygon: PackedVector2Array in polygons:
		if polygon.size() < 3:
			continue

		var indices := Geometry2D.triangulate_polygon(polygon)
		if indices.is_empty():
			continue

		# Top and bottom caps use explicitly oriented triangles. This avoids
		# relying on the winding returned by Geometry2D for a 3D render surface.
		for i in range(0, indices.size(), 3):
			var triangle_a := polygon[indices[i]]
			var triangle_b := polygon[indices[i + 1]]
			var triangle_c := polygon[indices[i + 2]]

			var cap_top_a := Vector3(triangle_a.x, top_y, triangle_a.y)
			var cap_top_b := Vector3(triangle_b.x, top_y, triangle_b.y)
			var cap_top_c := Vector3(triangle_c.x, top_y, triangle_c.y)
			faces.append_array(_oriented_triangle(cap_top_a, cap_top_b, cap_top_c, Vector3.UP))

			var cap_bottom_a := Vector3(triangle_a.x, bottom_y, triangle_a.y)
			var cap_bottom_b := Vector3(triangle_b.x, bottom_y, triangle_b.y)
			var cap_bottom_c := Vector3(triangle_c.x, bottom_y, triangle_c.y)
			faces.append_array(_oriented_triangle(cap_bottom_a, cap_bottom_b, cap_bottom_c, Vector3.DOWN))

		# Close the slab along each polygon boundary. When a floor opening was
		# subtracted, each remaining polygon piece gets its own closed boundary.
		var winding := _signed_area_static(polygon)
		for edge_index in range(polygon.size()):
			var edge_start := polygon[edge_index]
			var edge_end := polygon[(edge_index + 1) % polygon.size()]
			var edge := edge_end - edge_start
			if edge.length() <= POLYGON_EPSILON:
				continue

			var outward_2d := Vector2(edge.y, -edge.x)
			if winding < 0.0:
				outward_2d = -outward_2d
			var outward := Vector3(outward_2d.x, 0.0, outward_2d.y).normalized()

			var wall_top_start := Vector3(edge_start.x, top_y, edge_start.y)
			var wall_top_end := Vector3(edge_end.x, top_y, edge_end.y)
			var wall_bottom_start := Vector3(edge_start.x, bottom_y, edge_start.y)
			var wall_bottom_end := Vector3(edge_end.x, bottom_y, edge_end.y)
			faces.append_array(_oriented_triangle(wall_top_start, wall_top_end, wall_bottom_end, outward))
			faces.append_array(_oriented_triangle(wall_top_start, wall_bottom_end, wall_bottom_start, outward))

	return faces


func _oriented_triangle(
	a: Vector3,
	b: Vector3,
	c: Vector3,
	desired_normal: Vector3
) -> PackedVector3Array:
	var triangle := PackedVector3Array()
	var cross := (b - a).cross(c - a)
	if cross.length_squared() <= 0.0000001:
		return triangle
	if cross.dot(desired_normal) < 0.0:
		var swap := b
		b = c
		c = swap
	triangle.append(a)
	triangle.append(b)
	triangle.append(c)
	return triangle


func _mesh_from_faces(faces: PackedVector3Array) -> ArrayMesh:
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = faces

	# Use actual face normals rather than assigning UP to every triangle.
	# This matters for the newly closed side walls and underside of the slab.
	var normals := PackedVector3Array()
	for i in range(0, faces.size(), 3):
		var normal := (faces[i + 1] - faces[i]).cross(faces[i + 2] - faces[i])
		if normal.length_squared() <= 0.0000001:
			normal = Vector3.UP
		else:
			normal = normal.normalized()
		normals.append(normal)
		normals.append(normal)
		normals.append(normal)

	arrays[Mesh.ARRAY_NORMAL] = normals
	var mesh := ArrayMesh.new()
	if not faces.is_empty():
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _to_polygon(value: Variant) -> PackedVector2Array:
	return _to_polygon_static(value)


static func _to_polygon_static(value: Variant) -> PackedVector2Array:
	var result := PackedVector2Array()
	if typeof(value) != TYPE_ARRAY:
		return result
	for raw_point: Variant in value:
		if typeof(raw_point) == TYPE_ARRAY and raw_point.size() == 2:
			result.append(Vector2(float(raw_point[0]), float(raw_point[1])))
		elif raw_point is Vector2:
			result.append(raw_point)
	return result


static func _signed_area_static(polygon: PackedVector2Array) -> float:
	var area := 0.0
	for i in range(polygon.size()):
		var a := polygon[i]
		var b := polygon[(i + 1) % polygon.size()]
		area += a.x * b.y - b.x * a.y
	return area * 0.5


static func _has_self_intersections_static(polygon: PackedVector2Array) -> bool:
	for i in range(polygon.size()):
		var a := polygon[i]
		var b := polygon[(i + 1) % polygon.size()]
		for j in range(i + 1, polygon.size()):
			if j == i or j == (i + 1) % polygon.size() or (j + 1) % polygon.size() == i:
				continue
			var c := polygon[j]
			var d := polygon[(j + 1) % polygon.size()]
			var o1 := _orientation_static(a, b, c)
			var o2 := _orientation_static(a, b, d)
			var o3 := _orientation_static(c, d, a)
			var o4 := _orientation_static(c, d, b)
			if o1 * o2 < -POLYGON_EPSILON and o3 * o4 < -POLYGON_EPSILON:
				return true
	return false


static func _orientation_static(a: Vector2, b: Vector2, c: Vector2) -> float:
	return (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
