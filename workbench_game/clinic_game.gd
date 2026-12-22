extends Control

const LevelModelScript = preload("res://abstract_level/model/level_model.gd")
const TextSessionScript = preload("res://abstract_level/simulation/text_session.gd")
const DEFAULT_LEVEL_PATH := "res://tests/fixtures/sample_clinic.json"

var _model: LevelModel
var _session: TextSession
var _location_title: Label
var _location_description: Label
var _connections_box: VBoxContainer
var _entities_box: VBoxContainer
var _actions_box: VBoxContainer
var _inventory_label: Label
var _objective_label: Label
var _log: RichTextLabel
var _status_label: Label

func _ready() -> void:
	_build_ui()
	_load_level(DEFAULT_LEVEL_PATH)

func _build_ui() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var background := ColorRect.new()
	background.color = Color("10151b")
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(background)

	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 12)
	root.add_theme_constant_override("margin_left", 22)
	root.add_theme_constant_override("margin_top", 18)
	root.add_theme_constant_override("margin_right", 22)
	root.add_theme_constant_override("margin_bottom", 18)
	add_child(root)

	var header := HBoxContainer.new()
	root.add_child(header)
	var title := Label.new()
	title.text = "SAN CRISTOBAL  /  FIELD TERMINAL"
	title.add_theme_font_size_override("font_size", 19)
	title.add_theme_color_override("font_color", Color("d5e0e8"))
	header.add_child(title)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(spacer)
	_status_label = Label.new()
	_status_label.text = "СЕССИЯ НЕ ЗАПУЩЕНА"
	_status_label.add_theme_color_override("font_color", Color("91a6b5"))
	header.add_child(_status_label)

	var separator := HSeparator.new()
	root.add_child(separator)
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 14)
	root.add_child(body)

	var left := _make_panel(body, "ЛОКАЦИЯ", 0.27)
	_location_title = _make_label(left, "Ожидание…", 17, Color("e4edf3"))
	_location_description = _make_label(left, "", 12, Color("9baab5"))
	_make_label(left, "СОЕДИНЕНИЯ", 11, Color("83b9cf"))
	_connections_box = VBoxContainer.new()
	left.add_child(_connections_box)

	var middle := _make_panel(body, "ОБНАРУЖЕНО", 0.39)
	_entities_box = VBoxContainer.new()
	middle.add_child(_entities_box)
	_make_label(middle, "ДЕЙСТВИЯ В ПОМЕЩЕНИИ", 11, Color("83b9cf"))
	_actions_box = VBoxContainer.new()
	middle.add_child(_actions_box)

	var right := _make_panel(body, "СОСТОЯНИЕ", 0.34)
	_objective_label = _make_label(right, "ЦЕЛЬ: —", 12, Color("d6c58e"))
	_inventory_label = _make_label(right, "ИНВЕНТАРЬ: пусто", 12, Color("c4d2dc"))
	_make_label(right, "ЖУРНАЛ СОБЫТИЙ", 11, Color("83b9cf"))
	_log = RichTextLabel.new()
	_log.bbcode_enabled = true
	_log.scroll_following = true
	_log.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log.custom_minimum_size.y = 250
	right.add_child(_log)
	var help := Label.new()
	help.text = "Исследуйте помещения, осматривайте объекты и используйте найденные предметы."
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	help.add_theme_font_size_override("font_size", 10)
	help.add_theme_color_override("font_color", Color("718391"))
	root.add_child(help)

func _make_panel(parent: Node, heading: String, width_ratio: float) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_stretch_ratio = width_ratio
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var style := StyleBoxFlat.new()
	style.bg_color = Color("19232c")
	style.border_color = Color("2d414e")
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 12
	style.content_margin_bottom = 12
	panel.add_theme_stylebox_override("panel", style)
	parent.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 9)
	panel.add_child(column)
	var label := Label.new()
	label.text = heading
	label.add_theme_font_size_override("font_size", 11)
	label.add_theme_color_override("font_color", Color("83b9cf"))
	column.add_child(label)
	var line := HSeparator.new()
	column.add_child(line)
	return column

func _make_label(parent: Node, value: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(label)
	return label

func _load_level(path: String) -> void:
	if not FileAccess.file_exists(path):
		_status_label.text = "ОШИБКА ЗАГРУЗКИ"
		_append_log("[color=#e58a83]Не найден файл уровня: %s[/color]" % path)
		return
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		_append_log("[color=#e58a83]Не удалось открыть файл уровня.[/color]")
		return
	var parsed = JSON.parse_string(file.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		_append_log("[color=#e58a83]JSON уровня имеет неверный формат.[/color]")
		return
	_model = LevelModelScript.from_dictionary(parsed)
	if not _model.source_issues.is_empty():
		_append_log("[color=#e58a83]В модели обнаружены ошибки источника: %s[/color]" % str(_model.source_issues))
		return
	_session = TextSessionScript.new(_model)
	_status_label.text = "СЕССИЯ АКТИВНА"
	_append_log("[color=#83b9cf]Сценарий загружен: %s[/color]" % _model.display_name)
	_append_log("Вы пришли в себя в медицинском комплексе. Нужно разобраться, что произошло, и найти выход.")
	_refresh()

func _refresh() -> void:
	if _session == null:
		return
	var state: WorldState = _session.state
	var location := _model.get_location(state.current_location)
	_location_title.text = str(location.get("name", state.current_location))
	_location_description.text = "Сектор: %s\nПосещено помещений: %d" % [state.current_location, state.visited_locations.size()]
	_clear_box(_connections_box)
	for raw_connection: Variant in location.get("connections", []):
		var connection: Dictionary = {"to": str(raw_connection)} if typeof(raw_connection) == TYPE_STRING else raw_connection
		var target_id := str(connection.get("to", ""))
		var target := _model.get_location(target_id)
		var gate_id := str(connection.get("gate_id", ""))
		var locked := not gate_id.is_empty() and not state.is_gate_open(gate_id)
		var button := _make_button(("ЗАКРЫТО  ·  " if locked else "ПЕРЕЙТИ  ·  ") + str(target.get("name", target_id)))
		button.disabled = locked
		button.pressed.connect(_run_command.bind("перейти " + target_id))
		_connections_box.add_child(button)
		if locked:
			_make_label(_connections_box, "Требуется открыть: %s" % str(_model.get_entity(gate_id).get("name", gate_id)), 10, Color("c18c7d"))

	_clear_box(_entities_box)
	var entities_here := _model.get_entities_at(state.current_location)
	var visible_count := 0
	for entity: Dictionary in entities_here:
		if not bool(entity.get("visible", true)):
			continue
		visible_count += 1
		var entity_id := str(entity.get("id", ""))
		var entity_name := str(entity.get("name", entity_id))
		if state.is_entity_revealed(entity_id):
			_make_label(_entities_box, "• %s" % entity_name, 12, Color("c7d6df"))
		var inspect_caption := "ИЗУЧИТЬ  ·  " if state.is_entity_revealed(entity_id) else "ОСМОТРЕТЬ  ·  "
		var inspect_button := _make_button(inspect_caption + entity_name)
		inspect_button.pressed.connect(_run_command.bind("осмотреть " + entity_id))
		_entities_box.add_child(inspect_button)
	if visible_count == 0:
		_make_label(_entities_box, "Ничего заметного.", 11, Color("83939f"))

	_clear_box(_actions_box)
	var action_count := 0
	for action_id: String in _model.actions:
		var action := _model.get_action(action_id)
		if str(action.get("location_id", "")) != state.current_location:
			continue
		if bool(action.get("one_shot", true)) and bool(state.completed_actions.get(action_id, false)):
			continue
		var verb := str(action.get("verb", ""))
		var target_id := str(action.get("target_id", ""))
		var item_id := str(action.get("item_id", ""))
		var command := "действие " + action_id
		if verb == "take":
			command = "взять " + target_id
		elif verb == "use":
			command = "использовать %s на %s" % [item_id, target_id]
		elif verb == "solve":
			continue
		var action_name := str(action.get("name", action.get("success_message", action_id)))
		var button := _make_button("ВЫПОЛНИТЬ  ·  " + action_name)
		button.pressed.connect(_run_command.bind(command))
		_actions_box.add_child(button)
		action_count += 1
	if action_count == 0:
		_make_label(_actions_box, "Нет доступных действий в этом помещении.", 11, Color("83939f"))

	var inventory_parts: Array[String] = []
	for item_id: String in state.inventory:
		var item := _model.get_entity(item_id)
		inventory_parts.append("%s × %d" % [str(item.get("name", item_id)), int(state.inventory[item_id])])
	_inventory_label.text = "ИНВЕНТАРЬ: " + (", ".join(inventory_parts) if not inventory_parts.is_empty() else "пусто")
	var goals_done := 0
	for goal_id: String in _model.goal_entity_ids:
		if bool(state.completed_tasks.get(goal_id, false)) or bool(state.completed_actions.get(goal_id, false)):
			goals_done += 1
	_objective_label.text = "ЦЕЛЬ: %d / %d" % [goals_done, _model.goal_entity_ids.size()]
	if goals_done == _model.goal_entity_ids.size() and not _model.goal_entity_ids.is_empty():
		_status_label.text = "ЦЕЛЬ ДОСТИГНУТА"

func _run_command(command: String) -> void:
	if _session == null:
		return
	var result: Dictionary = _session.execute_command(command)
	var ok := bool(result.get("ok", false))
	var message := str(result.get("message", "Команда завершилась без сообщения."))
	_append_log(("[color=#9acb9f]" if ok else "[color=#e58a83]") + message + "[/color]")
	_refresh()

func _append_log(message: String) -> void:
	if _log == null:
		return
	_log.append_text(message + "\n")

func _clear_box(box: Node) -> void:
	for child in box.get_children():
		child.queue_free()

func _make_button(caption: String) -> Button:
	var button := Button.new()
	button.text = caption
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.custom_minimum_size.y = 34
	button.add_theme_font_size_override("font_size", 11)
	button.add_theme_color_override("font_color", Color("cbd9e2"))
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color("202e38")
	normal.border_color = Color("344b5a")
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(3)
	button.add_theme_stylebox_override("normal", normal)
	var hover := normal.duplicate()
	hover.bg_color = Color("2b414e")
	button.add_theme_stylebox_override("hover", hover)
	var disabled := normal.duplicate()
	disabled.bg_color = Color("171e24")
	button.add_theme_stylebox_override("disabled", disabled)
	return button
