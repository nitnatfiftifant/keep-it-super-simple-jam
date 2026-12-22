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
		_build_space(str(space["space_id"]), origin, dimensions, str(space.get("open_side", "")), floor_thickness, wall_height, openings)
		space_nodes[str(space["space_id"])] = origin
	for transition: Dictionary in data.get("vertical_transitions", []):
		_build_stairs(transition)
	_build_lighting()
	_build_camera(data)
	print("[MULTILEVEL] Blockout построен: %d spaces, %d vertical transitions." % [space_nodes.size(), stair_nodes.size()])
	return true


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
	var wall_y := origin.y + height * 0.5
	var half_x := size.x * 0.5
	var half_z := size.y * 0.5
	if open_side != "north":
		_add_box(root, "Wall_N", Vector3(origin.x, wall_y, origin.z - half_z), Vector3(size.x, height, wall_thickness), Color(0.38, 0.41, 0.42))
	if open_side != "south":
		_add_box(root, "Wall_S", Vector3(origin.x, wall_y, origin.z + half_z), Vector3(size.x, height, wall_thickness), Color(0.38, 0.41, 0.42))
	if open_side != "west":
		_add_box(root, "Wall_W", Vector3(origin.x - half_x, wall_y, origin.z), Vector3(wall_thickness, height, size.y), Color(0.38, 0.41, 0.42))
	if open_side != "east":
		_add_box(root, "Wall_E", Vector3(origin.x + half_x, wall_y, origin.z), Vector3(wall_thickness, height, size.y), Color(0.38, 0.41, 0.42))
	var label := Label3D.new()
	label.text = id
	label.position = origin + Vector3(0, 0.15, 0)
	label.font_size = 32
	label.modulate = Color(0.85, 0.9, 0.9)
	root.add_child(label)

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
		var p := a + delta * t
		var step_size := Vector3(width, maxf(0.12, absf(rise) * 0.92), tread + 0.08)
		var step := _add_box(root, "Step_%02d" % i, p, step_size, Color(0.43, 0.46, 0.47))
		step.look_at(step.global_position + direction, Vector3.UP)
	stair_nodes[id] = root
	var rail_offset := width * 0.5 + 0.08
	for sign_value in [-1.0, 1.0]:
		var rail_start := a + side * rail_offset + Vector3(0, 0.95, 0)
		var rail_end := b + side * rail_offset + Vector3(0, 0.95, 0)
		_add_beam(root, "Rail_%s" % str(sign_value), rail_start, rail_end, 0.08, Color(0.22, 0.27, 0.29))
	# A visible shaft frame makes the upper-floor opening explicit; the floor itself is authored around it.
	var shaft := MeshInstance3D.new()
	shaft.name = "ShaftGuide"
	var shaft_mesh := BoxMesh.new()
	shaft_mesh.size = Vector3(width + 0.35, absf(delta.y), 0.35)
	shaft.mesh = shaft_mesh
	shaft.position = (a + b) * 0.5
	shaft.material_override = _material(Color(0.18, 0.22, 0.24, 0.28), true)
	root.add_child(shaft)

func _build_floor_slab(parent: Node3D, origin: Vector3, size: Vector2, thickness: float, openings: Array[Dictionary]) -> void:
	var min_x := origin.x - size.x * 0.5
	var max_x := origin.x + size.x * 0.5
	var min_z := origin.z - size.y * 0.5
	var max_z := origin.z + size.y * 0.5
	if openings.is_empty():
		_add_box(parent, "Floor", Vector3(origin.x, origin.y - thickness * 0.5, origin.z), Vector3(size.x, thickness, size.y), Color(0.25, 0.28, 0.29))
		return
	# v0.2 supports one rectangular opening per floor-space footprint.
	var opening: Dictionary = openings[0]
	var center: Array = opening["center_xz"]
	var opening_size: Array = opening["size"]
	var hole_min_x := maxf(min_x, float(center[0]) - float(opening_size[0]) * 0.5)
	var hole_max_x := minf(max_x, float(center[0]) + float(opening_size[0]) * 0.5)
	var hole_min_z := maxf(min_z, float(center[1]) - float(opening_size[1]) * 0.5)
	var hole_max_z := minf(max_z, float(center[1]) + float(opening_size[1]) * 0.5)
	var floor_y := origin.y - thickness * 0.5
	var slab_color := Color(0.25, 0.28, 0.29)
	_add_floor_rect(parent, "Floor_West", min_x, hole_min_x, min_z, max_z, floor_y, thickness, slab_color)
	_add_floor_rect(parent, "Floor_East", hole_max_x, max_x, min_z, max_z, floor_y, thickness, slab_color)
	_add_floor_rect(parent, "Floor_North", hole_min_x, hole_max_x, min_z, hole_min_z, floor_y, thickness, slab_color)
	_add_floor_rect(parent, "Floor_South", hole_min_x, hole_max_x, hole_max_z, max_z, floor_y, thickness, slab_color)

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
	# The prototype scene is also intended to run directly with F6, so it owns
	# a framing camera instead of relying on an editor or project camera.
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
		max_y = maxf(max_y, elevation + wall_height)
	if not is_finite(min_x) or not is_finite(min_y):
		push_warning("[MULTILEVEL] Не удалось вычислить границы для камеры.")
		return
	var target := Vector3((min_x + max_x) * 0.5, (min_y + max_y) * 0.5, (min_z + max_z) * 0.5)
	var span := maxf(max_x - min_x, max_z - min_z)
	span = maxf(span, max_y - min_y)
	var distance := maxf(18.0, span * 1.65)
	var camera := Camera3D.new()
	camera.name = "BlockoutCamera"
	camera.current = true
	camera.fov = 55.0
	camera.near = 0.05
	camera.far = maxf(200.0, distance * 5.0)
	add_child(camera)
	camera.global_position = target + Vector3(distance * 0.82, distance * 0.68, distance * 0.95)
	camera.look_at(target, Vector3.UP)

func _material(color: Color, transparent := false) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.9
	if transparent:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return material

func _v3(value: Array) -> Vector3:
	return Vector3(float(value[0]), float(value[1]), float(value[2]))
