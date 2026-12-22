extends Node3D

const LevelModelScript = preload("res://abstract_level/model/level_model.gd")
const TextSessionScript = preload("res://abstract_level/simulation/text_session.gd")
const FIXTURE_PATH := "res://tests/fixtures/sample_clinic.json"

const ROOM_SIZE := 10.0
const WALL_HEIGHT := 3.2
const WALL_THICKNESS := 0.35
const PLAYER_SPEED := 4.2
const MOUSE_SENSITIVITY := 0.0022

var model: Variant
var session: Variant
var player: CharacterBody3D
var camera: Camera3D
var raycast: RayCast3D
var hud: CanvasLayer
var prompt_label: Label
var status_label: Label
var log_label: Label
var inventory_label: Label
var door_body: StaticBody3D
var door_mesh: MeshInstance3D
var interactables: Dictionary = {}
var room_positions := {
	"reception": Vector3(0, 0, 0),
	"records_office": Vector3(-12, 0, 0),
	"generator_room": Vector3(12, 0, 0),
	"archive": Vector3(0, 0, -12)
}
var room_names := {
	"reception": "ПРИЁМНАЯ",
	"records_office": "АРХИВ ДОКУМЕНТОВ",
	"generator_room": "ГЕНЕРАТОРНАЯ",
	"archive": "АРХИВ"
}
var current_room := ""
var message_timer := 0.0
var interaction_message := ""
var completed := false

func _ready() -> void:
	_ready_input_map()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if not _load_level():
		return
	_build_environment()
	_build_level()
	_build_player()
	_build_hud()
	_enter_room("reception")
	_set_message("Найди способ открыть дверь архива.")

func _load_level() -> bool:
	if not FileAccess.file_exists(FIXTURE_PATH):
		push_error("Не найден fixture: " + FIXTURE_PATH)
		return false
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(FIXTURE_PATH))
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("Некорректный JSON fixture.")
		return false
	model = LevelModelScript.from_dictionary(parsed)
	var issues: Array = model.validate_structure()
	for issue: Dictionary in issues:
		if str(issue.get("severity", "")) == "ERROR":
			push_error("Fixture не прошёл валидацию: " + str(issue.get("message", "")))
			return false
	session = TextSessionScript.new(model)
	return true

func _build_environment() -> void:
	var world := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.055, 0.075, 0.09)
	sky_material.sky_horizon_color = Color(0.12, 0.14, 0.15)
	sky_material.ground_bottom_color = Color(0.025, 0.03, 0.035)
	sky_material.ground_horizon_color = Color(0.09, 0.10, 0.11)
	sky.sky_material = sky_material
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.48, 0.53, 0.57)
	environment.ambient_light_energy = 0.55
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	world.environment = environment
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, -28, 0)
	sun.light_energy = 0.45
	sun.shadow_enabled = true
	add_child(sun)

func _build_level() -> void:
	_build_room("reception", ["west", "east", "north"])
	_build_room("records_office", ["east"])
	_build_room("generator_room", ["west"])
	_build_room("archive", ["south"])
	_build_corridor(Vector3(-6, 0, 0), Vector3(2, 0, 2.6))
	_build_corridor(Vector3(6, 0, 0), Vector3(2, 0, 2.6))
	_build_corridor(Vector3(0, 0, -6), Vector3(2.6, 0, 2))
	_build_door()
	_build_room_trigger("reception", Vector3(0, 0.1, 0))
	_build_room_trigger("records_office", Vector3(-12, 0.1, 0))
	_build_room_trigger("generator_room", Vector3(12, 0.1, 0))
	_build_room_trigger("archive", Vector3(0, 0.1, -12))
	_build_entity("staff_card", Vector3(-13.0, 0.45, -1.0), Color(0.22, 0.72, 0.85))
	_build_entity("fuse", Vector3(12.8, 0.45, -1.0), Color(0.9, 0.68, 0.25))
	_build_entity("power_panel", Vector3(9.0, 1.15, -3.4), Color(0.35, 0.56, 0.48))
	_build_entity("archive_gate", Vector3(0, 1.0, -6.0), Color(0.72, 0.32, 0.24))
	_build_entity("case_file", Vector3(1.0, 0.5, -13.0), Color(0.78, 0.74, 0.58))

func _build_room(room_id: String, openings: Array) -> void:
	var center: Vector3 = room_positions[room_id]
	_add_box("Floor_" + room_id, center + Vector3(0, -0.2, 0), Vector3(ROOM_SIZE, 0.4, ROOM_SIZE), Color(0.16, 0.18, 0.19), true)
	var half := ROOM_SIZE * 0.5
	var gap := 2.7
	if openings.has("north"):
		_add_wall_segment(room_id + "_north_l", center + Vector3(-half / 2.0 - gap / 4.0, WALL_HEIGHT / 2.0, -half), Vector3(half - gap / 2.0, WALL_HEIGHT, WALL_THICKNESS), Color(0.27, 0.30, 0.31))
		_add_wall_segment(room_id + "_north_r", center + Vector3(half / 2.0 + gap / 4.0, WALL_HEIGHT / 2.0, -half), Vector3(half - gap / 2.0, WALL_HEIGHT, WALL_THICKNESS), Color(0.27, 0.30, 0.31))
	else:
		_add_wall_segment(room_id + "_north", center + Vector3(0, WALL_HEIGHT / 2.0, -half), Vector3(ROOM_SIZE, WALL_HEIGHT, WALL_THICKNESS), Color(0.27, 0.30, 0.31))
	if openings.has("south"):
		_add_wall_segment(room_id + "_south_l", center + Vector3(-half / 2.0 - gap / 4.0, WALL_HEIGHT / 2.0, half), Vector3(half - gap / 2.0, WALL_HEIGHT, WALL_THICKNESS), Color(0.27, 0.30, 0.31))
		_add_wall_segment(room_id + "_south_r", center + Vector3(half / 2.0 + gap / 4.0, WALL_HEIGHT / 2.0, half), Vector3(half - gap / 2.0, WALL_HEIGHT, WALL_THICKNESS), Color(0.27, 0.30, 0.31))
	else:
		_add_wall_segment(room_id + "_south", center + Vector3(0, WALL_HEIGHT / 2.0, half), Vector3(ROOM_SIZE, WALL_HEIGHT, WALL_THICKNESS), Color(0.27, 0.30, 0.31))
	if openings.has("west"):
		_add_wall_segment(room_id + "_west_a", center + Vector3(-half, WALL_HEIGHT / 2.0, -half / 2.0 - gap / 4.0), Vector3(WALL_THICKNESS, WALL_HEIGHT, half - gap / 2.0), Color(0.27, 0.30, 0.31))
		_add_wall_segment(room_id + "_west_b", center + Vector3(-half, WALL_HEIGHT / 2.0, half / 2.0 + gap / 4.0), Vector3(WALL_THICKNESS, WALL_HEIGHT, half - gap / 2.0), Color(0.27, 0.30, 0.31))
	else:
		_add_wall_segment(room_id + "_west", center + Vector3(-half, WALL_HEIGHT / 2.0, 0), Vector3(WALL_THICKNESS, WALL_HEIGHT, ROOM_SIZE), Color(0.27, 0.30, 0.31))
	if openings.has("east"):
		_add_wall_segment(room_id + "_east_a", center + Vector3(half, WALL_HEIGHT / 2.0, -half / 2.0 - gap / 4.0), Vector3(WALL_THICKNESS, WALL_HEIGHT, half - gap / 2.0), Color(0.27, 0.30, 0.31))
		_add_wall_segment(room_id + "_east_b", center + Vector3(half, WALL_HEIGHT / 2.0, half / 2.0 + gap / 4.0), Vector3(WALL_THICKNESS, WALL_HEIGHT, half - gap / 2.0), Color(0.27, 0.30, 0.31))
	else:
		_add_wall_segment(room_id + "_east", center + Vector3(half, WALL_HEIGHT / 2.0, 0), Vector3(WALL_THICKNESS, WALL_HEIGHT, ROOM_SIZE), Color(0.27, 0.30, 0.31))
	_add_box("CeilingLight_" + room_id, center + Vector3(0, WALL_HEIGHT - 0.12, 0), Vector3(2.0, 0.08, 0.45), Color(0.65, 0.72, 0.69), false)
	var lamp := OmniLight3D.new()
	lamp.position = center + Vector3(0, 2.7, 0)
	lamp.light_color = Color(0.72, 0.82, 0.78)
	lamp.light_energy = 0.75
	lamp.omni_range = 9.0
	lamp.shadow_enabled = false
	add_child(lamp)

func _add_wall_segment(label: String, position: Vector3, size: Vector3, color: Color) -> void:
	_add_box(label, position, size, color, true)

func _build_corridor(position: Vector3, size: Vector3) -> void:
	_add_box("CorridorFloor", position + Vector3(0, -0.2, 0), size + Vector3(0, 0.4, 0), Color(0.13, 0.15, 0.16), true)
	if size.z > size.x:
		_add_box("CorridorWallA", position + Vector3(0, WALL_HEIGHT / 2.0, -size.z / 2.0), Vector3(size.x, WALL_HEIGHT, WALL_THICKNESS), Color(0.24, 0.27, 0.28), true)
		_add_box("CorridorWallB", position + Vector3(0, WALL_HEIGHT / 2.0, size.z / 2.0), Vector3(size.x, WALL_HEIGHT, WALL_THICKNESS), Color(0.24, 0.27, 0.28), true)
	else:
		_add_box("CorridorWallA", position + Vector3(-size.x / 2.0, WALL_HEIGHT / 2.0, 0), Vector3(WALL_THICKNESS, WALL_HEIGHT, size.z), Color(0.24, 0.27, 0.28), true)
		_add_box("CorridorWallB", position + Vector3(size.x / 2.0, WALL_HEIGHT / 2.0, 0), Vector3(WALL_THICKNESS, WALL_HEIGHT, size.z), Color(0.24, 0.27, 0.28), true)

func _build_door() -> void:
	door_body = StaticBody3D.new()
	door_body.name = "ArchiveSecurityDoor"
	door_body.position = Vector3(0, 1.55, -6.0)
	var shape_node := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(2.5, 3.1, 0.35)
	shape_node.shape = shape
	door_body.add_child(shape_node)
	add_child(door_body)
	door_mesh = MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = shape.size
	door_mesh.mesh = mesh
	door_mesh.material_override = _material(Color(0.42, 0.20, 0.17), 0.15, 0.75)
	door_body.add_child(door_mesh)
	var sign_mesh := _make_box_mesh(Vector3(1.2, 0.22, 0.08), Color(0.72, 0.25, 0.18))
	sign_mesh.position = Vector3(0, 0.55, -0.22)
	door_body.add_child(sign_mesh)

func _build_room_trigger(room_id: String, position: Vector3) -> void:
	var area := Area3D.new()
	area.name = "RoomTrigger_" + room_id
	area.position = position
	area.collision_layer = 0
	area.collision_mask = 1
	var shape_node := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(8.8, 3.0, 8.8)
	shape_node.shape = shape
	area.add_child(shape_node)
	area.body_entered.connect(_on_room_body_entered.bind(room_id))
	add_child(area)

func _build_entity(entity_id: String, position: Vector3, color: Color) -> void:
	var entity: Dictionary = model.get_entity(entity_id)
	if entity.is_empty():
		return
	var area := Area3D.new()
	area.name = "Entity_" + entity_id
	area.position = position
	area.collision_layer = 2
	area.collision_mask = 0
	var shape_node := CollisionShape3D.new()
	var shape := SphereShape3D.new()
	shape.radius = 1.25 if entity_id in ["archive_gate", "power_panel"] else 1.15
	shape_node.shape = shape
	area.add_child(shape_node)
	var visual_size := Vector3(0.55, 0.16, 0.38)
	if entity_id == "power_panel":
		visual_size = Vector3(0.9, 1.35, 0.22)
	elif entity_id == "archive_gate":
		visual_size = Vector3(0.5, 0.5, 0.25)
	elif entity_id == "case_file":
		visual_size = Vector3(0.65, 0.12, 0.45)
	var visual := _make_box_mesh(visual_size, color)
	visual.position.y = -0.18 if entity_id == "power_panel" else 0.0
	area.add_child(visual)
	var light := OmniLight3D.new()
	light.position.y = 0.45
	light.light_color = color
	light.light_energy = 0.32
	light.omni_range = 2.4
	light.shadow_enabled = false
	area.add_child(light)
	var label := Label3D.new()
	label.text = str(entity.get("name", entity_id))
	label.position = Vector3(0, 0.85, 0)
	label.font_size = 28
	label.pixel_size = 0.004
	label.modulate = Color(0.85, 0.9, 0.88)
	area.add_child(label)
	area.set_meta("entity_id", entity_id)
	area.body_entered.connect(_on_interactable_body_entered.bind(entity_id))
	add_child(area)
	interactables[entity_id] = area

func _build_player() -> void:
	player = CharacterBody3D.new()
	player.name = "Player"
	player.position = Vector3(0, 0.95, 2.0)
	player.floor_snap_length = 0.25
	var collision := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.34
	capsule.height = 1.85
	collision.shape = capsule
	player.add_child(collision)
	var body_visual := MeshInstance3D.new()
	var capsule_mesh := CapsuleMesh.new()
	capsule_mesh.radius = 0.32
	capsule_mesh.height = 1.8
	body_visual.mesh = capsule_mesh
	body_visual.position.y = 0.0
	body_visual.material_override = _material(Color(0.22, 0.28, 0.31), 0.0, 0.9)
	player.add_child(body_visual)
	var head := Node3D.new()
	head.name = "Head"
	head.position.y = 0.63
	player.add_child(head)
	camera = Camera3D.new()
	camera.position = Vector3(0, 0.05, 0)
	camera.current = true
	camera.fov = 78.0
	head.add_child(camera)
	raycast = RayCast3D.new()
	raycast.target_position = Vector3(0, 0, -3.0)
	raycast.collision_mask = 2
	raycast.collide_with_areas = true
	raycast.enabled = true
	camera.add_child(raycast)
	add_child(player)

func _build_hud() -> void:
	hud = CanvasLayer.new()
	add_child(hud)
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hud.add_child(root)
	var top := PanelContainer.new()
	top.position = Vector2(18, 16)
	top.custom_minimum_size = Vector2(360, 66)
	root.add_child(top)
	var top_box := VBoxContainer.new()
	top.add_child(top_box)
	status_label = Label.new()
	status_label.text = "МЕДИЦИНСКИЙ КОМПЛЕКС · ПРИЁМНАЯ"
	top_box.add_child(status_label)
	inventory_label = Label.new()
	inventory_label.text = "ИНВЕНТАРЬ: пусто"
	top_box.add_child(inventory_label)
	var bottom := PanelContainer.new()
	bottom.anchor_left = 0.5
	bottom.anchor_right = 0.5
	bottom.anchor_top = 1.0
	bottom.anchor_bottom = 1.0
	bottom.offset_left = -330
	bottom.offset_right = 330
	bottom.offset_top = -86
	bottom.offset_bottom = -18
	root.add_child(bottom)
	var bottom_box := VBoxContainer.new()
	bottom.add_child(bottom_box)
	prompt_label = Label.new()
	prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	prompt_label.text = "WASD — движение · мышь — обзор · E — взаимодействие"
	bottom_box.add_child(prompt_label)
	log_label = Label.new()
	log_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	log_label.text = ""
	bottom_box.add_child(log_label)
	var controls := Label.new()
	controls.position = Vector2(18, 92)
	controls.text = "WASD  ДВИЖЕНИЕ\nSHIFT  БЕГ\nE  ВЗАИМОДЕЙСТВИЕ\nESC  ОСВОБОДИТЬ МЫШЬ"
	controls.add_theme_color_override("font_color", Color(0.72, 0.78, 0.78))
	root.add_child(controls)

func _input(event: InputEvent) -> void:
	# Обрабатываем мышь до GUI: полноэкранный HUD иначе поглощает motion-события.
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		if player == null:
			return
		player.rotate_y(-event.relative.x * MOUSE_SENSITIVITY)
		var head: Node3D = player.get_node_or_null("Head")
		if head != null:
			head.rotation.x = clampf(head.rotation.x - event.relative.y * MOUSE_SENSITIVITY, deg_to_rad(-78), deg_to_rad(78))
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED else Input.MOUSE_MODE_CAPTURED
		elif event.keycode == KEY_E and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			_interact()
	elif event is InputEventMouseButton and event.pressed and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _physics_process(delta: float) -> void:
	if player == null:
		return
	var input := Vector2(
		Input.get_action_strength("move_right") - Input.get_action_strength("move_left"),
		Input.get_action_strength("move_back") - Input.get_action_strength("move_forward")
	)
	var direction := (player.transform.basis * Vector3(input.x, 0, input.y)).normalized()
	var speed := PLAYER_SPEED * (1.55 if Input.is_key_pressed(KEY_SHIFT) else 1.0)
	player.velocity.x = direction.x * speed
	player.velocity.z = direction.z * speed
	if not player.is_on_floor():
		player.velocity.y -= 22.0 * delta
	else:
		player.velocity.y = -0.5
	player.move_and_slide()
	_update_prompt()
	if message_timer > 0.0:
		message_timer -= delta
		if message_timer <= 0.0:
			log_label.text = ""

func _enter_room(room_id: String) -> void:
	if room_id == current_room:
		return
	if not current_room.is_empty():
		var result: Dictionary = session.execute_command("перейти " + room_id)
		if not bool(result.get("ok", false)):
			_set_message(str(result.get("message", "Переход невозможен.")))
			return
	else:
		current_room = room_id
		return
	current_room = room_id
	_set_message("ЛОКАЦИЯ: " + str(room_names.get(room_id, room_id)))
	_refresh_hud()

func _on_room_body_entered(body: Node3D, room_id: String) -> void:
	if body == player:
		_enter_room(room_id)

func _on_interactable_body_entered(_body: Node3D, _entity_id: String) -> void:
	pass

func _update_prompt() -> void:
	if raycast == null or prompt_label == null:
		return
	raycast.force_raycast_update()
	if raycast.is_colliding():
		var collider := raycast.get_collider()
		if collider is Area3D and collider.has_meta("entity_id"):
			var entity_id := str(collider.get_meta("entity_id"))
			var entity: Dictionary = model.get_entity(entity_id)
			prompt_label.text = "E  ·  " + str(entity.get("name", entity_id))
			return
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		prompt_label.text = "WASD — движение · SHIFT — бег · E — взаимодействие"
	else:
		prompt_label.text = "Мышь освобождена · нажми ЛКМ для возврата к управлению"

func _interact() -> void:
	raycast.force_raycast_update()
	if not raycast.is_colliding():
		_set_message("Здесь нечего использовать.")
		return
	var collider := raycast.get_collider()
	if not (collider is Area3D) or not collider.has_meta("entity_id"):
		_set_message("Это не выглядит интерактивным.")
		return
	var entity_id := str(collider.get_meta("entity_id"))
	var entity: Dictionary = model.get_entity(entity_id)
	var entity_type := str(entity.get("type", ""))
	var result: Dictionary = {}
	if entity_type.begins_with("item_"):
		result = session.execute_command("взять " + entity_id)
		if bool(result.get("ok", false)):
			if interactables.has(entity_id):
				interactables[entity_id].queue_free()
				interactables.erase(entity_id)
	elif entity_id == "power_panel":
		result = session.execute_command("использовать fuse на power_panel")
	elif entity_id == "archive_gate":
		result = session.execute_command("использовать staff_card на archive_gate")
		if bool(result.get("ok", false)):
			_open_physical_door()
	elif entity_type == "objective":
		result = session.execute_command("взять " + entity_id)
		if bool(result.get("ok", false)):
			completed = true
			_set_message("ЦЕЛЬ ДОСТИГНУТА · СЕГМЕНТ ЗАВЕРШЁН")
	else:
		result = session.execute_command("осмотреть " + entity_id)
	_set_message(str(result.get("message", "Нет результата.")))
	_refresh_hud()

func _open_physical_door() -> void:
	if door_body == null:
		return
	var tween := create_tween()
	tween.tween_property(door_body, "position:y", 5.2, 0.9).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	await tween.finished
	for child in door_body.get_children():
		if child is CollisionShape3D:
			child.disabled = true

func _refresh_hud() -> void:
	if status_label == null:
		return
	status_label.text = "МЕДИЦИНСКИЙ КОМПЛЕКС · " + str(room_names.get(current_room, current_room)).to_upper()
	var inventory_parts: Array[String] = []
	for item_id: Variant in session.state.inventory.keys():
		var item: Dictionary = model.get_entity(str(item_id))
		inventory_parts.append(str(item.get("name", item_id)))
	inventory_label.text = "ИНВЕНТАРЬ: " + (", ".join(inventory_parts) if not inventory_parts.is_empty() else "пусто")

func _set_message(message: String) -> void:
	interaction_message = message
	if log_label != null:
		log_label.text = message
		message_timer = 4.0

func _add_box(label: String, position: Vector3, size: Vector3, color: Color, collision: bool) -> Node3D:
	var root := Node3D.new()
	root.name = label
	root.position = position
	var mesh_instance := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh_instance.mesh = mesh
	mesh_instance.material_override = _material(color, 0.0, 0.92)
	root.add_child(mesh_instance)
	if collision:
		var body := StaticBody3D.new()
		var shape_node := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = size
		shape_node.shape = shape
		body.add_child(shape_node)
		root.add_child(body)
	add_child(root)
	return root

func _make_box_mesh(size: Vector3, color: Color) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	instance.mesh = mesh
	instance.material_override = _material(color, 0.05, 0.7)
	return instance

func _material(color: Color, metallic: float, roughness: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.metallic = metallic
	material.roughness = roughness
	return material

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _ready_input_map() -> void:
	_add_key_action("move_forward", KEY_W)
	_add_key_action("move_back", KEY_S)
	_add_key_action("move_left", KEY_A)
	_add_key_action("move_right", KEY_D)

func _add_key_action(action_name: String, key: Key) -> void:
	if not InputMap.has_action(action_name):
		InputMap.add_action(action_name)
	var event := InputEventKey.new()
	event.physical_keycode = key
	InputMap.action_add_event(action_name, event)
