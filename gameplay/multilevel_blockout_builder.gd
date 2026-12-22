extends Node3D
class_name MultiLevelBlockoutBuilder

const Validator = preload("res://gameplay/multilevel_layout_validator.gd")

@export_file("*.json") var layout_path := "res://tests/fixtures/multilevel_atrium_layout.json"
@export var wall_height := 3.4
@export var wall_thickness := 0.22
@export var floor_thickness := 0.28

var build_issues: Array[String] = []
var space_nodes: Dictionary = {}
var stair_nodes: Dictionary = {}

func _ready() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(layout_path)) if FileAccess.file_exists(layout_path) else null
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("Не удалось прочитать Multi-Level Layout: %s" % layout_path)
		return
	build(parsed)

func build(data: Dictionary) -> bool:
	build_issues = Validator.validate(data)
	if not build_issues.is_empty():
		for issue in build_issues:
			push_error("[MULTILEVEL] " + issue)
		return false
	for child in get_children():
		child.queue_free()
	space_nodes.clear()
	stair_nodes.clear()
	var floors: Dictionary = {}
	for floor: Dictionary in data.get("floors", []):
		floors[str(floor["floor_id"])] = floor
	for space: Dictionary in data.get("spaces", []):
		var floor: Dictionary = floors[str(space["floor_id"])]
		var elevation := float(floor["elevation"])
		var center: Array = space["center_xz"]
		var size: Array = space["size"]
		var origin := Vector3(float(center[0]), elevation, float(center[1]))
		var dimensions := Vector2(float(size[0]), float(size[1]))
		var openings: Array[Dictionary] = []
		for opening: Dictionary in data.get("floor_openings", []):
			if str(opening.get("floor_id", "")) == str(space["floor_id"]) and _opening_inside_space(opening, center, size):
				openings.append(opening)
		var space_wall_height := _wall_height_for_floor(elevation, floors)
		_build_space(str(space["space_id"]), origin, dimensions, str(space.get("open_side", "")), floor_thickness, space_wall_height, openings)
		space_nodes[str(space["space_id"])] = origin
	for transition: Dictionary in data.get("vertical_transitions", []):
		_build_stairs(transition)
	_build_lighting()
	_build_camera(data)
	print("[MULTILEVEL] Blockout построен: %d spaces, %d vertical transitions." % [space_nodes.size(), stair_nodes.size()])
	return true

func _wall_height_for_floor(elevation: float, floors: Dictionary) -> float:
	var next_elevation := INF
	for floor: Dictionary in floors.values():
		var candidate := float(floor.get("elevation", 0.0))
		if candidate > elevation + 0.1:
			next_elevation = minf(next_elevation, candidate)
	if is_finite(next_elevation):
		return maxf(2.4, next_elevation - elevation - floor_thickness)
	return wall_height

func _opening_inside_space(opening: Dictionary, center: Array, size: Array) -> bool:
	var opening_center: Array = opening.get("center_xz", [])
	var opening_size: Array = opening.get("size", [])
	if opening_center.size() != 2 or opening_size.size() != 2:
		return false
	return absf(float(opening_center[0]) - float(center[0])) + float(opening_size[0]) * 0.5 <= float(size[0]) * 0.5 + 0.05 and absf(float(opening_center[1]) - float(center[1])) + float(opening_size[1]) * 0.5 <= float(size[1]) * 0.5 + 0.05

func _build_space(id: String, origin: Vector3, size: Vector2, open_side: String, thickness: float, height: float, openings: Array[Dictionary]) -> void:
	var root := Node3D.new()
	root.name = "Space_" + id
	add_child(root)
	_build_floor_slab(root, origin, size, thickness, openings)
	for opening: Dictionary in openings:
		if str(opening.get("opening_id", "")) == "atrium_void":
			_build_atrium_guardrail(root, origin.y, opening)
	var wall_y := origin.y + height * 0.5
	var half_x := size.x * 0.5
	var half_z := size.y * 0.5
	var wall_color := Color(0.38, 0.41, 0.42)
	if open_side != "north":
		_add_box(root, "Wall_N", Vector3(origin.x, wall_y, origin.z - half_z), Vector3(size.x, height, wall_thickness), wall_color)
	if open_side != "south":
		_add_box(root, "Wall_S", Vector3(origin.x, wall_y, origin.z + half_z), Vector3(size.x, height, wall_thickness), wall_color)
	if open_side != "west":
		_add_box(root, "Wall_W", Vector3(origin.x - half_x, wall_y, origin.z), Vector3(wall_thickness, height, size.y), wall_color)
	if open_side != "east":
		_add_box(root, "Wall_E", Vector3(origin.x + half_x, wall_y, origin.z), Vector3(wall_thickness, height, size.y), wall_color)
	var label := Label3D.new()
	label.text = id
	label.position = origin + Vector3(0, 0.15, 0)
	label.font_size = 32
	label.modulate = Color(0.85, 0.9, 0.9)
	root.add_child(label)

func _build_atrium_guardrail(parent: Node3D, floor_y: float, opening: Dictionary) -> void:
	var center: Array = opening["center_xz"]
	var size: Array = opening["size"]
	var cx := float(center[0])
	var cz := float(center[1])
	var hx := float(size[0]) * 0.5
	var hz := float(size[1]) * 0.5
	var rail_y := floor_y + 1.0
	var rail_color := Color(0.20, 0.26, 0.28)
	_add_beam(parent, "AtriumRail_N", Vector3(cx - hx, rail_y, cz - hz), Vector3(cx + hx, rail_y, cz - hz), 0.09, rail_color)
	_add_beam(parent, "AtriumRail_S", Vector3(cx - hx, rail_y, cz + hz), Vector3(cx + hx, rail_y, cz + hz), 0.09, rail_color)
	_add_beam(parent, "AtriumRail_W", Vector3(cx - hx, rail_y, cz - hz), Vector3(cx - hx, rail_y, cz + hz), 0.09, rail_color)
	_add_beam(parent, "AtriumRail_E", Vector3(cx + hx, rail_y, cz - hz), Vector3(cx + hx, rail_y, cz + hz), 0.09, rail_color)
	for x_sign in [-1.0, 1.0]:
		for z_sign in [-1.0, 1.0]:
			_add_box(parent, "AtriumRailPost_%s_%s" % [str(x_sign), str(z_sign)], Vector3(cx + hx * x_sign, floor_y + 0.5, cz + hz * z_sign), Vector3(0.12, 1.0, 0.12), rail_color)

func _build_stairs(data: Dictionary) -> void:
	var id := str(data["transition_id"])
	var a := _v3(data["start"])
	var b := _v3(data["end"])
	var width := float(data["width"])
	var count := int(data["steps"])
	var delta := b - a
	var horizontal := Vector3(delta.x, 0.0, delta.z)
	if horizontal.length() < 0.1:
		push_error("Лестница %s не имеет горизонтального пробега." % id)
		return
	var direction := horizontal.normalized()
	var side := Vector3.UP.cross(direction).normalized()
	var tread := horizontal.length() / float(count)
	var rise := delta.y / float(count)
	var root := Node3D.new()
	root.name = "VerticalTransition_" + id
	add_child(root)
	for i in range(count):
		var t := (float(i) + 0.5) / float(count)
		var p := a.lerp(b, t)
		var step_size := Vector3(width, maxf(0.12, absf(rise)), tread + 0.035)
		var step := _add_box(root, "Step_%02d" % i, p, step_size, Color(0.43, 0.46, 0.47))
		step.look_at(step.global_position + direction, Vector3.UP)
	stair_nodes[id] = root
	var rail_offset := width * 0.5 + 0.08
	for sign_value in [-1.0, 1.0]:
		var rail_start := a + side * rail_offset + Vector3(0, 0.95, 0)
		var rail_end := b + side * rail_offset + Vector3(0, 0.95, 0)
		_add_beam(root, "Rail_%s" % str(sign_value), rail_start, rail_end, 0.08, Color(0.22, 0.27, 0.29))

func _build_floor_slab(parent: Node3D, origin: Vector3, size: Vector2, thickness: float, openings: Array[Dictionary]) -> void:
	var min_x := origin.x - size.x * 0.5
	var max_x := origin.x + size.x * 0.5
	var min_z := origin.z - size.y * 0.5
	var max_z := origin.z + size.y * 0.5
	if openings.is_empty():
		_add_box(parent, "Floor", Vector3(origin.x, origin.y - thickness * 0.5, origin.z), Vector3(size.x, thickness, size.y), Color(0.25, 0.28, 0.29))
		return
	# Split the slab into rectangular cells using every opening boundary. This supports
	# a large atrium void and a separate stairwell opening on the same floor.
	var x_cuts: Array[float] = [min_x, max_x]
	var z_cuts: Array[float] = [min_z, max_z]
	for opening: Dictionary in openings:
		var center: Array = opening["center_xz"]
		var opening_size: Array = opening["size"]
		_insert_sorted_unique(x_cuts, clampf(float(center[0]) - float(opening_size[0]) * 0.5, min_x, max_x))
		_insert_sorted_unique(x_cuts, clampf(float(center[0]) + float(opening_size[0]) * 0.5, min_x, max_x))
		_insert_sorted_unique(z_cuts, clampf(float(center[1]) - float(opening_size[1]) * 0.5, min_z, max_z))
		_insert_sorted_unique(z_cuts, clampf(float(center[1]) + float(opening_size[1]) * 0.5, min_z, max_z))
	x_cuts.sort()
	z_cuts.sort()
	var floor_y := origin.y - thickness * 0.5
	var cell_index := 0
	for xi in range(x_cuts.size() - 1):
		for zi in range(z_cuts.size() - 1):
			var cell_min_x := x_cuts[xi]
			var cell_max_x := x_cuts[xi + 1]
			var cell_min_z := z_cuts[zi]
			var cell_max_z := z_cuts[zi + 1]
			if cell_max_x - cell_min_x <= 0.05 or cell_max_z - cell_min_z <= 0.05:
				continue
			var midpoint := Vector2((cell_min_x + cell_max_x) * 0.5, (cell_min_z + cell_max_z) * 0.5)
			var inside_opening := false
			for opening: Dictionary in openings:
				if _point_inside_opening(midpoint, opening):
					inside_opening = true
					break
			if inside_opening:
				continue
			_add_floor_rect(parent, "Floor_Cell_%02d" % cell_index, cell_min_x, cell_max_x, cell_min_z, cell_max_z, floor_y, thickness, Color(0.25, 0.28, 0.29))
			cell_index += 1

func _insert_sorted_unique(values: Array[float], value: float) -> void:
	for existing in values:
		if absf(existing - value) < 0.01:
			return
	values.append(value)

func _point_inside_opening(point: Vector2, opening: Dictionary) -> bool:
	var center: Array = opening["center_xz"]
	var size: Array = opening["size"]
	return absf(point.x - float(center[0])) < float(size[0]) * 0.5 and absf(point.y - float(center[1])) < float(size[1]) * 0.5

func _add_floor_rect(parent: Node3D, node_name: String, min_x: float, max_x: float, min_z: float, max_z: float, floor_y: float, thickness: float, color: Color) -> void:
	var width := max_x - min_x
	var depth := max_z - min_z
	if width <= 0.1 or depth <= 0.1:
		return
	_add_box(parent, node_name, Vector3((min_x + max_x) * 0.5, floor_y, (min_z + max_z) * 0.5), Vector3(width, thickness, depth), color)

func _add_box(parent: Node3D, node_name: String, position: Vector3, size: Vector3, color: Color) -> StaticBody3D:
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
	parent.add_child(body)
	return body

func _add_beam(parent: Node3D, node_name: String, start: Vector3, finish: Vector3, thickness: float, color: Color) -> void:
	var midpoint := (start + finish) * 0.5
	var length := start.distance_to(finish)
	var body := _add_box(parent, node_name, midpoint, Vector3(thickness, thickness, length), color)
	body.look_at(finish, Vector3.UP)

func _build_lighting() -> void:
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
	sun.rotation_degrees = Vector3(-48, -28, 0)
	sun.light_energy = 0.75
	add_child(sun)

func _build_camera(data: Dictionary) -> void:
	var min_x := INF
	var max_x := -INF
	var min_z := INF
	var max_z := -INF
	var min_y := INF
	var max_y := -INF
	var floors: Dictionary = {}
	for floor: Dictionary in data.get("floors", []):
		floors[str(floor.get("floor_id", ""))] = float(floor.get("elevation", 0.0))
	for space: Dictionary in data.get("spaces", []):
		var center: Array = space.get("center_xz", [0.0, 0.0])
		var size: Array = space.get("size", [4.0, 4.0])
		var half_x := float(size[0]) * 0.5
		var half_z := float(size[1]) * 0.5
		min_x = minf(min_x, float(center[0]) - half_x)
		max_x = maxf(max_x, float(center[0]) + half_x)
		min_z = minf(min_z, float(center[1]) - half_z)
		max_z = maxf(max_z, float(center[1]) + half_z)
		var elevation := float(floors.get(str(space.get("floor_id", "")), 0.0))
		min_y = minf(min_y, elevation - floor_thickness)
		max_y = maxf(max_y, elevation + wall_height + 0.8)
	if not is_finite(min_x) or not is_finite(min_y):
		push_warning("[MULTILEVEL] Не удалось вычислить границы для камеры.")
		return
	var target := Vector3((min_x + max_x) * 0.5, (min_y + max_y) * 0.5, (min_z + max_z) * 0.5)
	var span := maxf(max_x - min_x, max_z - min_z)
	span = maxf(span, max_y - min_y)
	var distance := maxf(18.0, span * 1.55)
	var camera := Camera3D.new()
	camera.name = "BlockoutCamera"
	camera.current = true
	camera.fov = 55.0
	camera.near = 0.05
	camera.far = maxf(200.0, distance * 5.0)
	add_child(camera)
	camera.global_position = target + Vector3(distance * 0.82, distance * 0.68, distance * 0.95)
	camera.look_at(target, Vector3.UP)

func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.9
	return material

func _v3(value: Array) -> Vector3:
	return Vector3(float(value[0]), float(value[1]), float(value[2]))
