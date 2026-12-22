extends Control

const LevelModelScript = preload("res://abstract_level/model/level_model.gd")
const TextSessionScript = preload("res://abstract_level/simulation/text_session.gd")
const ConditionEvaluatorScript = preload("res://abstract_level/model/condition_evaluator.gd")
const ActionExecutorScript = preload("res://abstract_level/model/action_executor.gd")
const LevelValidatorScript = preload("res://abstract_level/validation/level_validator.gd")
const ActionCardScene = preload("res://workbench/action_card.tscn")

const FIXTURES := [
	{"label": "БАЗА · Клиника", "path": "res://tests/fixtures/sample_clinic.json"},
	{"label": "БАЗА · Клиника с необязательной веткой", "path": "res://tests/fixtures/optional_branch_sample.json"},
	{"label": "БАЗА · Миссия без локаций", "path": "res://tests/fixtures/mission_only_sample.json"},
	{"label": "ЭТАЛОН · System Shock 2 · Engineering Deck", "path": "res://tests/fixtures/system_shock_2_engineering.json"},
	{"label": "ЭТАЛОН · Prey · Break Out", "path": "res://tests/fixtures/prey_break_out.json"},
	{"label": "ЭТАЛОН · Alien: Isolation · San Cristobal", "path": "res://tests/fixtures/alien_isolation_san_cristobal.json"},
	{"label": "ЭТАЛОН · Silent Hill 3 · Church / Tarot Door", "path": "res://tests/fixtures/silent_hill_3_church_tarot.json"},
	{"label": "ЭТАЛОН · Skyrim · The Forsworn Conspiracy", "path": "res://tests/fixtures/skyrim_forsworn_conspiracy.json"},
	{"label": "SURVIVAL · RE1 Remake · Особняк", "path": "res://tests/fixtures/re1_remake_mansion.json"},
	{"label": "SURVIVAL · RE2 Remake · Полицейский участок", "path": "res://tests/fixtures/re2r_rpd.json"},
	{"label": "SURVIVAL · RE3 Nemesis · Часовая башня и госпиталь", "path": "res://tests/fixtures/re3_nemesis_clock_hospital.json"},
	{"label": "SURVIVAL · Dino Crisis · Исследовательский комплекс", "path": "res://tests/fixtures/dino_crisis_facility.json"},
	{"label": "SURVIVAL · Parasite Eve · Carnegie Hall", "path": "res://tests/fixtures/parasite_eve_day1.json"},
	{"label": "SURVIVAL · Parasite Eve II · Akropolis / Dryfield / Shelter", "path": "res://tests/fixtures/parasite_eve_2_route.json"},
	{"label": "SURVIVAL · Requiem · Care Center (Grace)", "path": "res://tests/fixtures/re9_grace_care_center.json"},
	{"label": "SURVIVAL · Requiem · Basement (Grace)", "path": "res://tests/fixtures/re9_grace_basement.json"}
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
var _selected_item_type := ""
var _demo_commands: Array = []
var _demo_routes: Array = []
var _route_picker: OptionButton
var _scenario_info: Label
var _history: Array[String] = []
var _history_cursor := 0
var _finished := false
var _goal_text := ""

func _ready() -> void:
	_build_interface()
	_start_session(0)

func _build_interface() -> void:
	# Вся постоянная структура интерфейса описана в quest_workbench.tscn.
	# Скрипт только получает ссылки и подключает сигналы; он не строит layout.
	%Title.text = "QUEST WORKBENCH · %d СЦЕНАРИЕВ" % FIXTURES.size()
	var inspector_tabs: TabContainer = %InspectorTabs
	inspector_tabs.set_tab_title(0, "Выбор")
	inspector_tabs.set_tab_title(1, "Состояние")
	inspector_tabs.set_tab_title(2, "Выживание")
	_fixture_picker = %FixturePicker
	_status_label = %StatusLabel
	_location_tree = %LocationTree
	_entity_inspector = %EntityInspector
	_world_state_view = %WorldStateView
	_survival_view = %SurvivalView
	_action_list = %ActionList
	_history_view = %HistoryView
	_command_line = %CommandLine
	_command_output = %CommandOutput
	_route_picker = %RoutePicker
	_scenario_info = %ScenarioInfo

	for fixture: Dictionary in FIXTURES:
		_fixture_picker.add_item(str(fixture["label"]))
	_fixture_picker.item_selected.connect(_start_session)
	%ResetButton.pressed.connect(_reset_session)
	%ValidateButton.pressed.connect(_validate_model)
	%ValidateAllButton.pressed.connect(_validate_all_fixtures)
	%RunDemoButton.pressed.connect(_run_demo)
	%SendButton.pressed.connect(_send_command)
	_location_tree.item_selected.connect(_on_tree_item_selected)
	_command_line.text_submitted.connect(_on_command_submitted)
	_command_line.gui_input.connect(_on_command_gui_input)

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
	_demo_commands = root_data.get("demo_commands", []) if typeof(root_data.get("demo_commands", [])) == TYPE_ARRAY else []
	_demo_routes = root_data.get("demo_routes", []) if typeof(root_data.get("demo_routes", [])) == TYPE_ARRAY else []
	if _demo_routes.is_empty() and not _demo_commands.is_empty():
		_demo_routes = [{"label": "Основной маршрут", "commands": _demo_commands}]
	_route_picker.clear()
	for route_value: Variant in _demo_routes:
		if typeof(route_value) == TYPE_DICTIONARY:
			_route_picker.add_item(str(route_value.get("label", "Маршрут %d" % (_route_picker.get_item_count() + 1))))
	if _route_picker.get_item_count() > 0:
		_route_picker.select(0)
	_route_picker.disabled = _route_picker.get_item_count() == 0
	_model = LevelModelScript.from_dictionary(root_data)
	_session = TextSessionScript.new(_model)
	_survival_model = _model.survival
	_finished = false
	_history.clear()
	_history_cursor = 0
	_selected_entity_id = ""
	_selected_item_type = ""
	_history_view.clear()
	_command_output.clear()
	_command_output.append_text("Загружен сценарий: %s\n" % _model.display_name)
	if _scenario_info != null:
		_scenario_info.text = "%s  |  %d локаций · %d сущностей · %d действий\n%s" % [str(_model.metadata.get("benchmark_game", "Базовый тест")), _model.locations.size(), _model.entities.size(), _model.actions.size(), str(_model.metadata.get("summary", ""))]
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
	var empty_label: Label = _action_list.get_node("EmptyActionsLabel")
	for child in _action_list.get_children():
		if child != empty_label:
			child.queue_free()
	if _model.actions.is_empty():
		empty_label.visible = true
		return
	empty_label.visible = false
	var ids: Array = _model.actions.keys()
	ids.sort()
	for action_id_value: Variant in ids:
		var action_id := str(action_id_value)
		var action: Dictionary = _model.get_action(action_id)
		var status := _action_status(action_id, action)
		var card := ActionCardScene.instantiate()
		_action_list.add_child(card)
		var name_label: Label = card.get_node("Column/ActionRow/ActionName")
		var run_button: Button = card.get_node("Column/ActionRow/ExecuteButton")
		var option_picker: OptionButton = card.get_node("Column/OptionPicker")
		var detail: Label = card.get_node("Column/DetailLabel")
		var meta: Label = card.get_node("Column/MetaLabel")
		name_label.text = str(action.get("name", action_id))
		var is_solve := str(action.get("verb", "")) == "solve"
		var options: Array = action.get("allowed_options", [])
		option_picker.clear()
		option_picker.visible = is_solve and not options.is_empty()
		for option_value: Variant in options:
			option_picker.add_item(str(option_value))
		run_button.text = "Решить" if is_solve else "Выполнить"
		run_button.disabled = not bool(status["ok"]) or _finished or (is_solve and options.is_empty())
		if is_solve and options.is_empty():
			run_button.text = "Нет вариантов"
		run_button.pressed.connect(_on_action_card_pressed.bind(action_id, option_picker))
		detail.text = "Доступно" if status["ok"] else str(status["reason"])
		detail.modulate = Color(0.55, 0.85, 0.62) if status["ok"] else Color(0.92, 0.62, 0.48)
		meta.text = "ID: %s · сегмент: %s" % [action_id, str(action.get("segment_id", "не задан"))]

func _on_action_card_pressed(action_id: String, option_picker: OptionButton) -> void:
	var option := ""
	if option_picker.visible and option_picker.get_item_count() > 0:
		option = option_picker.get_item_text(option_picker.selected)
	_on_action_pressed(action_id, option)

func _action_status(action_id: String, action: Dictionary) -> Dictionary:
	if bool(action.get("one_shot", true)) and bool(_session.state.completed_actions.get(action_id, false)):
		return {"ok": false, "reason": "Уже выполнено."}
	var required_location := str(action.get("location_id", ""))
	if not required_location.is_empty() and _session.state.current_location != required_location:
		return {"ok": false, "reason": "Требуется локация: %s." % _location_display(required_location)}
	if str(action.get("verb", "")) == "use":
		var required_item := str(action.get("item_id", ""))
		if required_item.is_empty() or not _session.state.has_item(required_item):
			return {"ok": false, "reason": "Нет предмета: %s." % _entity_display(required_item)}
	var condition := ConditionEvaluatorScript.evaluate(action.get("prerequisite", {}), _session.state, _model)
	if not bool(condition.get("ok", false)):
		return {"ok": false, "reason": "Условие не выполнено: %s" % _format_condition(action.get("prerequisite", {}))}
	return {"ok": true, "reason": ""}

func _refresh_inspector() -> void:
	if _selected_entity_id.is_empty():
		_entity_inspector.text = "Выберите элемент в дереве слева.\n\nЛокации показывают топологию переходов, сущности — предметы и механизмы, действия — условия и эффекты."
		return
	match _selected_item_type:
		"entity":
			var entity: Dictionary = _model.get_entity(_selected_entity_id)
			_entity_inspector.text = "СУЩНОСТЬ\n%s\n\nID: %s\nТип: %s\nЛокация: %s\nОписание: %s\nИзвестна игроку: %s\nСостояние: %s\n\nЦель: %s" % [str(entity.get("name", _selected_entity_id)), _selected_entity_id, str(entity.get("type", "?")), _location_display(str(entity.get("location_id", ""))), str(entity.get("description", "нет описания")), "да" if _session.state.is_entity_revealed(_selected_entity_id) else "нет", str(_session.state.entity_states.get(_selected_entity_id, "обычное")), "выполнена" if bool(_session.state.completed_tasks.get(_selected_entity_id, false)) else "не выполнена"]
		"action":
			var action: Dictionary = _model.get_action(_selected_entity_id)
			_entity_inspector.text = "ДЕЙСТВИЕ\n%s\n\nID: %s\nКоманда: %s\nЦель: %s\nПредмет: %s\nЛокация: %s\nСегмент: %s\n\nУсловия:\n%s\n\nЭффекты:\n%s" % [str(action.get("name", _selected_entity_id)), _selected_entity_id, str(action.get("verb", "")), _entity_display(str(action.get("target_id", ""))), _entity_display(str(action.get("item_id", ""))), _location_display(str(action.get("location_id", ""))), str(action.get("segment_id", "не задан")), _format_condition(action.get("prerequisite", {})), _format_effects(action.get("effects", []))]
		"location":
			var location: Dictionary = _model.get_location(_selected_entity_id)
			var connections: Array[String] = []
			for raw_connection: Variant in location.get("connections", []):
				var connection: Dictionary = raw_connection if typeof(raw_connection) == TYPE_DICTIONARY else {"to": str(raw_connection)}
				var destination := str(connection.get("to", ""))
				var gate_id := str(connection.get("gate_id", ""))
				connections.append("%s%s" % [_location_display(destination), " · закрыто: %s" % _entity_display(gate_id) if not gate_id.is_empty() and not _session.state.is_gate_open(gate_id) else ""])
			_entity_inspector.text = "ЛОКАЦИЯ\n%s\n\nID: %s\nОписание: %s\nПосещена: %s\n\nПереходы:\n%s" % [str(location.get("name", _selected_entity_id)), _selected_entity_id, str(location.get("description", "нет описания")), "да" if bool(_session.state.visited_locations.get(_selected_entity_id, false)) else "нет", "\n".join(PackedStringArray(connections))]
		_:
			_entity_inspector.text = "Элемент не найден в выбранной категории: %s" % _selected_entity_id

func _refresh_world_state() -> void:
	var state := _session.state
	_world_state_view.text = "СЕССИЯ\n%s\n\nЦЕЛЬ\n%s\n\nТЕКУЩАЯ ЛОКАЦИЯ\n%s\n\nИНВЕНТАРЬ\n%s\n\nРЕСУРСЫ\n%s\n\nФЛАГИ\n%s\n\nВЫПОЛНЕННЫЕ ЗАДАЧИ\n%s\n\nОТКРЫТЫЕ ЗАМКИ\n%s\n\nПОСЕЩЁННЫЕ ЛОКАЦИИ\n%s\n\nИЗВЕСТНЫЕ СУЩНОСТИ\n%s" % ["ЗАВЕРШЕНА" if _finished else "АКТИВНА", _goal_text, _location_display(state.current_location), _format_entity_counts(state.inventory), _format_plain_dictionary(state.resources), _format_plain_dictionary(state.flags), _format_entity_id_list(state.completed_tasks.keys()), _format_entity_id_list(state.opened_gates.keys()), _format_location_id_list(state.visited_locations.keys()), _format_entity_id_list(state.known_entities.keys())]

func _refresh_survival() -> void:
	if _survival_model == null:
		_survival_view.text = "В этом сценарии survival-слой не задан.\n\nКвестовая модель продолжает работать независимо от него."
		return
	var report := _survival_model.validate_structure(_model)
	_survival_view.text = "SURVIVAL-СЛОЙ\n\nУгрозы: %d\nРесурсы: %d\nЛечение: %d\nСтолкновения: %d\nТочки сохранения: %d\nРазмещения: %d\n\nСОСТАВ\n%s\n\nПроверка структуры: %s\n%s" % [_survival_model.threats.size(), _survival_model.resources.size(), _survival_model.healing.size(), _survival_model.encounters.size(), _survival_model.saves.size(), _survival_model.placements.size(), _format_survival_entries(), "ошибок нет" if report.is_empty() else "есть замечания", _format_issues(report)]

func _format_survival_entries() -> String:
	var lines: Array[String] = []
	for pair in [["Угрозы", _survival_model.threats], ["Ресурсы", _survival_model.resources], ["Лечение", _survival_model.healing], ["Столкновения", _survival_model.encounters], ["Сохранения", _survival_model.saves]]:
		for entry_value: Variant in pair[1]:
			if typeof(entry_value) != TYPE_DICTIONARY:
				continue
			var entry: Dictionary = entry_value
			var details: Array[String] = []
			if entry.has("pressure"):
				details.append("давление %s" % str(entry.get("pressure", 0)))
			if entry.has("amount"):
				details.append("количество %s" % str(entry.get("amount", 0)))
			var refs: Array[String] = []
			for ref_value: Variant in entry.get("quest_refs", []):
				refs.append(_entity_display(str(ref_value)))
			lines.append("%s: %s [%s]%s\n  Связано с квестом: %s" % [str(pair[0]), str(entry.get("name", entry.get("id", "?"))), str(entry.get("id", "?")), " · " + ", ".join(PackedStringArray(details)) if not details.is_empty() else "", ", ".join(PackedStringArray(refs)) if not refs.is_empty() else "нет связей"])
	return "\n".join(PackedStringArray(lines)) if not lines.is_empty() else "Нет записей."

func _on_tree_item_selected() -> void:
	var item := _location_tree.get_selected()
	if item == null:
		return
	var metadata: Variant = item.get_metadata(0)
	if typeof(metadata) != TYPE_DICTIONARY:
		return
	_selected_entity_id = str(metadata.get("id", ""))
	_selected_item_type = str(metadata.get("type", ""))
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
	var report: Dictionary = LevelValidatorScript.validate(_model, 50000)
	var issues: Array = report.get("issues", [])
	var reachability: Dictionary = report.get("reachability", {})
	var summary := "ВАЛИДАЦИЯ: %s\n" % ("ПРОЙДЕНА" if bool(report.get("valid", false)) else "ЕСТЬ ПРОБЛЕМЫ")
	summary += "Поиск достижимости: %s · состояний: %s\nОшибок: %s · предупреждений: %s\n\n" % [str(reachability.get("status", "не запущен")), str(reachability.get("explored_states", 0)), str(report.get("error_count", 0)), str(report.get("warning_count", 0))]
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

func _validate_all_fixtures() -> void:
	var lines: Array[String] = ["ПРОВЕРКА НАБОРА СЦЕНАРИЕВ", ""]
	var valid_count := 0
	var invalid_count := 0
	for fixture: Dictionary in FIXTURES:
		var path := str(fixture["path"])
		if not FileAccess.file_exists(path):
			lines.append("[ОШИБКА] %s · файл не найден" % str(fixture["label"]))
			invalid_count += 1
			continue
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if typeof(parsed) != TYPE_DICTIONARY:
			lines.append("[ОШИБКА] %s · некорректный JSON" % str(fixture["label"]))
			invalid_count += 1
			continue
		var root_data: Dictionary = parsed
		var model: LevelModel = LevelModelScript.from_dictionary(root_data)
		var report: Dictionary = LevelValidatorScript.validate(model, 50000)
		var routes: Array = root_data.get("demo_routes", []) if typeof(root_data.get("demo_routes", [])) == TYPE_ARRAY else []
		if routes.is_empty():
			var default_commands: Variant = root_data.get("demo_commands", [])
			if typeof(default_commands) == TYPE_ARRAY and not default_commands.is_empty():
				routes = [{"label": "Основной маршрут", "commands": default_commands}]
		var demo_ok := true
		var demo_error := ""
		var demo_route_count := 0
		for route_value: Variant in routes:
			if typeof(route_value) != TYPE_DICTIONARY:
				continue
			var route: Dictionary = route_value
			var route_commands: Variant = route.get("commands", [])
			if typeof(route_commands) != TYPE_ARRAY or route_commands.is_empty():
				continue
			demo_route_count += 1
			var test_session: TextSession = TextSessionScript.new(model)
			for command_value: Variant in route_commands:
				var command := str(command_value)
				var result: Dictionary = test_session.execute_command(command)
				if not bool(result.get("ok", false)):
					demo_ok = false
					demo_error = "%s / %s → %s" % [str(route.get("label", "Маршрут")), command, str(result.get("message", "команда отклонена"))]
					break
			if not demo_ok:
				break
			for goal_id: String in model.goal_entity_ids:
				if not bool(test_session.state.completed_tasks.get(goal_id, false)):
					demo_ok = false
					demo_error = "%s / цель не завершена: %s" % [str(route.get("label", "Маршрут")), _entity_name_for_model(model, goal_id)]
					break
			if not demo_ok:
				break
		var has_demo := demo_route_count > 0
		var ok := bool(report.get("valid", false)) and (demo_ok or not has_demo)
		var demo_status := ("OK × %d" % demo_route_count if demo_ok else "FAIL") if has_demo else "нет маршрута"
		if ok:
			valid_count += 1
		else:
			invalid_count += 1
		var reachability: Dictionary = report.get("reachability", {})
		lines.append("[%s] %s · локаций %d · сущностей %d · действий %d · достижимость %s · demo %s" % ["OK" if ok else "ПРОБЛЕМА", str(fixture["label"]), model.locations.size(), model.entities.size(), model.actions.size(), str(reachability.get("status", "?")), demo_status])
		if not ok:
			lines.append("  Ошибки валидатора: %d · предупреждения: %d" % [int(report.get("error_count", 0)), int(report.get("warning_count", 0))])
			if not demo_error.is_empty():
				lines.append("  Демо: " + demo_error)
			var issues: Array = report.get("issues", [])
			if not issues.is_empty():
				lines.append("  " + _format_issues(issues).replace("\n", "\n  "))
	lines.append("")
	lines.append("ИТОГ: успешно %d · проблем %d · всего %d" % [valid_count, invalid_count, FIXTURES.size()])
	_command_output.append_text("\n".join(PackedStringArray(lines)) + "\n")
	_record_event("Проверка набора: %d успешно, %d с проблемами" % [valid_count, invalid_count])

func _entity_name_for_model(model: LevelModel, entity_id: String) -> String:
	var entity: Dictionary = model.get_entity(entity_id)
	return str(entity.get("name", entity_id))

func _run_demo() -> void:
	if _session == null:
		return
	if _demo_routes.is_empty():
		_set_console("Для этого сценария пока не задан демонстрационный маршрут.")
		return
	var route_index := clampi(_route_picker.selected, 0, _demo_routes.size() - 1)
	var route_value: Variant = _demo_routes[route_index]
	if typeof(route_value) != TYPE_DICTIONARY:
		_set_console("Некорректная запись демонстрационного маршрута.")
		return
	var route: Dictionary = route_value
	var commands: Variant = route.get("commands", [])
	if typeof(commands) != TYPE_ARRAY or commands.is_empty():
		_set_console("У выбранного маршрута нет команд.")
		return
	_reset_session()
	if route_index < _route_picker.get_item_count():
		_route_picker.select(route_index)
	_record_event("Запущен маршрут: %s" % str(route.get("label", "Демо")))
	for command_value: Variant in commands:
		if _finished:
			break
		var command := str(command_value)
		var result: Dictionary = _session.execute_command(command)
		_record_command(command, result)
		if not bool(result.get("ok", false)):
			break
	_refresh_all()

func _entity_display(entity_id: String) -> String:
	if entity_id.is_empty():
		return "—"
	var entity := _model.get_entity(entity_id)
	return "%s [%s]" % [str(entity.get("name", entity_id)), entity_id] if not entity.is_empty() else entity_id

func _location_display(location_id: String) -> String:
	if location_id.is_empty():
		return "любая"
	var location := _model.get_location(location_id)
	return "%s [%s]" % [str(location.get("name", location_id)), location_id] if not location.is_empty() else location_id

func _format_entity_id_list(ids: Array) -> String:
	var values: Array[String] = []
	for value: Variant in ids:
		values.append(_entity_display(str(value)))
	return "\n".join(PackedStringArray(values)) if not values.is_empty() else "—"

func _format_location_id_list(ids: Array) -> String:
	var values: Array[String] = []
	for value: Variant in ids:
		values.append(_location_display(str(value)))
	return "\n".join(PackedStringArray(values)) if not values.is_empty() else "—"

func _format_entity_counts(values: Dictionary) -> String:
	var lines: Array[String] = []
	for key: Variant in values.keys():
		lines.append("%s × %s" % [_entity_display(str(key)), str(values[key])])
	return "\n".join(PackedStringArray(lines)) if not lines.is_empty() else "пусто"

func _format_plain_dictionary(values: Dictionary) -> String:
	var lines: Array[String] = []
	for key: Variant in values.keys():
		lines.append("%s: %s" % [str(key), str(values[key])])
	return "\n".join(PackedStringArray(lines)) if not lines.is_empty() else "—"

func _format_condition(value: Variant, depth: int = 0) -> String:
	if typeof(value) != TYPE_DICTIONARY or value.is_empty():
		return "нет"
	var expression: Dictionary = value
	var op := str(expression.get("op", ""))
	var indent := ""
	for _depth in range(depth):
		indent += "  "
	match op:
		"ALL", "ANY":
			var title := "Все условия одновременно" if op == "ALL" else "Любое из условий"
			var parts: Array[String] = []
			for child: Variant in expression.get("children", []):
				parts.append(indent + "• " + _format_condition(child, depth + 1))
			return title + ":\n" + "\n".join(PackedStringArray(parts))
		"NOT":
			return "Не: " + _format_condition(expression.get("child", {}), depth + 1)
		"HAS_ITEM":
			return "Есть предмет: %s" % _entity_display(str(expression.get("item_id", "")))
		"FLAG":
			return "Флаг «%s» = %s" % [str(expression.get("flag_id", "")), str(expression.get("equals", true))]
		"ENTITY_REVEALED":
			return "Обнаружена сущность: %s" % _entity_display(str(expression.get("entity_id", "")))
		"TASK_COMPLETED":
			return "Завершена задача: %s" % _entity_display(str(expression.get("task_id", "")))
		"GATE_OPEN":
			return "Открыт замок: %s" % _entity_display(str(expression.get("gate_id", "")))
		"AT_LOCATION":
			return "Игрок находится в: %s" % _location_display(str(expression.get("location_id", "")))
		"RESOURCE_AT_LEAST":
			return "Ресурс «%s» не меньше %s" % [str(expression.get("resource_id", "")), str(expression.get("amount", 0))]
		"CHOICE":
			return "Выбран вариант «%s» = %s" % [str(expression.get("choice_id", "")), str(expression.get("value", ""))]
		"ACTION_COMPLETED":
			return "Выполнено действие: %s" % str(expression.get("action_id", ""))
		_:
			return "Неизвестное условие: %s" % op

func _format_effects(value: Variant) -> String:
	if typeof(value) != TYPE_ARRAY or value.is_empty():
		return "нет"
	var lines: Array[String] = []
	for effect_value: Variant in value:
		if typeof(effect_value) != TYPE_DICTIONARY:
			continue
		var effect: Dictionary = effect_value
		var op := str(effect.get("op", ""))
		var target := str(effect.get("item_id", effect.get("gate_id", effect.get("task_id", effect.get("entity_id", effect.get("event_id", ""))))))
		var label := ""
		match op:
			"REVEAL_ENTITY": label = "Раскрыть сущность"
			"ADD_ITEM": label = "Добавить предмет"
			"REMOVE_ITEM": label = "Изъять предмет"
			"ADD_RESOURCE": label = "Добавить ресурс"
			"REMOVE_RESOURCE": label = "Потратить ресурс"
			"SET_FLAG":
				label = "Установить флаг «%s» = %s" % [str(effect.get("flag_id", "")), str(effect.get("value", true))]
			"COMPLETE_TASK": label = "Завершить задачу"
			"OPEN_GATE": label = "Открыть замок"
			"SET_CHOICE": label = "Зафиксировать выбор «%s»" % str(effect.get("choice_id", ""))
			"SET_ENTITY_STATE": label = "Изменить состояние сущности"
			"TRIGGER_EVENT": label = "Вызвать событие"
			_: label = op
		if op in ["ADD_RESOURCE", "REMOVE_RESOURCE"]:
			lines.append("%s: %s × %s" % [label, str(effect.get("resource_id", "")), str(effect.get("amount", 0))])
		elif not target.is_empty():
			lines.append("%s: %s" % [label, _entity_display(target)])
		else:
			lines.append(label)
	return "\n".join(PackedStringArray(lines)) if not lines.is_empty() else "нет"
