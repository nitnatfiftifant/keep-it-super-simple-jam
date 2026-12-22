extends Node3D
class_name LevelDesignBlockoutBuilder

const LayoutValidator = preload("res://gameplay/level_design_layout_validator.gd")

const DEFAULT_WALL_HEIGHT := 3.2
const DEFAULT_WALL_THICKNESS := 0.22
const DEFAULT_FLOOR_THICKNESS := 0.28

var space_areas: Dictionary = {}
var entity_areas: Dictionary = {}
var gate_bodies: Dictionary = {}
var space_centers: Dictionary = {}
var space_sizes: Dictionary = {}
var space_quest_locations: Dictionary = {}
var transition_ports: Dictionary = {}
var _active_design: LevelDesignModel
var _active_layout_spaces: Array = []

func build(quest_model: Variant, design: LevelDesignModel, layout: Dictionary) -> bool:
	_clear_state()
	_active_design = design
	var layout_spaces_value: Variant = layout.get("spaces", [])
	if typeof(layout_spaces_value) == TYPE_ARRAY:
		_active_layout_spaces = layout_spaces_value
	var issues: Array = LayoutValidator.validate(design, layout, str(quest_model.start_location_id))
	for issue: Dictionary in issues:
		var message := "Level Design Layout [%s]: %s" % [str(issue.get("code", "UNKNOWN")), str(issue.get("message", ""))]
		if str(issue.get("severity", "ERROR")) == "ERROR":
			push_error(message)
		else:
			push_warning(message)
	if _has_errors(issues):
		return false

	var wall_height := float(layout.get("wall_height", DEFAULT_WALL_HEIGHT))
	var wall_thickness := float(layout.get("wall_thickness", DEFAULT_WALL_THICKNESS))
	var floor_thickness := float(layout.get("floor_thickness", DEFAULT_FLOOR_THICKNESS))
	var floor_color := Color(0.19, 0.205, 0.21)
	var wall_color := Color(0.32, 0.34, 0.35)

	var raw_spaces: Array = layout.get("spaces", [])
	for raw_space: Dictionary in raw_spaces:
		var space_id := str(raw_space.get("space_id", ""))
		var center := _to_vector3(raw_space.get("center", []))
		var size := _to_vector2(raw_space.get("size", []))
		space_centers[space_id] = center
		space_sizes[space_id] = size
		space_quest_locations[space_id] = str(design.spaces[space_id].get("quest_location_id", ""))

	var openings_by_space_side := _collect_openings(layout)
	var wall_lines: Dictionary = {}
	for space_id: String in space_centers:
		var center: Vector3 = space_centers[space_id]
		var size: Vector2 = space_sizes[space_id]
		_build_floor(space_id, center, size, floor_thickness, floor_color)
		_collect_space_walls(space_id, center, size, openings_by_space_side, wall_height, wall_thickness, wall_lines)
		_build_space_area(space_id, center, size)
	_build_merged_walls(wall_lines, wall_color)

	var raw_transitions: Array = layout.get("transitions", [])
	for transition_layout: Dictionary in raw_transitions:
		var transition_id := str(transition_layout.get("transition_id", ""))
		var transition: Dictionary = design.transitions[transition_id]
		transition_ports[transition_id] = _get_transition_port(transition, transition_layout)
		var gate_id := str(transition.get("gate_id", ""))
		if not gate_id.is_empty():
			_build_gate(gate_id, transition, transition_layout, wall_height, wall_thickness)

	_build_landmarks(design, layout)
	_build_placed_entities(quest_model, design, layout)
	return true

func open_gate(gate_id: String, lift_height: float = 3.8, duration: float = 0.85) -> void:
	if not gate_bodies.has(gate_id):
		return
	var body: StaticBody3D = gate_bodies[gate_id]
	if not is_instance_valid(body) or bool(body.get_meta("is_open", false)):
		return
	body.set_meta("is_open", true)
	var tween := create_tween()
	tween.tween_property(body, "position:y", body.position.y + lift_height, duration).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	tween.finished.connect(_on_gate_open_animation_finished.bind(body))

func _on_gate_open_animation_finished(body: StaticBody3D) -> void:
	if not is_instance_valid(body):
		return
	for child in body.get_children():
		if child is CollisionShape3D:
			child.disabled = true

func remove_entity(entity_id: String) -> void:
	if not entity_areas.has(entity_id):
		return
	var area: Area3D = entity_areas[entity_id]
	if is_instance_valid(area):
		area.queue_free()
	entity_areas.erase(entity_id)

func _clear_state() -> void:
	for child in get_children():
		child.queue_free()
	space_areas.clear()
	entity_areas.clear()
	gate_bodies.clear()
	space_centers.clear()
	space_sizes.clear()
	space_quest_locations.clear()
	transition_ports.clear()
	_active_design = null
	_active_layout_spaces.clear()

func _collect_openings(layout: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	for raw: Variant in layout.get("transitions", []):
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var entry: Dictionary = raw
		var transition_id := str(entry.get("transition_id", ""))
		var transition: Dictionary = _active_design.transitions.get(transition_id, {})
		if transition.is_empty():
			continue
		_add_opening(result, str(transition.get("from_space_id", "")), str(entry.get("from_side", "")), float(entry.get("from_offset", 0.0)), float(entry.get("width", 2.2)))
		_add_opening(result, str(transition.get("to_space_id", "")), str(entry.get("to_side", "")), float(entry.get("to_offset", 0.0)), float(entry.get("width", 2.2)))
	return result

func _add_opening(target: Dictionary, space_id: String, side: String, offset: float, width: float) -> void:
	var key := "%s|%s" % [space_id, side]
	if not target.has(key):
		target[key] = []
	target[key].append({"offset": offset, "width": width})

func _build_floor(space_id: String, center: Vector3, size: Vector2, thickness: float, color: Color) -> void:
	var body := StaticBody3D.new()
	body.name = "Floor_%s" % space_id
	body.position = center + Vector3(0, -thickness * 0.5, 0)
	var shape_node := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(size.x, thickness, size.y)
	shape_node.shape = shape
	body.add_child(shape_node)
	var visual := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = shape.size
	visual.mesh = mesh
	visual.material_override = _material(color)
	body.add_child(visual)
	add_child(body)

func _collect_space_walls(space_id: String, center: Vector3, size: Vector2, openings: Dictionary, wall_height: float, wall_thickness: float, wall_lines: Dictionary) -> void:
	_add_wall_line(wall_lines, "x", center.z - size.y * 0.5, center.y + wall_height * 0.5, wall_height, wall_thickness, -size.x * 0.5, size.x * 0.5, _get_openings(openings, space_id, "north"))
	_add_wall_line(wall_lines, "x", center.z + size.y * 0.5, center.y + wall_height * 0.5, wall_height, wall_thickness, -size.x * 0.5, size.x * 0.5, _get_openings(openings, space_id, "south"))
	_add_wall_line(wall_lines, "z", center.x - size.x * 0.5, center.y + wall_height * 0.5, wall_height, wall_thickness, -size.y * 0.5, size.y * 0.5, _get_openings(openings, space_id, "west"))
	_add_wall_line(wall_lines, "z", center.x + size.x * 0.5, center.y + wall_height * 0.5, wall_height, wall_thickness, -size.y * 0.5, size.y * 0.5, _get_openings(openings, space_id, "east"))

func _add_wall_line(target: Dictionary, axis: String, fixed: float, y_center: float, height: float, thickness: float, range_start: float, range_end: float, openings: Array) -> void:
	var solid_ranges: Array = []
	var sorted_openings: Array = openings.duplicate(true)
	sorted_openings.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["offset"]) < float(b["offset"]))
	var cursor := range_start
	for opening: Dictionary in sorted_openings:
		var half_width := float(opening["width"]) * 0.5
		var opening_start := clampf(float(opening["offset"]) - half_width, range_start, range_end)
		var opening_end := clampf(float(opening["offset"]) + half_width, range_start, range_end)
		if opening_start > cursor + 0.02:
			solid_ranges.append(Vector2(cursor, opening_start))
		cursor = maxf(cursor, opening_end)
	if cursor < range_end - 0.02:
		solid_ranges.append(Vector2(cursor, range_end))
	var key := "%s|%.3f|%.3f|%.3f|%.3f" % [axis, fixed, y_center, height, thickness]
	if not target.has(key):
		target[key] = {"axis": axis, "fixed": fixed, "y": y_center, "height": height, "thickness": thickness, "ranges": []}
	var line: Dictionary = target[key]
	for solid_range: Vector2 in solid_ranges:
		line["ranges"].append(solid_range)
	target[key] = line

func _build_merged_walls(wall_lines: Dictionary, color: Color) -> void:
	for line_key: String in wall_lines:
		var line: Dictionary = wall_lines[line_key]
		var ranges: Array = line["ranges"]
		ranges.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
		var merged: Array[Vector2] = []
		for current: Vector2 in ranges:
			if merged.is_empty() or current.x > merged[merged.size() - 1].y + 0.02:
				merged.append(current)
			else:
				var previous: Vector2 = merged.pop_back()
				merged.append(Vector2(previous.x, maxf(previous.y, current.y)))
		for segment: Vector2 in merged:
			var length := segment.y - segment.x
			if length <= 0.02:
				continue
			var position := Vector3.ZERO
			var wall_size := Vector3.ZERO
			if str(line["axis"]) == "x":
				position = Vector3((segment.x + segment.y) * 0.5, float(line["y"]), float(line["fixed"]))
				wall_size = Vector3(length, float(line["height"]), float(line["thickness"]))
			else:
				position = Vector3(float(line["fixed"]), float(line["y"]), (segment.x + segment.y) * 0.5)
				wall_size = Vector3(float(line["thickness"]), float(line["height"]), length)
			_add_static_box("Wall", position, wall_size, color)

func _build_space_area(space_id: String, center: Vector3, size: Vector2) -> void:
	var area := Area3D.new()
	area.name = "SpaceArea_%s" % space_id
	area.collision_layer = 0
	area.collision_mask = 1
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(maxf(0.5, size.x - 0.12), 2.2, maxf(0.5, size.y - 0.12))
	collision.shape = shape
	area.add_child(collision)
	area.position = center + Vector3(0, 1.1, 0)
	area.set_meta("space_id", space_id)
	add_child(area)
	space_areas[space_id] = area

func _build_gate(gate_id: String, transition: Dictionary, entry: Dictionary, wall_height: float, wall_thickness: float) -> void:
	var from_id := str(transition.get("from_space_id", ""))
	var from_space_layout := _find_space_layout(from_id)
	if from_space_layout.is_empty():
		return
	var side := str(entry.get("from_side", ""))
	var offset := float(entry.get("from_offset", 0.0))
	var port := _port_position(from_space_layout, side, offset)
	var width := float(entry.get("width", 2.2))
	var door_height := minf(float(entry.get("height", 2.5)), wall_height - 0.2)
	var door_size := Vector3(width, door_height, wall_thickness * 1.25)
	if side in ["east", "west"]:
		door_size = Vector3(wall_thickness * 1.25, door_height, width)
	var body := StaticBody3D.new()
	body.name = "Gate_%s" % gate_id
	body.position = port + Vector3(0, door_height * 0.5, 0)
	body.collision_layer = 1
	body.collision_mask = 1
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = door_size
	collision.shape = shape
	body.add_child(collision)
	var visual := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = door_size
	visual.mesh = mesh
	visual.material_override = _material(Color(0.12, 0.16, 0.18))
	body.add_child(visual)
	body.set_meta("is_open", false)
	add_child(body)
	gate_bodies[gate_id] = body

func _build_placed_entities(quest_model: Variant, design: LevelDesignModel, layout: Dictionary) -> void:
	var anchor_positions: Dictionary = layout.get("anchor_positions", {})
	for placement_id: String in design.event_placements:
		var placement: Dictionary = design.event_placements[placement_id]
		var entity_id := str(placement.get("entity_id", ""))
		if entity_id.is_empty() or not quest_model.entities.has(entity_id):
			continue
		var anchor_id := str(placement.get("anchor_id", ""))
		if anchor_id.is_empty() or not anchor_positions.has(anchor_id):
			continue
		var anchor_layout: Dictionary = anchor_positions[anchor_id]
		var position := _to_vector3(anchor_layout.get("position", []))
		var size := _to_vector3(anchor_layout.get("display_size", [0.55, 0.55, 0.55]))
		var rotation_y := deg_to_rad(float(anchor_layout.get("rotation_y_degrees", 0.0)))
		_build_entity(quest_model.get_entity(entity_id), entity_id, position, size, rotation_y)

func _build_entity(entity: Dictionary, entity_id: String, position: Vector3, display_size: Vector3, rotation_y: float) -> void:
	var area := Area3D.new()
	area.name = "EntityArea_%s" % entity_id
	area.collision_layer = 2
	area.collision_mask = 0
	area.position = position
	area.rotation.y = rotation_y
	area.set_meta("entity_id", entity_id)
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(maxf(display_size.x + 0.45, 0.85), maxf(display_size.y + 0.65, 1.0), maxf(display_size.z + 0.45, 0.85))
	collision.position.y = maxf(display_size.y * 0.35, 0.25)
	collision.shape = shape
	area.add_child(collision)
	var entity_type := str(entity.get("type", ""))
	if entity_type != "gate":
		var visual := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = display_size
		visual.mesh = mesh
		visual.position.y = display_size.y * 0.5
		visual.material_override = _material(_entity_color(entity_type))
		area.add_child(visual)
	else:
		var keypad := MeshInstance3D.new()
		var keypad_mesh := BoxMesh.new()
		keypad_mesh.size = Vector3(0.22, 0.34, 0.12)
		keypad.mesh = keypad_mesh
		keypad.position = Vector3(0.0, 1.05, -0.5)
		keypad.material_override = _material(Color(0.20, 0.52, 0.58))
		area.add_child(keypad)
	add_child(area)
	entity_areas[entity_id] = area

func _build_landmarks(design: LevelDesignModel, layout: Dictionary) -> void:
	var positions: Dictionary = layout.get("landmark_positions", {})
	for landmark_id: String in design.landmarks:
		if not positions.has(landmark_id):
			continue
		var landmark: Dictionary = design.landmarks[landmark_id]
		var position := _to_vector3(positions[landmark_id])
		var body := StaticBody3D.new()
		body.name = "Landmark_%s" % landmark_id
		body.position = position
		body.collision_layer = 1
		body.collision_mask = 1
		var visual := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = Vector3(0.8, 1.1, 0.8) if str(landmark.get("kind", "")) == "functional" else Vector3(0.4, 1.8, 0.4)
		visual.mesh = mesh
		visual.position.y = mesh.size.y * 0.5
		visual.material_override = _material(Color(0.42, 0.47, 0.48))
		body.add_child(visual)
		add_child(body)

func _add_static_box(node_name: String, position: Vector3, size: Vector3, color: Color) -> void:
	var body := StaticBody3D.new()
	body.name = node_name
	body.position = position
	body.collision_layer = 1
	body.collision_mask = 1
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	body.add_child(collision)
	var visual := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	visual.mesh = mesh
	visual.material_override = _material(color)
	body.add_child(visual)
	add_child(body)

func _find_space_layout(space_id: String) -> Dictionary:
	for raw: Variant in _active_layout_spaces:
		if typeof(raw) == TYPE_DICTIONARY and str(raw.get("space_id", "")) == space_id:
			return raw
	return {}

func _get_transition_port(transition: Dictionary, entry: Dictionary) -> Vector3:
	var from_layout := _find_space_layout(str(transition.get("from_space_id", "")))
	return _port_position(from_layout, str(entry.get("from_side", "")), float(entry.get("from_offset", 0.0)))

func _port_position(space_layout: Dictionary, side: String, offset: float) -> Vector3:
	var center := _to_vector3(space_layout.get("center", []))
	var size := _to_vector2(space_layout.get("size", []))
	match side:
		"north": return center + Vector3(offset, 0.0, -size.y * 0.5)
		"south": return center + Vector3(offset, 0.0, size.y * 0.5)
		"east": return center + Vector3(size.x * 0.5, 0.0, offset)
		"west": return center + Vector3(-size.x * 0.5, 0.0, offset)
	return center

func _get_openings(openings: Dictionary, space_id: String, side: String) -> Array:
	return openings.get("%s|%s" % [space_id, side], [])

func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.88
	return material

func _entity_color(entity_type: String) -> Color:
	match entity_type:
		"item_key": return Color(0.30, 0.62, 0.72)
		"item_tool": return Color(0.75, 0.49, 0.24)
		"mechanism": return Color(0.43, 0.48, 0.49)
		"objective": return Color(0.72, 0.68, 0.48)
	return Color(0.55, 0.58, 0.58)

func _to_vector3(value: Variant) -> Vector3:
	if typeof(value) != TYPE_ARRAY or value.size() != 3:
		return Vector3.ZERO
	return Vector3(float(value[0]), float(value[1]), float(value[2]))

func _to_vector2(value: Variant) -> Vector2:
	if typeof(value) != TYPE_ARRAY or value.size() != 2:
		return Vector2.ZERO
	return Vector2(float(value[0]), float(value[1]))

func _has_errors(issues: Array) -> bool:
	for issue: Dictionary in issues:
		if str(issue.get("severity", "ERROR")) == "ERROR":
			return true
	return false
