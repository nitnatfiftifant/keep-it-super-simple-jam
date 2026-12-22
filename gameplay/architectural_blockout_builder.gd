extends "res://gameplay/level_design_blockout_builder.gd"
class_name ArchitecturalBlockoutBuilder

const LevelDesignModelScript = preload("res://abstract_level/model/level_design_model.gd")

const FLOOR_COLOR := Color(0.25, 0.28, 0.29)
const WALL_COLOR := Color(0.38, 0.41, 0.42)
const STAIR_COLOR := Color(0.43, 0.46, 0.47)

var floor_piece_records: Array[Dictionary] = []
var vertical_transition_nodes: Dictionary = {}
var architecture_issues: Array[String] = []
@export var auto_build_on_ready := true
@export_file("*.json") var design_path := "res://tests/fixtures/multilevel_level_design.json"
@export_file("*.json") var layout_path := "res://tests/fixtures/multilevel_architectural_layout.json"

class MinimalQuestContext:
	extends RefCounted
	var start_location_id: String = "start"
	var entities: Dictionary = {}

func _ready() -> void:
	if not auto_build_on_ready:
		return
	var design_data: Variant = JSON.parse_string(FileAccess.get_file_as_string(design_path)) if FileAccess.file_exists(design_path) else null
	var layout_data: Variant = JSON.parse_string(FileAccess.get_file_as_string(layout_path)) if FileAccess.file_exists(layout_path) else null
	if typeof(design_data) != TYPE_DICTIONARY or typeof(layout_data) != TYPE_DICTIONARY:
		push_error("[ARCHITECTURE] Не удалось загрузить design/layout fixtures.")
		return
	var design: LevelDesignModel = LevelDesignModelScript.from_dictionary(design_data)
	var quest := MinimalQuestContext.new()
	build_architecture(quest, design, layout_data)

func build_architecture(quest_model: Variant, design: LevelDesignModel, layout: Dictionary) -> bool:
	_clear_state()
	floor_piece_records.clear()
	vertical_transition_nodes.clear()
	architecture_issues = validate_architecture(design, layout)
	if not architecture_issues.is_empty():
		for issue in architecture_issues:
			push_error("[ARCHITECTURE] " + issue)
		return false

	_active_design = design
	_active_layout_spaces = layout.get("spaces", []).duplicate(true)
	var wall_thickness := float(layout.get("wall_thickness", DEFAULT_WALL_THICKNESS))
	var floor_thickness := float(layout.get("floor_thickness", DEFAULT_FLOOR_THICKNESS))
	var default_wall_height := float(layout.get("wall_height", DEFAULT_WALL_HEIGHT))
	var wall_height_by_space: Dictionary = layout.get("wall_height_by_space", {})
	var wall_lines: Dictionary = {}
	var horizontal_layout: Dictionary = {}
	for entry: Dictionary in layout.get("transitions", []):
		horizontal_layout[str(entry.get("transition_id", ""))] = entry
	var horizontal_only_layout := layout.duplicate(true)
	horizontal_only_layout["transitions"] = layout.get("transitions", []).duplicate(true)
	var openings := _collect_openings(horizontal_only_layout)

	for raw_space: Dictionary in layout.get("spaces", []):
		var space_id := str(raw_space.get("space_id", ""))
		var center := _to_vector3(raw_space.get("center", []))
		var size := _to_vector2(raw_space.get("size", []))
		var wall_height := float(wall_height_by_space.get(space_id, default_wall_height))
		space_centers[space_id] = center
		space_sizes[space_id] = size
		space_quest_locations[space_id] = str(design.spaces[space_id].get("quest_location_id", ""))
		_build_floor_with_openings(space_id, center, size, floor_thickness, layout.get("floor_openings", []))
		_collect_space_walls(space_id, center, size, openings, wall_height, wall_thickness, wall_lines)
		_build_space_area(space_id, center, size)

	_build_merged_walls(wall_lines, WALL_COLOR)
	_build_floor_opening_rails(layout)
	for transition_layout: Dictionary in layout.get("transitions", []):
		var transition_id := str(transition_layout.get("transition_id", ""))
		var transition: Dictionary = design.transitions.get(transition_id, {})
		transition_ports[transition_id] = _get_transition_port(transition, transition_layout)
		var gate_id := str(transition.get("gate_id", ""))
		if not gate_id.is_empty():
			_build_gate(gate_id, transition, transition_layout, default_wall_height, wall_thickness)

	for vertical_layout: Dictionary in layout.get("vertical_transitions", []):
		_build_stair_transition(vertical_layout)

	_build_landmarks(design, layout)
	_build_placed_entities(quest_model, design, layout)
	_build_architecture_environment(layout)
	print("[ARCHITECTURE] Built: spaces=%d, wall_segments=%d, floor_pieces=%d, vertical_transitions=%d" % [space_areas.size(), _generated_wall_records.size(), floor_piece_records.size(), vertical_transition_nodes.size()])
	return true

static func validate_architecture(design: LevelDesignModel, layout: Dictionary) -> Array[String]:
	var issues: Array[String] = []
	if design == null:
		issues.append("LevelDesignModel отсутствует.")
		return issues
	if int(layout.get("schema_version", 0)) != 1:
		issues.append("Поддерживается Architectural Layout schema_version=1.")
	var wall_height := float(layout.get("wall_height", DEFAULT_WALL_HEIGHT))
	var wall_thickness := float(layout.get("wall_thickness", DEFAULT_WALL_THICKNESS))
	var floor_thickness := float(layout.get("floor_thickness", DEFAULT_FLOOR_THICKNESS))
	if wall_height < 2.4 or wall_height > 8.0:
		issues.append("wall_height должен быть в диапазоне 2.4–8.0 м.")
	if wall_thickness < 0.08 or wall_thickness > 0.8:
		issues.append("wall_thickness должен быть в диапазоне 0.08–0.8 м.")
	if floor_thickness < 0.08 or floor_thickness > 0.8:
		issues.append("floor_thickness должен быть в диапазоне 0.08–0.8 м.")

	var space_layouts: Dictionary = {}
	for raw: Variant in layout.get("spaces", []):
		if typeof(raw) != TYPE_DICTIONARY:
			issues.append("Некорректная запись пространства.")
			continue
		var entry: Dictionary = raw
		var id := str(entry.get("space_id", ""))
		if id.is_empty() or not design.spaces.has(id) or space_layouts.has(id):
			issues.append("Пустой, неизвестный или повторяющийся space_id: %s." % id)
			continue
		if not _valid_array(entry.get("center", null), 3) or not _valid_array(entry.get("size", null), 2):
			issues.append("Пространство %s должно иметь center[3] и size[2]." % id)
			continue
		var size: Vector2 = Vector2(float(entry["size"][0]), float(entry["size"][1]))
		if size.x < 3.0 or size.y < 3.0:
			issues.append("Пространство %s меньше 3x3 м." % id)
			continue
		space_layouts[id] = entry
	for id: String in design.spaces:
		if not space_layouts.has(id):
			issues.append("Для LevelSpace %s отсутствует физическая компоновка." % id)
	if space_layouts.size() != design.spaces.size():
		issues.append("Количество пространств в layout не совпадает с LevelDesignModel.")

	var ids: Array = space_layouts.keys()
	for i in range(ids.size()):
		for j in range(i + 1, ids.size()):
			var a: Dictionary = space_layouts[str(ids[i])]
			var b: Dictionary = space_layouts[str(ids[j])]
			var ac := Vector3(a["center"][0], a["center"][1], a["center"][2])
			var bc := Vector3(b["center"][0], b["center"][1], b["center"][2])
			var asize := Vector2(a["size"][0], a["size"][1])
			var bsize := Vector2(b["size"][0], b["size"][1])
			if absf(ac.y - bc.y) < 0.1 and absf(ac.x - bc.x) < (asize.x + bsize.x) * 0.5 - 0.05 and absf(ac.z - bc.z) < (asize.y + bsize.y) * 0.5 - 0.05:
				issues.append("Пространства %s и %s пересекаются на одном уровне." % [str(ids[i]), str(ids[j])])

	var transition_ids: Dictionary = {}
	var adjacency: Dictionary = {}
	for id: String in design.spaces:
		adjacency[id] = {}
	for entry: Dictionary in layout.get("transitions", []):
		var id := str(entry.get("transition_id", ""))
		if id.is_empty() or transition_ids.has(id) or not design.transitions.has(id):
			issues.append("Пустой, повторяющийся или неизвестный горизонтальный transition_id: %s." % id)
			continue
		transition_ids[id] = true
		var transition: Dictionary = design.transitions[id]
		var from_id := str(transition.get("from_space_id", ""))
		var to_id := str(transition.get("to_space_id", ""))
		if not space_layouts.has(from_id) or not space_layouts.has(to_id):
			issues.append("Горизонтальный переход %s ссылается на неизвестное пространство." % id)
			continue
		var from_side := str(entry.get("from_side", ""))
		var to_side := str(entry.get("to_side", ""))
		if not ["north", "east", "south", "west"].has(from_side) or not ["north", "east", "south", "west"].has(to_side):
			issues.append("Переход %s содержит некорректные стороны." % id)
			continue
		var width := float(entry.get("width", 0.0))
		if width < 0.9 or width > 12.0:
			issues.append("Ширина перехода %s должна быть 0.9–12.0 м." % id)
			continue
		if not _opposite_sides(from_side, to_side):
			issues.append("Переход %s должен соединять противоположные стороны." % id)
		var from_port := _port(space_layouts[from_id], from_side, float(entry.get("from_offset", 0.0)))
		var to_port := _port(space_layouts[to_id], to_side, float(entry.get("to_offset", 0.0)))
		if from_port.distance_to(to_port) > 0.05:
			issues.append("Порты перехода %s не совпадают (%.3f м)." % [id, from_port.distance_to(to_port)])
		if absf(from_port.y - to_port.y) > 0.05:
			issues.append("Горизонтальный переход %s меняет высоту." % id)
		if not _port_fits(space_layouts[from_id], from_side, float(entry.get("from_offset", 0.0)), width) or not _port_fits(space_layouts[to_id], to_side, float(entry.get("to_offset", 0.0)), width):
			issues.append("Проём перехода %s не помещается на границе пространства." % id)
		adjacency[from_id][to_id] = true
		adjacency[to_id][from_id] = true

	for entry: Dictionary in layout.get("vertical_transitions", []):
		var id := str(entry.get("transition_id", ""))
		if id.is_empty() or transition_ids.has(id) or not design.transitions.has(id):
			issues.append("Пустой, повторяющийся или неизвестный вертикальный transition_id: %s." % id)
			continue
		transition_ids[id] = true
		var transition: Dictionary = design.transitions[id]
		var from_id := str(transition.get("from_space_id", ""))
		var to_id := str(transition.get("to_space_id", ""))
		if not space_layouts.has(from_id) or not space_layouts.has(to_id):
			issues.append("Вертикальный переход %s ссылается на неизвестное пространство." % id)
			continue
		if not _valid_array(entry.get("start", null), 3) or not _valid_array(entry.get("end", null), 3):
			issues.append("Вертикальный переход %s должен иметь start/end[3]." % id)
			continue
		var start := Vector3(entry["start"][0], entry["start"][1], entry["start"][2])
		var finish := Vector3(entry["end"][0], entry["end"][1], entry["end"][2])
		if absf(finish.y - start.y) < 1.0 or start.distance_to(finish) < 2.0:
			issues.append("Вертикальный переход %s имеет недостаточный перепад или пробег." % id)
		var stair_width := float(entry.get("width", 0.0))
		if stair_width < 0.9 or int(entry.get("steps", 0)) < 3:
			issues.append("Вертикальный переход %s имеет некорректные ширину или количество ступеней." % id)
		if not _point_inside(start, space_layouts[from_id]) or not _point_inside(finish, space_layouts[to_id]):
			issues.append("Концы вертикального перехода %s находятся вне связанных пространств." % id)
		var matching_shaft := false
		for opening: Dictionary in layout.get("floor_openings", []):
			if str(opening.get("transition_id", "")) != id:
				continue
			matching_shaft = true
			var opening_size: Array = opening.get("size", [])
			if opening_size.size() == 2:
				var run_x := absf(finish.x - start.x)
				var run_z := absf(finish.z - start.z)
				var fits := false
				if run_z >= run_x:
					fits = float(opening_size[0]) >= stair_width + 0.2 and float(opening_size[1]) >= run_z + 0.2
				else:
					fits = float(opening_size[1]) >= stair_width + 0.2 and float(opening_size[0]) >= run_x + 0.2
				if not fits:
					issues.append("Шахта для вертикального перехода %s меньше габаритов лестницы с монтажным зазором." % id)
		if not matching_shaft:
			issues.append("Для вертикального перехода %s не задан проём перекрытия с transition_id." % id)
		adjacency[from_id][to_id] = true
		adjacency[to_id][from_id] = true

	for id: String in design.transitions:
		if not transition_ids.has(id):
			issues.append("Для Transition %s отсутствует геометрическое представление." % id)
	var start_space := str(layout.get("start_space_id", ""))
	if not adjacency.has(start_space):
		issues.append("start_space_id не указывает на существующее пространство.")
	else:
		var seen := {start_space: true}
		var queue: Array[String] = [start_space]
		var cursor := 0
		while cursor < queue.size():
			var current := queue[cursor]
			cursor += 1
			for neighbor: String in adjacency[current]:
				if not seen.has(neighbor):
					seen[neighbor] = true
					queue.append(neighbor)
		for id: String in design.spaces:
			if not seen.has(id):
				issues.append("Пространство %s не связано со стартовым через явные переходы." % id)

	for opening: Dictionary in layout.get("floor_openings", []):
		var space_id := str(opening.get("space_id", ""))
		if not space_layouts.has(space_id) or not _valid_array(opening.get("center_xz", null), 2) or not _valid_array(opening.get("size", null), 2):
			issues.append("Проём перекрытия %s имеет некорректную ссылку или геометрию." % str(opening.get("opening_id", "?")))
			continue
		var s: Dictionary = space_layouts[space_id]
		if absf(float(opening["center_xz"][0]) - float(s["center"][0])) + float(opening["size"][0]) * 0.5 > float(s["size"][0]) * 0.5 + 0.05 or absf(float(opening["center_xz"][1]) - float(s["center"][2])) + float(opening["size"][1]) * 0.5 > float(s["size"][1]) * 0.5 + 0.05:
			issues.append("Проём перекрытия %s выходит за footprint пространства %s." % [str(opening.get("opening_id", "?")), space_id])
	return issues

func _build_floor_with_openings(space_id: String, center: Vector3, size: Vector2, thickness: float, openings: Array) -> void:
	var relevant: Array[Dictionary] = []
	for raw: Variant in openings:
		if typeof(raw) == TYPE_DICTIONARY and str(raw.get("space_id", "")) == space_id:
			relevant.append(raw)
	var min_x := center.x - size.x * 0.5
	var max_x := center.x + size.x * 0.5
	var min_z := center.z - size.y * 0.5
	var max_z := center.z + size.y * 0.5
	if relevant.is_empty():
		_add_floor_piece(space_id, min_x, max_x, min_z, max_z, center.y - thickness * 0.5, thickness)
		return
	var x_cuts: Array[float] = [min_x, max_x]
	var z_cuts: Array[float] = [min_z, max_z]
	for opening: Dictionary in relevant:
		var c: Array = opening["center_xz"]
		var s: Array = opening["size"]
		_add_cut(x_cuts, clampf(float(c[0]) - float(s[0]) * 0.5, min_x, max_x))
		_add_cut(x_cuts, clampf(float(c[0]) + float(s[0]) * 0.5, min_x, max_x))
		_add_cut(z_cuts, clampf(float(c[1]) - float(s[1]) * 0.5, min_z, max_z))
		_add_cut(z_cuts, clampf(float(c[1]) + float(s[1]) * 0.5, min_z, max_z))
	x_cuts.sort()
	z_cuts.sort()
	for xi in range(x_cuts.size() - 1):
		for zi in range(z_cuts.size() - 1):
			var x0 := x_cuts[xi]
			var x1 := x_cuts[xi + 1]
			var z0 := z_cuts[zi]
			var z1 := z_cuts[zi + 1]
			if x1 - x0 <= 0.05 or z1 - z0 <= 0.05:
				continue
			var midpoint := Vector2((x0 + x1) * 0.5, (z0 + z1) * 0.5)
			var cut := false
			for opening: Dictionary in relevant:
				var c: Array = opening["center_xz"]
				var s: Array = opening["size"]
				if absf(midpoint.x - float(c[0])) < float(s[0]) * 0.5 and absf(midpoint.y - float(c[1])) < float(s[1]) * 0.5:
					cut = true
					break
			if not cut:
				_add_floor_piece(space_id, x0, x1, z0, z1, center.y - thickness * 0.5, thickness)

func _add_floor_piece(space_id: String, min_x: float, max_x: float, min_z: float, max_z: float, y: float, thickness: float) -> void:
	var size := Vector3(max_x - min_x, thickness, max_z - min_z)
	if size.x <= 0.05 or size.z <= 0.05:
		return
	var position := Vector3((min_x + max_x) * 0.5, y, (min_z + max_z) * 0.5)
	var body := _add_static_box("Floor_%s_%02d" % [space_id, floor_piece_records.size()], position, size, FLOOR_COLOR)
	floor_piece_records.append({"space_id": space_id, "node": body, "position": position, "size": size})

func _add_cut(values: Array[float], value: float) -> void:
	for existing in values:
		if absf(existing - value) < 0.01:
			return
	values.append(value)

func _build_floor_opening_rails(layout: Dictionary) -> void:
	for opening: Dictionary in layout.get("floor_openings", []):
		if str(opening.get("opening_id", "")) != "atrium_void":
			continue
		var space_id := str(opening.get("space_id", ""))
		if not space_centers.has(space_id):
			continue
		var floor_y: float = space_centers[space_id].y
		var c: Array = opening["center_xz"]
		var s: Array = opening["size"]
		var x0 := float(c[0]) - float(s[0]) * 0.5
		var x1 := float(c[0]) + float(s[0]) * 0.5
		var z0 := float(c[1]) - float(s[1]) * 0.5
		var z1 := float(c[1]) + float(s[1]) * 0.5
		var rail_y := floor_y + 1.0
		var color := Color(0.20, 0.26, 0.28)
		_add_arch_beam(self, "AtriumRail_N", Vector3(x0, rail_y, z0), Vector3(x1, rail_y, z0), 0.09, color)
		_add_arch_beam(self, "AtriumRail_S", Vector3(x0, rail_y, z1), Vector3(x1, rail_y, z1), 0.09, color)
		_add_arch_beam(self, "AtriumRail_W", Vector3(x0, rail_y, z0), Vector3(x0, rail_y, z1), 0.09, color)
		_add_arch_beam(self, "AtriumRail_E", Vector3(x1, rail_y, z0), Vector3(x1, rail_y, z1), 0.09, color)

static func _opposite_sides(a: String, b: String) -> bool:
	return (a == "north" and b == "south") or (a == "south" and b == "north") or (a == "east" and b == "west") or (a == "west" and b == "east")

func _build_stair_transition(entry: Dictionary) -> void:
	var id := str(entry.get("transition_id", ""))
	var start := Vector3(entry["start"][0], entry["start"][1], entry["start"][2])
	var finish := Vector3(entry["end"][0], entry["end"][1], entry["end"][2])
	var width := float(entry.get("width", 0.0))
	var count := int(entry.get("steps", 0))
	var horizontal := Vector3(finish.x - start.x, 0.0, finish.z - start.z)
	var run := horizontal.length()
	var direction := horizontal.normalized()
	var yaw := atan2(direction.x, direction.z)
	var tread := run / float(count)
	var rise := (finish.y - start.y) / float(count)
	var root := Node3D.new()
	root.name = "StairTransition_%s" % id
	add_child(root)
	for i in range(count):
		var t := (float(i) + 0.5) / float(count)
		var p := start.lerp(finish, t)
		var step_height := maxf(0.12, absf(rise))
		var step_thickness := minf(0.20, step_height)
		var top_y := start.y + rise * float(i + 1)
		var step_position := Vector3(p.x, top_y - step_thickness * 0.5, p.z)
		var step := _add_static_box("Step_%02d" % i, step_position, Vector3(width, step_thickness, tread + 0.035), STAIR_COLOR)
		step.rotation.y = yaw
		step.reparent(root)
	var side := Vector3(-direction.z, 0.0, direction.x)
	for sign_value in [-1.0, 1.0]:
		var offset := side * (width * 0.5 + 0.08) + Vector3(0.0, 0.95, 0.0)
		var a := start + offset
		var b := finish + offset
		_add_arch_beam(root, "Rail_%s" % str(sign_value), a, b, 0.08, Color(0.22, 0.27, 0.29))
	vertical_transition_nodes[id] = root

func _add_arch_beam(parent: Node3D, node_name: String, start: Vector3, finish: Vector3, thickness: float, color: Color) -> void:
	var midpoint := (start + finish) * 0.5
	var delta := finish - start
	var length := delta.length()
	var body := StaticBody3D.new()
	body.name = node_name
	body.position = midpoint
	body.collision_layer = 1
	body.collision_mask = 1
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(thickness, thickness, length)
	collision.shape = shape
	body.add_child(collision)
	var visual := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = shape.size
	visual.mesh = mesh
	visual.material_override = _material(color)
	body.add_child(visual)
	parent.add_child(body)
	body.look_at(finish, Vector3.UP)

func _build_architecture_environment(layout: Dictionary) -> void:
	var world := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.045, 0.06, 0.075)
	sky_material.sky_horizon_color = Color(0.12, 0.14, 0.15)
	sky.sky_material = sky_material
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.55, 0.6, 0.62)
	environment.ambient_light_energy = 0.8
	world.environment = environment
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48.0, -28.0, 0.0)
	sun.light_energy = 0.75
	add_child(sun)
	var min_x := INF
	var max_x := -INF
	var min_y := INF
	var max_y := -INF
	var min_z := INF
	var max_z := -INF
	for raw: Dictionary in layout.get("spaces", []):
		var c := _to_vector3(raw["center"])
		var s := _to_vector2(raw["size"])
		min_x = minf(min_x, c.x - s.x * 0.5)
		max_x = maxf(max_x, c.x + s.x * 0.5)
		min_y = minf(min_y, c.y - 0.3)
		max_y = maxf(max_y, c.y + float(layout.get("wall_height", DEFAULT_WALL_HEIGHT)))
		min_z = minf(min_z, c.z - s.y * 0.5)
		max_z = maxf(max_z, c.z + s.y * 0.5)
	if not is_finite(min_x):
		return
	var target := Vector3((min_x + max_x) * 0.5, (min_y + max_y) * 0.5, (min_z + max_z) * 0.5)
	var distance := maxf(18.0, maxf(max_x - min_x, max_z - min_z) * 1.6)
	var camera := Camera3D.new()
	camera.name = "ArchitecturalBlockoutCamera"
	camera.current = true
	camera.fov = 55.0
	camera.far = maxf(200.0, distance * 5.0)
	add_child(camera)
	camera.global_position = target + Vector3(distance * 0.82, distance * 0.68, distance * 0.95)
	camera.look_at(target, Vector3.UP)

static func _port(space: Dictionary, side: String, offset: float) -> Vector3:
	var c := Vector3(space["center"][0], space["center"][1], space["center"][2])
	var s := Vector2(space["size"][0], space["size"][1])
	match side:
		"north": return c + Vector3(offset, 0.0, -s.y * 0.5)
		"south": return c + Vector3(offset, 0.0, s.y * 0.5)
		"east": return c + Vector3(s.x * 0.5, 0.0, offset)
		"west": return c + Vector3(-s.x * 0.5, 0.0, offset)
	return c

static func _port_fits(space: Dictionary, side: String, offset: float, width: float) -> bool:
	var extent := float(space["size"][0]) if side in ["north", "south"] else float(space["size"][1])
	return absf(offset) + width * 0.5 <= extent * 0.5 - 0.05

static func _point_inside(point: Vector3, space: Dictionary) -> bool:
	var c := Vector3(space["center"][0], space["center"][1], space["center"][2])
	var s := Vector2(space["size"][0], space["size"][1])
	return absf(point.x - c.x) <= s.x * 0.5 + 0.05 and absf(point.z - c.z) <= s.y * 0.5 + 0.05 and absf(point.y - c.y) <= 0.25

static func _valid_array(value: Variant, count: int) -> bool:
	if typeof(value) != TYPE_ARRAY or value.size() != count:
		return false
	for item: Variant in value:
		if (typeof(item) != TYPE_INT and typeof(item) != TYPE_FLOAT) or not is_finite(float(item)):
			return false
	return true
