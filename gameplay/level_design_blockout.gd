extends Node3D

const LevelModelScript = preload("res://abstract_level/model/level_model.gd")
const TextSessionScript = preload("res://abstract_level/simulation/text_session.gd")
const LevelValidatorScript = preload("res://abstract_level/validation/level_validator.gd")
const LayoutValidatorScript = preload("res://gameplay/level_design_layout_validator.gd")
const BlockoutBuilderScript = preload("res://gameplay/level_design_blockout_builder.gd")
const ConsoleReportScript = preload("res://gameplay/level_design_console_report.gd")

@export_file("*.json") var quest_path := "res://tests/fixtures/sample_clinic.json"
@export_file("*.json") var level_design_path := "res://tests/fixtures/sample_clinic_level_design.json"
@export_file("*.json") var spatial_layout_path := "res://tests/fixtures/sample_clinic_level_design_layout.json"

const PLAYER_SPEED := 4.2
const MOUSE_SENSITIVITY := 0.0022
const PLAYER_LAYER := 1
const INTERACTABLE_LAYER := 2

var model: Variant
var session: Variant
var design: LevelDesignModel
var layout: Dictionary = {}
var builder: LevelDesignBlockoutBuilder
var player: CharacterBody3D
var camera: Camera3D
var raycast: RayCast3D
var hud: CanvasLayer
var status_label: Label
var inventory_label: Label
var prompt_label: Label
var log_label: Label
var current_space_id := ""
var current_quest_location_id := ""
var message_timer := 0.0

func _ready() -> void:
	_ready_input_map()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if not _load_level_package():
		return
	_build_environment()
	builder = BlockoutBuilderScript.new()
	builder.name = "LevelDesignBlockout"
	add_child(builder)
	if not builder.build(model, design, layout):
		push_error("Не удалось построить Level Design Blockout.")
		return
	ConsoleReportScript.print_report(model, design, layout)

	_build_player()
	_build_hud()
	for space_id: String in builder.space_areas:
		var area: Area3D = builder.space_areas[space_id]
		area.body_entered.connect(_on_space_body_entered.bind(space_id))
	current_space_id = str(layout.get("start_space_id", ""))
	current_quest_location_id = str(model.start_location_id)
	_refresh_hud()
	_set_message("BLOCKOUT ГОТОВ · " + str(model.display_name))

func _load_level_package() -> bool:
	var quest_data := _read_json_dictionary(quest_path, "Quest fixture")
	if quest_data.is_empty():
		return false
	var design_data := _read_json_dictionary(level_design_path, "Level Design fixture")
	if design_data.is_empty():
		return false
	var layout_data := _read_json_dictionary(spatial_layout_path, "Spatial Layout fixture")
	if layout_data.is_empty():
		return false

	var package_data: Dictionary = quest_data.duplicate(true)
	package_data["level_design"] = design_data
	model = LevelModelScript.from_dictionary(package_data)
	design = model.level_design as LevelDesignModel
	if design == null:
		push_error("LevelModel не загрузил LevelDesignModel.")
		return false

	for issue: Dictionary in model.validate_structure():
		if str(issue.get("severity", "ERROR")) == "ERROR":
			push_error("Quest Model [%s]: %s" % [str(issue.get("code", "UNKNOWN")), str(issue.get("message", ""))])
			return false

	var quest_report: Dictionary = LevelValidatorScript.validate(model, 50000)
	if not bool(quest_report.get("valid", false)):
		for issue: Dictionary in quest_report.get("issues", []):
			if str(issue.get("severity", "ERROR")) == "ERROR":
				push_error("Quest Validation [%s]: %s" % [str(issue.get("code", "UNKNOWN")), str(issue.get("message", ""))])
		push_error("Quest Model не прошёл LevelValidator.")
		return false

	var design_issues: Array = model.validate_level_design()
	if _has_errors(design_issues):
		_print_issues("Level Design", design_issues)
		return false
	var layout_issues: Array = LayoutValidatorScript.validate(design, layout_data, str(model.start_location_id))
	if _has_errors(layout_issues):
		_print_issues("Spatial Layout", layout_issues)
		return false

	layout = layout_data
	session = TextSessionScript.new(model)
	return true

func _read_json_dictionary(path: String, description: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_error("%s не найден: %s" % [description, path])
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("%s содержит некорректный JSON object: %s" % [description, path])
		return {}
	return parsed

func _print_issues(label: String, issues: Array) -> void:
	for issue: Dictionary in issues:
		push_error("%s [%s]: %s" % [label, str(issue.get("code", "UNKNOWN")), str(issue.get("message", ""))])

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
	environment.ambient_light_color = Color(0.52, 0.56, 0.58)
	environment.ambient_light_energy = 0.65
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	world.environment = environment
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, -28, 0)
	sun.light_energy = 0.55
	sun.shadow_enabled = true
	add_child(sun)

func _build_player() -> void:
	player = CharacterBody3D.new()
	player.name = "Player"
	player.collision_layer = PLAYER_LAYER
	player.collision_mask = PLAYER_LAYER
	var spawn: Array = layout.get("player_spawn", [0.0, 0.95, 0.0])
	player.position = Vector3(float(spawn[0]), float(spawn[1]), float(spawn[2]))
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
	body_visual.material_override = _material(Color(0.22, 0.28, 0.31))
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
	raycast.collision_mask = INTERACTABLE_LAYER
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
	top.custom_minimum_size = Vector2(450, 82)
	root.add_child(top)
	var top_box := VBoxContainer.new()
	top.add_child(top_box)
	status_label = Label.new()
	top_box.add_child(status_label)
	inventory_label = Label.new()
	top_box.add_child(inventory_label)
	var bottom := PanelContainer.new()
	bottom.anchor_left = 0.5
	bottom.anchor_right = 0.5
	bottom.anchor_top = 1.0
	bottom.anchor_bottom = 1.0
	bottom.offset_left = -350
	bottom.offset_right = 350
	bottom.offset_top = -88
	bottom.offset_bottom = -18
	root.add_child(bottom)
	var bottom_box := VBoxContainer.new()
	bottom.add_child(bottom_box)
	prompt_label = Label.new()
	prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bottom_box.add_child(prompt_label)
	log_label = Label.new()
	log_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bottom_box.add_child(log_label)
	var controls := Label.new()
	controls.position = Vector2(18, 108)
	controls.text = "WASD  ДВИЖЕНИЕ\nSHIFT  БЕГ\nE  ВЗАИМОДЕЙСТВИЕ\nESC  ОСВОБОДИТЬ МЫШЬ"
	controls.add_theme_color_override("font_color", Color(0.72, 0.78, 0.78))
	root.add_child(controls)
	_refresh_hud()

func _input(event: InputEvent) -> void:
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
	var input := Vector2(Input.get_action_strength("move_right") - Input.get_action_strength("move_left"), Input.get_action_strength("move_back") - Input.get_action_strength("move_forward"))
	var direction := (player.transform.basis * Vector3(input.x, 0.0, input.y)).normalized()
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
		if message_timer <= 0.0 and log_label != null:
			log_label.text = ""

func _on_space_body_entered(body: Node3D, space_id: String) -> void:
	if body == player:
		_enter_space(space_id)

func _enter_space(space_id: String) -> void:
	if space_id == current_space_id or not design.spaces.has(space_id):
		return
	var previous_space_id := current_space_id
	var target_quest_location := str(design.spaces[space_id].get("quest_location_id", ""))
	if not target_quest_location.is_empty() and target_quest_location != current_quest_location_id:
		var result: Dictionary = session.execute_command("перейти " + target_quest_location)
		if not bool(result.get("ok", false)):
			_set_message(str(result.get("message", "Логический переход не выполнен.")))
			if builder.space_centers.has(previous_space_id):
				player.global_position = builder.space_centers[previous_space_id] + Vector3(0, 0.95, 0)
				player.velocity = Vector3.ZERO
			return
		current_quest_location_id = target_quest_location
	current_space_id = space_id
	_set_message("ПРОСТРАНСТВО: " + str(design.spaces[space_id].get("name", space_id)).to_upper())
	_refresh_hud()

func _update_prompt() -> void:
	if raycast == null or prompt_label == null:
		return
	raycast.force_raycast_update()
	if raycast.is_colliding():
		var collider: Object = raycast.get_collider()
		if collider is Area3D and collider.has_meta("entity_id"):
			var entity_id := str(collider.get_meta("entity_id"))
			var entity: Dictionary = model.get_entity(entity_id)
			prompt_label.text = "E  ·  " + str(entity.get("name", entity_id))
			return
	prompt_label.text = "WASD — движение · SHIFT — бег · E — взаимодействие" if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED else "Мышь освобождена · нажми ЛКМ для возврата к управлению"

func _interact() -> void:
	if raycast == null:
		return
	raycast.force_raycast_update()
	if not raycast.is_colliding():
		_set_message("Здесь нечего использовать.")
		return
	var collider: Object = raycast.get_collider()
	if not (collider is Area3D) or not collider.has_meta("entity_id"):
		_set_message("Это не интерактивный объект.")
		return
	var entity_id := str(collider.get_meta("entity_id"))
	var entity: Dictionary = model.get_entity(entity_id)
	var matching_actions: Array = []
	for action_id: String in model.actions:
		var action: Dictionary = model.get_action(action_id)
		if str(action.get("target_id", "")) == entity_id:
			matching_actions.append(action)
	if matching_actions.is_empty():
		var inspect_result: Dictionary = session.execute_command("осмотреть " + entity_id)
		_set_message(str(inspect_result.get("message", "Осмотреть не удалось.")))
		return
	var result: Dictionary = {"ok": false, "message": "Нет подходящего действия."}
	var completed_action: Dictionary = {}
	for action: Dictionary in matching_actions:
		var verb := str(action.get("verb", "")).to_lower()
		var command := ""
		if verb == "take":
			command = "взять " + entity_id
		elif verb == "use":
			var item_id := str(action.get("item_id", ""))
			command = "использовать " + item_id + " на " + entity_id if not item_id.is_empty() else "использовать " + entity_id
		elif verb == "inspect":
			command = "осмотреть " + entity_id
		elif verb == "act":
			var action_id := str(action.get("id", "")).strip_edges()
			if not action_id.is_empty():
				command = "действие " + action_id
		if command.is_empty():
			continue
		result = session.execute_command(command)
		if bool(result.get("ok", false)):
			completed_action = action
			break
	if bool(result.get("ok", false)):
		_apply_action_visuals(completed_action, entity_id)
	_set_message(str(result.get("message", "Действие не выполнено.")))
	_refresh_hud()

func _apply_action_visuals(action: Dictionary, target_id: String) -> void:
	var entity: Dictionary = model.get_entity(target_id)
	if str(action.get("verb", "")) == "take" and str(entity.get("type", "")).begins_with("item_"):
		builder.remove_entity(target_id)
	for effect: Variant in action.get("effects", []):
		if typeof(effect) != TYPE_DICTIONARY:
			continue
		if str(effect.get("op", "")) == "OPEN_GATE":
			builder.open_gate(str(effect.get("gate_id", "")))

func _refresh_hud() -> void:
	if status_label == null:
		return
	var space_name := current_space_id
	if design.spaces.has(current_space_id):
		space_name = str(design.spaces[current_space_id].get("name", current_space_id))
	var location: Dictionary = model.get_location(current_quest_location_id)
	status_label.text = "%s  ·  %s" % [str(location.get("name", current_quest_location_id)).to_upper(), space_name.to_upper()]
	var inventory_parts: Array[String] = []
	for item_id: Variant in session.state.inventory.keys():
		var item: Dictionary = model.get_entity(str(item_id))
		inventory_parts.append(str(item.get("name", item_id)))
	inventory_label.text = "ИНВЕНТАРЬ: " + (", ".join(inventory_parts) if not inventory_parts.is_empty() else "пусто")

func _set_message(message: String) -> void:
	if log_label != null:
		log_label.text = message
		message_timer = 4.0

func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.9
	return material

func _has_errors(issues: Array) -> bool:
	for issue: Dictionary in issues:
		if str(issue.get("severity", "ERROR")) == "ERROR":
			return true
	return false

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
