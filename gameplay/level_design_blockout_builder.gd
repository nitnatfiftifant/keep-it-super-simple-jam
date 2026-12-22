extends Node3D
class_name LevelDesignBlockoutBuilder

const LayoutValidator = preload("res://gameplay/level_design_layout_validator.gd")

const DEFAULT_WALL_HEIGHT := 3.2
const DEFAULT_WALL_THICKNESS := 0.22
const DEFAULT_FLOOR_THICKNESS := 0.28
const DEFAULT_DOOR_OPENING_HEIGHT := 2.5

@export var debug_geometry := true

var space_areas: Dictionary = {}
var entity_areas: Dictionary = {}
var gate_bodies: Dictionary = {}
var space_centers: Dictionary = {}
var space_sizes: Dictionary = {}
var space_quest_locations: Dictionary = {}
var transition_ports: Dictionary = {}
var _active_design: LevelDesignModel
var _active_layout_spaces: Array = []
var _generated_wall_records: Array[Dictionary] = []
var last_geometry_audit: Dictionary = {}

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

	if debug_geometry:
		_print_geometry_header(layout)
	var openings_by_space_side := _collect_openings(layout)
	var wall_lines: Dictionary = {}
	for space_id: String in space_centers:
		var center: Vector3 = space_centers[space_id]
		var size: Vector2 = space_sizes[space_id]
		if debug_geometry:
			_print_space_bounds(space_id, center, size)
		_build_floor(space_id, center, size, floor_thickness, floor_color)
		_collect_space_walls(space_id, center, size, openings_by_space_side, wall_height, wall_thickness, wall_lines)
		_build_space_area(space_id, center, size)
	if debug_geometry:
		_print_wall_line_summary(wall_lines)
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
	if debug_geometry:
		_audit_generated_geometry(layout, wall_height, wall_thickness)
		if not bool(last_geometry_audit.get("valid", false)):
			return false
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
	_generated_wall_records.clear()
	last_geometry_audit.clear()
	_active_design = null
	_active_layout_spaces.clear()

func _collect_openings(layout: Dictionary) -> Dictionary:
	var result: Dictionary = {}

	var wall_height_by_space: Dictionary = layout.get(
		"wall_height_by_space",
		{}
	)

	var connector_height_by_transition: Dictionary = {}

	for raw_connector: Variant in layout.get("connectors", []):
		if typeof(raw_connector) != TYPE_DICTIONARY:
			continue

		var connector: Dictionary = raw_connector
		var tid := str(connector.get("transition_id", ""))

		if not tid.is_empty():
			connector_height_by_transition[tid] = float(
				connector.get("wall_height", 3.2)
			)

	for raw: Variant in layout.get("transitions", []):
		if typeof(raw) != TYPE_DICTIONARY:
			continue

		var entry: Dictionary = raw
		var transition_id := str(entry.get("transition_id", ""))

		var transition: Dictionary = _active_design.transitions.get(
			transition_id,
			{}
		)

		if transition.is_empty():
			continue

		var from_id := str(transition.get("from_space_id", ""))
		var to_id := str(transition.get("to_space_id", ""))

		var from_height := float(
			wall_height_by_space.get(from_id, DEFAULT_WALL_HEIGHT)
		)

		var to_height := float(
			wall_height_by_space.get(to_id, DEFAULT_WALL_HEIGHT)
		)

		var opening_height := minf(
			minf(
				float(
					transition.get(
						"opening_height_m",
						DEFAULT_DOOR_OPENING_HEIGHT
					)
				),
				from_height
			),
			to_height
		)
		
		var width := float(entry.get("width", 2.2))

		_add_opening(
			result,
			from_id,
			str(entry.get("from_side", "")),
			float(entry.get("from_offset", 0.0)),
			width,
			opening_height
		)

		_add_opening(
			result,
			to_id,
			str(entry.get("to_side", "")),
			float(entry.get("to_offset", 0.0)),
			width,
			opening_height
		)

		if debug_geometry:
			var from_port := _port_position(
				_find_space_layout(from_id),
				str(entry.get("from_side", "")),
				float(entry.get("from_offset", 0.0))
			)

			var to_port := _port_position(
				_find_space_layout(to_id),
				str(entry.get("to_side", "")),
				float(entry.get("to_offset", 0.0))
			)

			print(
				"[BLOCKOUT][OPENING] %s | %s/%s -> %s/%s | width=%.2f height=%.2f | ports %s -> %s" % [
					transition_id,
					from_id,
					str(entry.get("from_side", "")),
					to_id,
					str(entry.get("to_side", "")),
					width,
					opening_height,
					_v3(from_port),
					_v3(to_port)
				]
			)

	return result


func _add_opening(
	target: Dictionary,
	space_id: String,
	side: String,
	offset: float,
	width: float,
	height: float
) -> void:
	var key := "%s|%s" % [space_id, side]

	if not target.has(key):
		target[key] = []

	target[key].append({
		"offset": offset,
		"width": width,
		"height": height
	})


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
	# Wall segment ranges are WORLD coordinates. Offsets in transition data are local to the space,
	# therefore convert each range by adding the corresponding center coordinate here.
	_add_wall_line(wall_lines, "x", center.z - size.y * 0.5, center.y + wall_height * 0.5, wall_height, wall_thickness, center.x - size.x * 0.5, center.x + size.x * 0.5, center.x, _get_openings(openings, space_id, "north"), space_id, "north")
	_add_wall_line(wall_lines, "x", center.z + size.y * 0.5, center.y + wall_height * 0.5, wall_height, wall_thickness, center.x - size.x * 0.5, center.x + size.x * 0.5, center.x, _get_openings(openings, space_id, "south"), space_id, "south")
	_add_wall_line(wall_lines, "z", center.x - size.x * 0.5, center.y + wall_height * 0.5, wall_height, wall_thickness, center.z - size.y * 0.5, center.z + size.y * 0.5, center.z, _get_openings(openings, space_id, "west"), space_id, "west")
	_add_wall_line(wall_lines, "z", center.x + size.x * 0.5, center.y + wall_height * 0.5, wall_height, wall_thickness, center.z - size.y * 0.5, center.z + size.y * 0.5, center.z, _get_openings(openings, space_id, "east"), space_id, "east")

func _add_wall_line(
	target: Dictionary,
	axis: String,
	fixed: float,
	y_center: float,
	height: float,
	thickness: float,
	range_start: float,
	range_end: float,
	local_origin: float,
	openings: Array,
	space_id: String,
	side: String
) -> void:
	var solid_ranges: Array[Vector2] = []
	var sorted_openings: Array = openings.duplicate(true)

	sorted_openings.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool:
			return float(a["offset"]) < float(b["offset"])
	)

	var world_openings: Array[Dictionary] = []
	var cursor := range_start

	for opening: Dictionary in sorted_openings:
		var half_width := float(opening["width"]) * 0.5

		var opening_start := clampf(
			local_origin + float(opening["offset"]) - half_width,
			range_start,
			range_end
		)

		var opening_end := clampf(
			local_origin + float(opening["offset"]) + half_width,
			range_start,
			range_end
		)

		if opening_end <= opening_start + 0.001:
			continue

		world_openings.append({
			"range": Vector2(opening_start, opening_end),
			"height": minf(float(opening.get("height", height)), height)
		})

		if opening_start > cursor + 0.02:
			solid_ranges.append(Vector2(cursor, opening_start))

		cursor = maxf(cursor, opening_end)

	if cursor < range_end - 0.02:
		solid_ranges.append(Vector2(cursor, range_end))

	var key := "%s|%.3f|%.3f|%.3f|%.3f" % [
		axis,
		fixed,
		y_center,
		height,
		thickness
	]

	if not target.has(key):
		target[key] = {
			"axis": axis,
			"fixed": fixed,
			"y": y_center,
			"height": height,
			"thickness": thickness,
			"ranges": [],
			"openings": [],
			"sources": []
		}

	var line: Dictionary = target[key]
	var source := {
		"space_id": space_id,
		"side": side
	}

	line["sources"].append(source)

	for opening_data: Dictionary in world_openings:
		line["openings"].append({
			"range": opening_data["range"],
			"height": opening_data["height"],
			"source": source.duplicate(true)
		})

	for solid_range: Vector2 in solid_ranges:
		line["ranges"].append({
			"range": solid_range,
			"source": source.duplicate(true)
		})

	line["sources"] = _unique_sources(line["sources"])
	target[key] = line

	if debug_geometry:
		print(
			"[BLOCKOUT][WALL_INPUT] %s/%s axis=%s fixed=%.2f world_range=[%.2f, %.2f] openings=%s solids=%s" % [
				space_id,
				side,
				axis,
				fixed,
				range_start,
				range_end,
				_format_openings(sorted_openings, local_origin),
				_format_ranges(solid_ranges)
			]
		)


func _build_merged_walls(wall_lines: Dictionary, color: Color) -> void:
	for line_key: String in wall_lines:
		var line: Dictionary = wall_lines[line_key]
		var ranges: Array = line["ranges"].duplicate(true)
		ranges.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["range"].x < b["range"].x)
		var merged: Array[Dictionary] = []
		for entry: Dictionary in ranges:
			var current: Vector2 = entry["range"]
			if merged.is_empty() or current.x > merged[merged.size() - 1]["range"].y + 0.02:
				merged.append({"range": current, "contributions": [entry.duplicate(true)]})
			else:
				var previous: Dictionary = merged.pop_back()
				var previous_range: Vector2 = previous["range"]
				previous["range"] = Vector2(previous_range.x, maxf(previous_range.y, current.y))
				previous["contributions"].append(entry.duplicate(true))
				merged.append(previous)
		for merged_entry: Dictionary in merged:
			var segment: Vector2 = merged_entry["range"]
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
			var wall := _add_static_box("Wall", position, wall_size, color)
			var actual_sources: Array = []
			for contribution: Dictionary in merged_entry["contributions"]:
				actual_sources.append(contribution["source"])
			actual_sources = _unique_sources(actual_sources)
			wall.set_meta("wall_axis", str(line["axis"]))
			wall.set_meta("wall_line_key", line_key)
			wall.set_meta("wall_segment", segment)
			wall.set_meta("wall_sources", actual_sources.duplicate(true))
			wall.set_meta("wall_contributions", merged_entry["contributions"].duplicate(true))
			wall.set_meta("wall_openings", line["openings"].duplicate(true))
			_generated_wall_records.append({"node": wall, "position": position, "size": wall_size, "line_key": line_key, "segment": segment, "contributions": merged_entry["contributions"].duplicate(true), "openings": line["openings"].duplicate(true)})
			if debug_geometry:
				print("[BLOCKOUT][WALL_BUILT] key=%s range=[%.2f, %.2f] center=%s size=%s sources=%s contributions=%d" % [line_key, segment.x, segment.y, _v3(position), _v3(wall_size), str(actual_sources), merged_entry["contributions"].size()])
		# -----------------------------------------------------
		# Restore wall above openings when the room is taller
		# than the connecting corridor.
		# -----------------------------------------------------

		var wall_base_y := (
			float(line["y"])
			- float(line["height"]) * 0.5
		)

		for opening_data: Dictionary in line["openings"]:
			var opening_range: Vector2 = opening_data["range"]

			var opening_height := clampf(
				float(opening_data.get("height", line["height"])),
				0.0,
				float(line["height"])
			)

			var lintel_height := (
				float(line["height"]) - opening_height
			)

			if lintel_height <= 0.02:
				continue

			var lintel_center_y := (
				wall_base_y
				+ opening_height
				+ lintel_height * 0.5
			)

			var lintel_length := (
				opening_range.y - opening_range.x
			)

			var lintel_position := Vector3.ZERO
			var lintel_size := Vector3.ZERO

			if str(line["axis"]) == "x":
				lintel_position = Vector3(
					(opening_range.x + opening_range.y) * 0.5,
					lintel_center_y,
					float(line["fixed"])
				)

				lintel_size = Vector3(
					lintel_length,
					lintel_height,
					float(line["thickness"])
				)
			else:
				lintel_position = Vector3(
					float(line["fixed"]),
					lintel_center_y,
					(opening_range.x + opening_range.y) * 0.5
				)

				lintel_size = Vector3(
					float(line["thickness"]),
					lintel_height,
					lintel_length
				)

			_add_static_box(
				"WallLintel",
				lintel_position,
				lintel_size,
				color
			)

			if debug_geometry:
				print(
					"[BLOCKOUT][LINTEL] height=%.2f position=%s size=%s" % [
						lintel_height,
						_v3(lintel_position),
						_v3(lintel_size)
					]
				)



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
	body.set_meta("transition_id", str(transition.get("transition_id", "")))
	body.set_meta("expected_size", door_size)
	body.set_meta("expected_position", body.position)
	body.set_meta("port_position", port)
	body.set_meta("opening_width", width)
	body.set_meta("opening_side", side)
	add_child(body)
	gate_bodies[gate_id] = body
	if debug_geometry:
		print("[BLOCKOUT][GATE] %s center=%s size=%s port=%s side=%s" % [gate_id, _v3(body.position), _v3(door_size), _v3(port), side])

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

func _add_static_box(node_name: String, position: Vector3, size: Vector3, color: Color) -> StaticBody3D:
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
	return body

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

func _print_geometry_header(layout: Dictionary) -> void:
	print("\n========== BLOCKOUT GEOMETRY TRACE BEGIN ==========")
	print("[BLOCKOUT][CONFIG] wall_height=%.2f wall_thickness=%.2f floor_thickness=%.2f" % [float(layout.get("wall_height", DEFAULT_WALL_HEIGHT)), float(layout.get("wall_thickness", DEFAULT_WALL_THICKNESS)), float(layout.get("floor_thickness", DEFAULT_FLOOR_THICKNESS))])

func _print_space_bounds(space_id: String, center: Vector3, size: Vector2) -> void:
	print("[BLOCKOUT][SPACE] %s center=%s size=(%.2f, %.2f) bounds_x=[%.2f, %.2f] bounds_z=[%.2f, %.2f]" % [space_id, _v3(center), size.x, size.y, center.x - size.x * 0.5, center.x + size.x * 0.5, center.z - size.y * 0.5, center.z + size.y * 0.5])

func _print_wall_line_summary(wall_lines: Dictionary) -> void:
	print("[BLOCKOUT][WALL_LINES] unique_lines=%d" % wall_lines.size())

func _audit_generated_geometry(layout: Dictionary, wall_height: float, wall_thickness: float) -> void:
	var errors: Array[String] = []
	var warnings: Array[String] = []
	var checked_collisions := 0
	var checked_visuals := 0
	var checked_contributions := 0
	var checked_openings := 0
	print("[BLOCKOUT][AUDIT] generated_wall_segments=%d" % _generated_wall_records.size())
	for index in range(_generated_wall_records.size()):
		var record: Dictionary = _generated_wall_records[index]
		var node: Variant = record.get("node", null)
		var wall_label := "wall#%d[%s]" % [index, str(record.get("line_key", "?"))]
		var expected_position: Vector3 = record["position"]
		var expected_size: Vector3 = record["size"]
		var expected_segment: Vector2 = record["segment"]
		if not is_instance_valid(node):
			_add_audit_error(errors, "WALL_NODE_INVALID", wall_label, "StaticBody3D reference is invalid.")
			continue
		if not node is StaticBody3D:
			_add_audit_error(errors, "WALL_NODE_TYPE", wall_label, "Expected StaticBody3D, got %s." % node.get_class())
			continue
		if not node.is_inside_tree():
			_add_audit_error(errors, "WALL_NOT_IN_TREE", wall_label, "Wall is not inside the scene tree after build.")
		var position: Vector3 = node.position
		if position.distance_to(expected_position) > 0.001:
			_add_audit_error(errors, "WALL_POSITION_MISMATCH", wall_label, "expected=%s actual=%s" % [_v3(expected_position), _v3(position)])
		var collision: CollisionShape3D = null
		var visual: MeshInstance3D = null
		for child in node.get_children():
			if child is CollisionShape3D:
				collision = child
			elif child is MeshInstance3D:
				visual = child
		if collision == null:
			_add_audit_error(errors, "WALL_COLLISION_MISSING", wall_label, "No direct CollisionShape3D child found.")
		else:
			checked_collisions += 1
			if not collision.shape is BoxShape3D:
				_add_audit_error(errors, "WALL_COLLISION_SHAPE_TYPE", wall_label, "Expected BoxShape3D collision, got %s." % (collision.shape.get_class() if collision.shape != null else "null"))
			else:
				var collision_size: Vector3 = (collision.shape as BoxShape3D).size
				if collision_size.distance_to(expected_size) > 0.001:
					_add_audit_error(errors, "WALL_COLLISION_SIZE_MISMATCH", wall_label, "expected=%s actual=%s" % [_v3(expected_size), _v3(collision_size)])
				if collision.position.length() > 0.001 or collision.rotation.length() > 0.001:
					_add_audit_error(errors, "WALL_COLLISION_TRANSFORM", wall_label, "CollisionShape3D local transform is not identity: pos=%s rot=%s" % [_v3(collision.position), _v3(collision.rotation)])
		if visual == null:
			_add_audit_error(errors, "WALL_VISUAL_MISSING", wall_label, "No direct MeshInstance3D child found.")
		else:
			checked_visuals += 1
			if not visual.mesh is BoxMesh:
				_add_audit_error(errors, "WALL_VISUAL_MESH_TYPE", wall_label, "Expected BoxMesh visual.")
			else:
				var mesh_size: Vector3 = (visual.mesh as BoxMesh).size
				if mesh_size.distance_to(expected_size) > 0.001:
					_add_audit_error(errors, "WALL_VISUAL_SIZE_MISMATCH", wall_label, "expected=%s actual=%s" % [_v3(expected_size), _v3(mesh_size)])
				if visual.position.length() > 0.001 or visual.rotation.length() > 0.001:
					_add_audit_error(errors, "WALL_VISUAL_TRANSFORM", wall_label, "MeshInstance3D local transform is not identity.")
		if expected_size.x <= 0.02 or expected_size.y <= 0.02 or expected_size.z <= 0.02:
			_add_audit_error(errors, "WALL_INVALID_SIZE", wall_label, "size=%s" % _v3(expected_size))
		if absf(expected_size.y - wall_height) > 0.01:
			_add_audit_error(errors, "WALL_HEIGHT_MISMATCH", wall_label, "expected=%.3f actual=%.3f" % [wall_height, expected_size.y])
		var axis := "x" if expected_size.x >= expected_size.z else "z"
		if axis == "x" and absf(expected_size.z - wall_thickness) > 0.01:
			_add_audit_error(errors, "WALL_THICKNESS_MISMATCH", wall_label, "axis=x expected thickness=%.3f actual=%.3f" % [wall_thickness, expected_size.z])
		elif axis == "z" and absf(expected_size.x - wall_thickness) > 0.01:
			_add_audit_error(errors, "WALL_THICKNESS_MISMATCH", wall_label, "axis=z expected thickness=%.3f actual=%.3f" % [wall_thickness, expected_size.x])
		var contributions: Array = record.get("contributions", [])
		for contribution: Dictionary in contributions:
			checked_contributions += 1
			var source_range: Vector2 = contribution.get("range", Vector2.ZERO)
			if source_range.x < expected_segment.x - 0.001 or source_range.y > expected_segment.y + 0.001:
				_add_audit_error(errors, "WALL_SOURCE_RANGE_NOT_COVERED", wall_label, "source=%s/%s range=[%.3f, %.3f] merged=[%.3f, %.3f]" % [str(contribution.get("source", {}).get("space_id", "?")), str(contribution.get("source", {}).get("side", "?")), source_range.x, source_range.y, expected_segment.x, expected_segment.y])
		for opening_entry: Dictionary in record.get("openings", []):
			checked_openings += 1
			var opening_range: Vector2 = opening_entry.get("range", Vector2.ZERO)
			var overlap := minf(expected_segment.y, opening_range.y) - maxf(expected_segment.x, opening_range.x)
			if overlap > 0.02:
				var source: Dictionary = opening_entry.get("source", {})
				_add_audit_error(errors, "WALL_COVERS_OPENING", wall_label, "opening from %s/%s range=[%.3f, %.3f] overlaps wall by %.3f m; wall=[%.3f, %.3f]" % [str(source.get("space_id", "?")), str(source.get("side", "?")), opening_range.x, opening_range.y, overlap, expected_segment.x, expected_segment.y])
	var checked_gates := 0
	for gate_id: String in gate_bodies:
		var gate: Variant = gate_bodies[gate_id]
		var gate_label := "gate[%s]" % gate_id
		if not is_instance_valid(gate) or not gate is StaticBody3D:
			_add_audit_error(errors, "GATE_NODE_INVALID", gate_label, "Gate StaticBody3D reference is invalid.")
			continue
		checked_gates += 1
		var gate_collision: CollisionShape3D = null
		var gate_visual: MeshInstance3D = null
		for child in gate.get_children():
			if child is CollisionShape3D:
				gate_collision = child
			elif child is MeshInstance3D:
				gate_visual = child
		var expected_gate_size: Vector3 = gate.get_meta("expected_size", Vector3.ZERO)
		var expected_gate_position: Vector3 = gate.get_meta("expected_position", Vector3.ZERO)
		if gate.position.distance_to(expected_gate_position) > 0.001:
			_add_audit_error(errors, "GATE_POSITION_MISMATCH", gate_label, "expected=%s actual=%s" % [_v3(expected_gate_position), _v3(gate.position)])
		if gate_collision == null or not gate_collision.shape is BoxShape3D:
			_add_audit_error(errors, "GATE_COLLISION_INVALID", gate_label, "Gate has no BoxShape3D collision.")
		else:
			var actual_gate_size: Vector3 = (gate_collision.shape as BoxShape3D).size
			if actual_gate_size.distance_to(expected_gate_size) > 0.001:
				_add_audit_error(errors, "GATE_COLLISION_SIZE_MISMATCH", gate_label, "expected=%s actual=%s" % [_v3(expected_gate_size), _v3(actual_gate_size)])
		if gate_visual == null or not gate_visual.mesh is BoxMesh:
			_add_audit_error(errors, "GATE_VISUAL_INVALID", gate_label, "Gate has no BoxMesh visual.")
		else:
			var actual_gate_mesh_size: Vector3 = (gate_visual.mesh as BoxMesh).size
			if actual_gate_mesh_size.distance_to(expected_gate_size) > 0.001:
				_add_audit_error(errors, "GATE_VISUAL_SIZE_MISMATCH", gate_label, "expected=%s actual=%s" % [_v3(expected_gate_size), _v3(actual_gate_mesh_size)])
		var gate_width := float(gate.get_meta("opening_width", 0.0))
		var gate_side := str(gate.get_meta("opening_side", ""))
		var measured_width := expected_gate_size.z if gate_side in ["east", "west"] else expected_gate_size.x
		if absf(measured_width - gate_width) > 0.001:
			_add_audit_error(errors, "GATE_OPENING_WIDTH_MISMATCH", gate_label, "opening=%.3f gate_width=%.3f" % [gate_width, measured_width])
	var result := "PASS" if errors.is_empty() else "FAIL"
	last_geometry_audit = {"valid": errors.is_empty(), "error_count": errors.size(), "warning_count": warnings.size(), "errors": errors.duplicate(), "warnings": warnings.duplicate(), "wall_segments": _generated_wall_records.size(), "gate_count": checked_gates, "checked_collisions": checked_collisions, "checked_visuals": checked_visuals, "checked_contributions": checked_contributions, "checked_openings": checked_openings}
	for message: String in errors:
		push_error("[BLOCKOUT][AUDIT][ERROR] " + message)
	for message: String in warnings:
		push_warning("[BLOCKOUT][AUDIT][WARNING] " + message)
	print("[BLOCKOUT][AUDIT][SUMMARY] result=%s errors=%d warnings=%d collisions=%d visuals=%d source_ranges=%d openings=%d gates=%d" % [result, errors.size(), warnings.size(), checked_collisions, checked_visuals, checked_contributions, checked_openings, checked_gates])
	print("========== BLOCKOUT GEOMETRY TRACE END ==========\n")

func _add_audit_error(errors: Array[String], code: String, subject: String, details: String) -> void:
	errors.append("code=%s subject=%s details=%s" % [code, subject, details])

func _unique_sources(sources: Array) -> Array:
	var result: Array = []
	var seen: Dictionary = {}
	for source: Dictionary in sources:
		var key := "%s|%s" % [str(source.get("space_id", "")), str(source.get("side", ""))]
		if seen.has(key):
			continue
		seen[key] = true
		result.append(source.duplicate(true))
	return result

func _format_openings(openings: Array, origin: float) -> String:
	var values: Array[String] = []
	for opening: Dictionary in openings:
		var half := float(opening["width"]) * 0.5
		values.append("[%.2f, %.2f]" % [origin + float(opening["offset"]) - half, origin + float(opening["offset"]) + half])
	return "[" + ", ".join(values) + "]"

func _format_ranges(ranges: Array[Vector2]) -> String:
	var values: Array[String] = []
	for value: Vector2 in ranges:
		values.append("[%.2f, %.2f]" % [value.x, value.y])
	return "[" + ", ".join(values) + "]"

func _v3(value: Vector3) -> String:
	return "(%.2f, %.2f, %.2f)" % [value.x, value.y, value.z]
