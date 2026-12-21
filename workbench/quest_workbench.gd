extends Control

const LevelModelScript = preload("res://abstract_level/model/level_model.gd")
const TextSessionScript = preload("res://abstract_level/simulation/text_session.gd")
const ConditionEvaluatorScript = preload("res://abstract_level/model/condition_evaluator.gd")
const ActionExecutorScript = preload("res://abstract_level/model/action_executor.gd")
const LevelValidatorScript = preload("res://abstract_level/validation/level_validator.gd")

const FIXTURES := [
	{"label": "Клиника · базовый сценарий", "path": "res://tests/fixtures/sample_clinic.json"},
	{"label": "Клиника · необязательная ветка", "path": "res://tests/fixtures/optional_branch_sample.json"},
	{"label": "Миссия · без локаций", "path": "res://tests/fixtures/mission_only_sample.json"}
]

var _model: LevelModel
var _session: TextSession
var _survival_model: SurvivalModel
var _fixture_picker: OptionButton
var _status_label: Label
var _location_tree: Tree
var _entity_inspector: RichTextLabel
var _world_state_view: RichTextLabel
var _survival_view: RichTextLabel
var _action_list: VBoxContainer
var _history_view: RichTextLabel
var _command_line: LineEdit
var _command_output: RichTextLabel
var _selected_entity_id := ""
var _history: Array[String] = []
var _history_cursor := 0
var _finished := false
var _goal_text := ""

func _ready() -> void:
	_build_interface()
	_start_session(0)

func _build_interface() -> void:
	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 8)
	root.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	add_child(root)

	var margins := MarginContainer.new()
	margins.add_theme_constant_override("margin_left", 14)
	margins.add_theme_constant_override("margin_right", 14)
	margins.add_theme_constant_override("margin_top", 12)
	margins.add_theme_constant_override("margin_bottom", 12)
	margins.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(margins)

	var content := VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 8)
	margins.add_child(content)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	content.add_child(header)

	var title := Label.new()
	title.text = "QUEST WORKBENCH"
	title.add_theme_font_size_override("font_size", 24)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)

	_status_label = Label.new()
	_status_label.text = "СЕССИЯ НЕ ЗАПУЩЕНА"
	_status_label.add_theme_font_size_override("font_size", 14)
	header.add_child(_status_label)

	var toolbar := HBoxContainer.new()
	toolbar.add_theme_constant_override("separation", 8)
	content.add_child(toolbar)

	_fixture_picker = OptionButton.new()
	_fixture_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for fixture: Dictionary in FIXTURES:
		_fixture_picker.add_item(str(fixture["label"]))
	_fixture_picker.item_selected.connect(_start_session)
	toolbar.add_child(_fixture_picker)

	var reset_button := Button.new()
	reset_button.text = "Новая сессия"
	reset_button.pressed.connect(_reset_session)
	toolbar.add_child(reset_button)

	var validate_button := Button.new()
	validate_button.text = "Проверить модель"
	validate_button.pressed.connect(_validate_model)
	toolbar.add_child(validate_button)

	var run_demo_button := Button.new()
	run_demo_button.text = "Демо-прохождение"
	run_demo_button.pressed.connect(_run_demo)
	toolbar.add_child(run_demo_button)

	var split := HSplitContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.split_offset = 290
	content.add_child(split)

	var left_panel := PanelContainer.new()
	left_panel.custom_minimum_size = Vector2(220, 0)
	split.add_child(left_panel)
	var left_column := VBoxContainer.new()
	left_column.add_theme_constant_override("separation", 6)
	left_panel.add_child(left_column)
	left_column.add_child(_section_label("СТРУКТУРА УРОВНЯ"))
	_location_tree = Tree.new()
	_location_tree.hide_root = true
	_location_tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_location_tree.item_selected.connect(_on_tree_item_selected)
	left_column.add_child(_location_tree)

	var center_panel := PanelContainer.new()
	center_panel.custom_minimum_size = Vector2(330, 0)
	split.add_child(center_panel)
	var center_column := VBoxContainer.new()
	center_column.add_theme_constant_override("separation", 6)
	center_panel.add_child(center_column)
	center_column.add_child(_section_label("ДЕЙСТВИЯ И УСЛОВИЯ"))
	var action_scroll := ScrollContainer.new()
	action_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	action_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center_column.add_child(action_scroll)
	_action_list = VBoxContainer.new()
	_action_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_action_list.add_theme_constant_override("separation", 6)
	action_scroll.add_child(_action_list)

	var right_panel := PanelContainer.new()
	right_panel.custom_minimum_size = Vector2(310, 0)
	split.add_child(right_panel)
	var right_column := VBoxContainer.new()
	right_column.add_theme_constant_override("separation", 6)
	right_panel.add_child(right_column)
	right_column.add_child(_section_label("ИНСПЕКТОР"))
	var inspector_tabs := TabContainer.new()
	inspector_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_column.add_child(inspector_tabs)

	_entity_inspector = _make_text_view()
	inspector_tabs.add_child(_wrap_tab(_entity_inspector, "Выбор"))
	_world_state_view = _make_text_view()
	inspector_tabs.add_child(_wrap_tab(_world_state_view, "Состояние"))
	_survival_view = _make_text_view()
	inspector_tabs.add_child(_wrap_tab(_survival_view, "Survival"))

	var bottom_split := VSplitContainer.new()
	bottom_split.custom_minimum_size = Vector2(0, 245)
	bottom_split.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_child(bottom_split)

	var history_panel := PanelContainer.new()
	bottom_split.add_child(history_panel)
	var history_column := VBoxContainer.new()
	history_column.add_theme_constant_override("separation", 4)
	history_panel.add_child(history_column)
	history_column.add_child(_section_label("ЖУРНАЛ ПРОХОЖДЕНИЯ"))
	_history_view = _make_text_view()
	_history_view.custom_minimum_size = Vector2(0, 105)
	history_column.add_child(_history_view)

	var console_panel := PanelContainer.new()
	bottom_split.add_child(console_panel)
	var console_column := VBoxContainer.new()
	console_column.add_theme_constant_override("separation", 4)
	console_panel.add_child(console_column)
	console_column.add_child(_section_label("КОМАНДНАЯ СТРОКА"))
	var command_row := HBoxContainer.new()
	command_row.add_theme_constant_override("separation", 6)
	console_column.add_child(command_row)
	_command_line = LineEdit.new()
	_command_line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_command_line.placeholder_text = "помощь · осмотреться · перейти <локация> · взять <предмет> · состояние"
	_command_line.text_submitted.connect(_on_command_submitted)
	_command_line.gui_input.connect(_on_command_gui_input)
	command_row.add_child(_command_line)
	var send_button := Button.new()
	send_button.text = "Выполнить"
	send_button.pressed.connect(_send_command)
	command_row.add_child(send_button)
	_command_output = _make_text_view()
	_command_output.custom_minimum_size = Vector2(0, 52)
	console_column.add_child(_command_output)

func _section_label(value: String) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size", 13)
	label.modulate = Color(0.65, 0.78, 0.9)
	return label

func _make_text_view() -> RichTextLabel:
	var view := RichTextLabel.new()
	view.bbcode_enabled = false
	view.selection_enabled = true
	view.scroll_following = true
	view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	view.add_theme_font_size_override("normal_font_size", 13)
	return view

func _wrap_tab(view: Control, tab_name: String) -> Control:
	var scroll := ScrollContainer.new()
	scroll.name = tab_name
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(view)
	return scroll

func _start_session(index: int) -> void:
	if _fixture_picker == null:
		return
	var safe_index := clampi(index, 0, FIXTURES.size() - 1)
	var fixture_path := str(FIXTURES[safe_index]["path"])
	if not FileAccess.file_exists(fixture_path):
		_set_console("Не найден файл сценария: %s" % fixture_path)
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(fixture_path))
	if typeof(parsed) != TYPE_DICTIONARY:
		_set_console("Не удалось прочитать JSON сценария: %s" % fixture_path)
		return
	var root_data: Dictionary = parsed
	_model = LevelModelScript.from_dictionary(root_data)
	_session = TextSessionScript.new(_model)
	_survival_model = _model.survival
	_finished = false
	_history.clear()
	_history_cursor = 0
	_selected_entity_id = ""
	_history_view.clear()
	_command_output.clear()
	_command_output.append_text("Загружен сценарий: %s\n" % _model.display_name)
	_record_event("Новая сессия: %s" % _model.display_name)
	_refresh_all()

func _reset_session() -> void:
	_start_session(_fixture_picker.selected)

func _refresh_all() -> void:
	if _model == null or _session == null:
		return
	_refresh_status()
	_refresh_tree()
	_refresh_actions()
	_refresh_inspector()
	_refresh_world_state()
	_refresh_survival()

func _refresh_status() -> void:
	_finished = _is_goal_complete()
	if _finished:
		_status_label.text = "СЕССИЯ ЗАВЕРШЕНА · ЦЕЛЬ ДОСТИГНУТА"
		_status_label.modulate = Color(0.45, 0.9, 0.58)
	else:
		_status_label.text = "СЕССИЯ АКТИВНА · %s" % _model.level_id
		_status_label.modulate = Color(0.9, 0.78, 0.42)
	_goal_text = _describe_goals()

func _is_goal_complete() -> bool:
	if _model.goal_entity_ids.is_empty():
		return false
	var completed_count := 0
	for goal_id: String in _model.goal_entity_ids:
		if bool(_session.state.completed_tasks.get(goal_id, false)):
			completed_count += 1
	if _model.goal_mode == "ANY":
		return completed_count > 0
	return completed_count == _model.goal_entity_ids.size()

func _describe_goals() -> String:
	var names: Array[String] = []
	for goal_id: String in _model.goal_entity_ids:
		var entity := _model.get_entity(goal_id)
		names.append("%s [%s]" % [str(entity.get("name", goal_id)), goal_id])
	return ", ".join(PackedStringArray(names))

func _refresh_tree() -> void:
	_location_tree.clear()
	var root := _location_tree.create_item()
	var locations_item := _location_tree.create_item(root)
	locations_item.set_text(0, "Локации (%d)" % _model.locations.size())
	locations_item.set_selectable(0, false)
	for location_id: String in _model.locations.keys():
		var location: Dictionary = _model.locations[location_id]
		var item := _location_tree.create_item(locations_item)
		var visited := bool(_session.state.visited_locations.get(location_id, false))
		item.set_text(0, "%s%s" % ["● " if visited else "○ ", str(location.get("name", location_id))])
		item.set_metadata(0, {"type": "location", "id": location_id})
	var entities_item := _location_tree.create_item(root)
	entities_item.set_text(0, "Сущности (%d)" % _model.entities.size())
	entities_item.set_selectable(0, false)
	for entity_id: String in _model.entities.keys():
		var entity: Dictionary = _model.entities[entity_id]
		var entity_item := _location_tree.create_item(entities_item)
		var known := _session.state.is_entity_revealed(entity_id)
		var completed := bool(_session.state.completed_tasks.get(entity_id, false))
		var prefix := "✓ " if completed else ("◉ " if known else "· ")
		entity_item.set_text(0, "%s%s" % [prefix, str(entity.get("name", entity_id))])
		entity_item.set_metadata(0, {"type": "entity", "id": entity_id})
	var actions_item := _location_tree.create_item(root)
	actions_item.set_text(0, "Действия (%d)" % _model.actions.size())
	actions_item.set_selectable(0, false)
	for action_id: String in _model.actions.keys():
		var action: Dictionary = _model.actions[action_id]
		var action_item := _location_tree.create_item(actions_item)
		var done := bool(_session.state.completed_actions.get(action_id, false))
		action_item.set_text(0, "%s%s" % ["✓ " if done else "› ", str(action.get("name", action_id))])
		action_item.set_metadata(0, {"type": "action", "id": action_id})
	locations_item.collapsed = false
	entities_item.collapsed = true
	actions_item.collapsed = true

func _refresh_actions() -> void:
	for child in _action_list.get_children():
		child.queue_free()
	if _model.actions.is_empty():
		_action_list.add_child(_section_label("В модели нет действий."))
		return
	var ids: Array = _model.actions.keys()
	ids.sort()
	for action_id_value: Variant in ids:
		var action_id := str(action_id_value)
		var action: Dictionary = _model.get_action(action_id)
		var status := _action_status(action_id, action)
		var card := PanelContainer.new()
		_action_list.add_child(card)
		var column := VBoxContainer.new()
		column.add_theme_constant_override("separation", 3)
		card.add_child(column)
		var row := HBoxContainer.new()
		column.add_child(row)
		var name_label := Label.new()
		name_label.text = str(action.get("name", action_id))
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(name_label)
		var run_button := Button.new()
		var is_solve := str(action.get("verb", "")) == "solve"
		var options: Array = action.get("allowed_options", [])
		run_button.text = "Выполнить" if status["ok"] else "Недоступно"
		run_button.disabled = not bool(status["ok"]) or _finished or (is_solve and not options.is_empty())
		run_button.pressed.connect(_on_action_pressed.bind(action_id, ""))
		row.add_child(run_button)
		if is_solve:
			for option_value: Variant in options:
				var option := str(option_value)
				var option_button := Button.new()
				option_button.text = "Решить: %s" % option
				option_button.disabled = not bool(status["ok"]) or _finished
				option_button.pressed.connect(_on_action_pressed.bind(action_id, option))
				column.add_child(option_button)
		var detail := Label.new()
		detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		detail.text = "Доступно" if status["ok"] else str(status["reason"])
		detail.modulate = Color(0.55, 0.85, 0.62) if status["ok"] else Color(0.92, 0.62, 0.48)
		column.add_child(detail)
		var meta := Label.new()
		meta.text = "ID: %s · сегмент: %s" % [action_id, str(action.get("segment_id", "не задан"))]
		meta.modulate = Color(0.62, 0.66, 0.72)
		meta.add_theme_font_size_override("font_size", 11)
		column.add_child(meta)

func _action_status(action_id: String, action: Dictionary) -> Dictionary:
	if bool(action.get("one_shot", true)) and bool(_session.state.completed_actions.get(action_id, false)):
		return {"ok": false, "reason": "Уже выполнено."}
	var required_location := str(action.get("location_id", ""))
	if not required_location.is_empty() and _session.state.current_location != required_location:
		return {"ok": false, "reason": "Требуется локация: %s." % required_location}
	if str(action.get("verb", "")) == "use":
		var required_item := str(action.get("item_id", ""))
		if required_item.is_empty() or not _session.state.has_item(required_item):
			return {"ok": false, "reason": "Нет предмета: %s." % required_item}
	var condition := ConditionEvaluatorScript.evaluate(action.get("prerequisite", {}), _session.state, _model)
	if not bool(condition.get("ok", false)):
		return {"ok": false, "reason": str(condition.get("reason", "Предварительные условия не выполнены."))}
	return {"ok": true, "reason": ""}

func _refresh_inspector() -> void:
	if _selected_entity_id.is_empty():
		_entity_inspector.text = "Выберите локацию, сущность или действие в дереве слева.\n\nЗдесь отображаются описание, тип, расположение и связанные условия/эффекты."
		return
	if _model.entities.has(_selected_entity_id):
		var entity: Dictionary = _model.get_entity(_selected_entity_id)
		_entity_inspector.text = "СУЩНОСТЬ\n%s\n\nID: %s\nТип: %s\nЛокация: %s\nОписание: %s\nИзвестна игроку: %s\nСостояние: %s\n\nЦель: %s" % [str(entity.get("name", _selected_entity_id)), _selected_entity_id, str(entity.get("type", "?")), str(entity.get("location_id", "глобальная")), str(entity.get("description", "нет описания")), "да" if _session.state.is_entity_revealed(_selected_entity_id) else "нет", str(_session.state.entity_states.get(_selected_entity_id, "обычное")), "выполнена" if bool(_session.state.completed_tasks.get(_selected_entity_id, false)) else "не выполнена"]
	elif _model.actions.has(_selected_entity_id):
		var action: Dictionary = _model.get_action(_selected_entity_id)
		_entity_inspector.text = "ДЕЙСТВИЕ\n%s\n\nID: %s\nКоманда: %s\nЦель: %s\nПредмет: %s\nЛокация: %s\nСегмент: %s\n\nУсловия:\n%s\n\nЭффекты:\n%s" % [str(action.get("name", _selected_entity_id)), _selected_entity_id, str(action.get("verb", "")), str(action.get("target_id", "")), str(action.get("item_id", "")), str(action.get("location_id", "любая")), str(action.get("segment_id", "не задан")), JSON.stringify(action.get("prerequisite", {}), "  "), JSON.stringify(action.get("effects", []), "  ")]
	else:
		var location: Dictionary = _model.get_location(_selected_entity_id)
		_entity_inspector.text = "ЛОКАЦИЯ\n%s\n\nID: %s\nОписание: %s\nПосещена: %s\nСвязи:\n%s" % [str(location.get("name", _selected_entity_id)), _selected_entity_id, str(location.get("description", "нет описания")), "да" if bool(_session.state.visited_locations.get(_selected_entity_id, false)) else "нет", JSON.stringify(location.get("connections", []), "  ")]

func _refresh_world_state() -> void:
	var state := _session.state
	_world_state_view.text = "СЕССИЯ\n%s\n\nЦЕЛЬ\n%s\n\nТЕКУЩАЯ ЛОКАЦИЯ\n%s\n\nИНВЕНТАРЬ\n%s\n\nРЕСУРСЫ\n%s\n\nФЛАГИ\n%s\n\nВЫПОЛНЕННЫЕ ЗАДАЧИ\n%s\n\nОТКРЫТЫЕ ЗАМКИ\n%s\n\nПОСЕЩЁННЫЕ ЛОКАЦИИ\n%s\n\nИЗВЕСТНЫЕ СУЩНОСТИ\n%s" % ["ЗАВЕРШЕНА" if _finished else "АКТИВНА", _goal_text, state.current_location if not state.current_location.is_empty() else "нет", JSON.stringify(state.inventory), JSON.stringify(state.resources), JSON.stringify(state.flags), JSON.stringify(state.completed_tasks), JSON.stringify(state.opened_gates), JSON.stringify(state.visited_locations.keys()), JSON.stringify(state.known_entities.keys())]

func _refresh_survival() -> void:
	if _survival_model == null:
		_survival_view.text = "В этом сценарии survival-слой не задан.\n\nКвестовый Workbench продолжает работать независимо от него."
		return
	var report := _survival_model.validate_structure(_model)
	_survival_view.text = "SURVIVAL MODEL\n\nУгрозы: %d\nРесурсы: %d\nЛечение: %d\nСтолкновения: %d\nСохранения: %d\nРазмещения: %d\n\nПроверка структуры: %s\n%s" % [_survival_model.threats.size(), _survival_model.resources.size(), _survival_model.healing.size(), _survival_model.encounters.size(), _survival_model.saves.size(), _survival_model.placements.size(), "ошибок нет" if report.is_empty() else "есть замечания", _format_issues(report)]

func _on_tree_item_selected() -> void:
	var item := _location_tree.get_selected()
	if item == null:
		return
	var metadata: Variant = item.get_metadata(0)
	if typeof(metadata) != TYPE_DICTIONARY:
		return
	_selected_entity_id = str(metadata.get("id", ""))
	_refresh_inspector()

func _on_action_pressed(action_id: String, option: String = "") -> void:
	if _session == null or _finished:
		return
	var result: Dictionary
	if not option.is_empty():
		result = ActionExecutorScript.execute(action_id, _model, _session.state, {"option": option})
	else:
		result = _session.execute_command("действие %s" % action_id)
	_record_command("действие %s%s" % [action_id, " · вариант: %s" % option if not option.is_empty() else ""], result)
	_refresh_all()

func _on_command_submitted(_value: String) -> void:
	_send_command()

func _send_command() -> void:
	if _session == null:
		return
	var command := _command_line.text.strip_edges()
	if command.is_empty():
		return
	_command_line.clear()
	if _finished:
		_set_console("Цель уже достигнута. Сессия завершена. Создайте новую сессию, чтобы начать заново.")
		return
	var result: Dictionary = _session.execute_command(command)
	_record_command(command, result)
	_refresh_all()

func _record_command(command: String, result: Dictionary) -> void:
	var ok := bool(result.get("ok", false))
	var line := "> %s\n%s: %s" % [command, "ВЫПОЛНЕНО" if ok else "ОТКЛОНЕНО", str(result.get("message", "Нет сообщения."))]
	_history.append(line)
	_history_cursor = _history.size()
	_history_view.append_text(line + "\n\n")
	_command_output.append_text(("✓ " if ok else "× ") + str(result.get("message", "")) + "\n")
	if _is_goal_complete() and not _finished:
		_history_view.append_text("\n=== СЕССИЯ ЗАВЕРШЕНА: ЦЕЛЬ ДОСТИГНУТА ===\n")
		_command_output.append_text("СЕССИЯ ЗАВЕРШЕНА: цель достигнута.\n")
		_finished = true

func _record_event(value: String) -> void:
	_history_view.append_text("• " + value + "\n")

func _set_console(value: String) -> void:
	_command_output.append_text(value + "\n")

func _on_command_gui_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed:
		return
	if event.keycode == KEY_UP:
		if _history.is_empty():
			return
		_history_cursor = maxi(0, _history_cursor - 1)
		_command_line.text = _history[_history_cursor].get_slice("\n", 0).trim_prefix("> ")
		_command_line.caret_column = _command_line.text.length()
	elif event.keycode == KEY_DOWN:
		_history_cursor = mini(_history.size(), _history_cursor + 1)
		_command_line.text = "" if _history_cursor >= _history.size() else _history[_history_cursor].get_slice("\n", 0).trim_prefix("> ")
		_command_line.caret_column = _command_line.text.length()

func _validate_model() -> void:
	if _model == null:
		return
	var report: Dictionary = LevelValidatorScript.validate(_model)
	var issues: Array = report.get("issues", [])
	var summary := "ВАЛИДАЦИЯ: %s\n" % ("ПРОЙДЕНА" if bool(report.get("valid", false)) else "ЕСТЬ ПРОБЛЕМЫ")
	summary += _format_issues(issues)
	if _survival_model != null:
		var survival_issues: Array = _survival_model.validate_structure(_model)
		summary += "\nSURVIVAL:\n" + _format_issues(survival_issues)
	_command_output.append_text(summary + "\n")
	_record_event("Проверка модели: %s" % ("успешно" if bool(report.get("valid", false)) else "обнаружены замечания"))

func _format_issues(issues: Array) -> String:
	if issues.is_empty():
		return "Замечаний нет."
	var lines: Array[String] = []
	for issue_value: Variant in issues:
		if typeof(issue_value) != TYPE_DICTIONARY:
			continue
		var issue: Dictionary = issue_value
		lines.append("[%s] %s: %s" % [str(issue.get("severity", "INFO")), str(issue.get("code", "ISSUE")), str(issue.get("message", ""))])
	return "\n".join(PackedStringArray(lines))

func _run_demo() -> void:
	if _session == null:
		return
	if _fixture_picker.selected != 0:
		_set_console("Демо-маршрут подготовлен только для базовой клиники. Выберите первый сценарий.")
		return
	_reset_session()
	var commands := ["перейти archive", "перейти records_office", "взять staff_card", "перейти reception", "перейти generator_room", "взять fuse", "использовать fuse на power_panel", "перейти reception", "использовать staff_card на archive_gate", "перейти archive", "взять case_file"]
	for command_index in range(commands.size()):
		if _finished:
			break
		var command := str(commands[command_index])
		var result: Dictionary = _session.execute_command(command)
		_record_command(command, result)
		if not bool(result.get("ok", false)) and command_index != 0:
			break
	_refresh_all()
