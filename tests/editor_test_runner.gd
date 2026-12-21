extends Control

const LevelModelScript = preload("res://abstract_level/model/level_model.gd")
const WorldStateScript = preload("res://abstract_level/model/world_state.gd")
const ConditionEvaluatorScript = preload("res://abstract_level/model/condition_evaluator.gd")
const ActionExecutorScript = preload("res://abstract_level/model/action_executor.gd")
const LevelValidatorScript = preload("res://abstract_level/validation/level_validator.gd")
const ReachabilitySolverScript = preload("res://abstract_level/analysis/reachability_solver.gd")
const TextSessionScript = preload("res://abstract_level/simulation/text_session.gd")

const MISSION_FIXTURE := "res://tests/fixtures/mission_only_sample.json"
const SPATIAL_FIXTURE := "res://tests/fixtures/sample_clinic.json"

var _output: RichTextLabel
var _command_line: LineEdit
var _fixture_picker: OptionButton
var _active_model: LevelModel
var _session: TextSession

func _ready() -> void:
	_build_interface()
	_start_session()
	_append_line("Готово. Запустите проверки или вводите команды в поле ниже.")

func _build_interface() -> void:
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_top", 14)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_bottom", 14)
	add_child(margin)

	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 10)
	layout.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	layout.size_flags_vertical = Control.SIZE_EXPAND_FILL
	margin.add_child(layout)

	var heading := Label.new()
	heading.text = "Генератор абстрактных уровней | Тестовая среда"
	heading.add_theme_font_size_override("font_size", 22)
	layout.add_child(heading)

	var description := Label.new()
	description.text = "Только абстрактная игровая логика. Геометрия, меши, физика и навигация не создаются."
	description.modulate = Color(0.72, 0.76, 0.82)
	layout.add_child(description)

	var toolbar := HBoxContainer.new()
	toolbar.add_theme_constant_override("separation", 8)
	layout.add_child(toolbar)

	var run_tests_button := Button.new()
	run_tests_button.text = "Запустить проверки ядра"
	run_tests_button.pressed.connect(_run_tests)
	toolbar.add_child(run_tests_button)

	var new_session_button := Button.new()
	new_session_button.text = "Новая сессия"
	new_session_button.pressed.connect(_start_session)
	toolbar.add_child(new_session_button)

	var demo_button := Button.new()
	demo_button.text = "Пройти пример"
	demo_button.pressed.connect(_run_sample_route)
	toolbar.add_child(demo_button)

	_fixture_picker = OptionButton.new()
	_fixture_picker.add_item("Только миссия (без локаций)", 0)
	_fixture_picker.add_item("Клиника с абстрактными локациями", 1)
	_fixture_picker.select(0)
	_fixture_picker.item_selected.connect(_on_fixture_selected)
	toolbar.add_child(_fixture_picker)

	var clear_button := Button.new()
	clear_button.text = "Очистить вывод"
	clear_button.pressed.connect(_clear_output)
	toolbar.add_child(clear_button)

	_output = RichTextLabel.new()
	_output.bbcode_enabled = false
	_output.selection_enabled = true
	_output.scroll_following = true
	_output.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_output.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_output.custom_minimum_size = Vector2(0, 420)
	_output.add_theme_font_size_override("normal_font_size", 14)
	layout.add_child(_output)

	var command_row := HBoxContainer.new()
	command_row.add_theme_constant_override("separation", 8)
	layout.add_child(command_row)

	_command_line = LineEdit.new()
	_command_line.placeholder_text = "Команды: помощь, осмотреться, осмотреть archive_gate, перейти records_office, взять staff_card, использовать fuse на power_panel, зацепки, инвентарь, состояние"
	_command_line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_command_line.text_submitted.connect(_on_command_submitted)
	command_row.add_child(_command_line)

	var send_button := Button.new()
	send_button.text = "Отправить"
	send_button.pressed.connect(_send_command)
	command_row.add_child(send_button)

func _on_fixture_selected(_index: int) -> void:
	_start_session()

func _fixture_path() -> String:
	if _fixture_picker != null and _fixture_picker.selected == 1:
		return SPATIAL_FIXTURE
	return MISSION_FIXTURE

func _start_session() -> void:
	var fixture_path := _fixture_path()
	var model := _load_model(fixture_path)
	if model == null:
		_append_line("[ОШИБКА] Не удалось загрузить тестовый сценарий: %s" % fixture_path)
		return
	_active_model = model
	_session = TextSessionScript.new(_active_model)
	_append_line("")
	_append_line("=== НОВАЯ СЕССИЯ: %s ===" % _active_model.display_name)
	_append_result("осмотреться", _session.execute_command("осмотреться"))

func _on_command_submitted(_text: String) -> void:
	_send_command()

func _send_command() -> void:
	if _session == null:
		_append_line("[ОШИБКА] Сначала начните новую сессию.")
		return
	var command := _command_line.text.strip_edges()
	if command.is_empty():
		return
	_command_line.clear()
	_append_result(command, _session.execute_command(command))

func _run_sample_route() -> void:
	_start_session()
	if _session == null:
		return

	var commands: Array[String]
	if _active_model.is_spatialized():
		commands = [
			"перейти archive",
			"перейти records_office",
			"взять staff_card",
			"перейти reception",
			"перейти generator_room",
			"взять fuse",
			"использовать fuse на power_panel",
			"перейти reception",
			"использовать staff_card на archive_gate",
			"перейти archive",
			"взять case_file"
		]
	else:
		commands = [
			"взять staff_card",
			"осмотреть archive_gate",
			"взять staff_card",
			"взять fuse",
			"использовать fuse на power_panel",
			"использовать staff_card на archive_gate",
			"взять case_file"
		]

	for command_index in range(commands.size()):
		var command := commands[command_index]
		var result: Dictionary = _session.execute_command(command)
		var expected_block := command_index == 0
		_append_result(command, result)
		if expected_block:
			if bool(result.get("ok", false)):
				_append_line("[ОШИБКА] Ожидалось, что первая команда будет заблокирована.")
				return
		elif not bool(result.get("ok", false)):
			_append_line("[ОСТАНОВКА] Демонстрационное прохождение остановлено на команде: %s" % command)
			return

	if bool(_session.state.completed_tasks.get("case_file", false)):
		_append_line("[ЦЕЛЬ] Демонстрационное прохождение завершено.")
	else:
		_append_line("[ОШИБКА] Демонстрационное прохождение завершилось без достижения цели.")

func _run_tests() -> void:
	_append_line("")
	_append_line("=== ПРОВЕРКИ ЯДРА ===")
	var tests: Array[Dictionary] = [
		{"name": "Модель миссии не содержит пространственного слоя", "call": Callable(self, "_test_mission_only")},
		{"name": "Пространственная модель содержит корректную абстрактную карту", "call": Callable(self, "_test_spatial_structure")},
		{"name": "Модель миссии проходит структурную проверку", "call": Callable(self, "_test_mission_validation")},
		{"name": "Пространственная модель проходит структурную проверку", "call": Callable(self, "_test_spatial_validation")},
		{"name": "Поля геометрии отклоняются валидатором", "call": Callable(self, "_test_geometry_rejected")},
		{"name": "Проверка условий поддерживает ALL, ANY и NOT", "call": Callable(self, "_test_condition_operators")},
		{"name": "Получение ключа заблокировано до обнаружения замка", "call": Callable(self, "_test_reveal_before_key")},
		{"name": "Независимые ветви миссии можно проходить в любом порядке", "call": Callable(self, "_test_branch_orders")},
		{"name": "Условие AND требует и ключ, и восстановленное питание", "call": Callable(self, "_test_and_gate")},
		{"name": "Изменения действия откатываются при ошибке эффекта", "call": Callable(self, "_test_atomic_effects")},
		{"name": "Перемещение учитывает состояние абстрактного замка", "call": Callable(self, "_test_spatial_playthrough")},
		{"name": "Цель модели миссии достижима", "call": Callable(self, "_test_mission_reachability")},
		{"name": "Цель пространственной модели достижима", "call": Callable(self, "_test_spatial_reachability")},
		{"name": "При достижении лимита поиск помечается как незавершённый", "call": Callable(self, "_test_search_cap")},
		{"name": "Поиск в ширину проверяет объявленные варианты решения головоломки", "call": Callable(self, "_test_solver_enumerates_solve_options")},
		{"name": "Текстовая сессия принимает русские команды", "call": Callable(self, "_test_russian_command_aliases")}
	]

	var passed := 0
	var failed := 0
	for test: Dictionary in tests:
		var ok := bool(test["call"].call())
		if ok:
			passed += 1
			_append_line("[УСПЕХ] %s" % str(test["name"]))
		else:
			failed += 1
			_append_line("[ОШИБКА] %s" % str(test["name"]))
	_append_line("--- ИТОГ: успешно %d, ошибок %d ---" % [passed, failed])

func _test_mission_only() -> bool:
	var model := _load_model(MISSION_FIXTURE)
	return model != null and not model.is_spatialized() and model.validate_structure().is_empty()

func _test_spatial_structure() -> bool:
	var model := _load_model(SPATIAL_FIXTURE)
	return model != null and model.is_spatialized() and model.locations.size() == 4 and model.start_location_id == "reception"

func _test_mission_validation() -> bool:
	var model := _load_model(MISSION_FIXTURE)
	return model != null and model.validate_structure().is_empty()

func _test_spatial_validation() -> bool:
	var model := _load_model(SPATIAL_FIXTURE)
	return model != null and model.validate_structure().is_empty()

func _test_geometry_rejected() -> bool:
	var invalid_data: Dictionary = {
		"level_id": "invalid_geometry",
		"entities": [{"id": "bad_room", "type": "task", "position": {"x": 1, "y": 2, "z": 3}}]
	}
	var invalid_model: LevelModel = LevelModelScript.from_dictionary(invalid_data)
	for issue: Dictionary in invalid_model.validate_structure():
		if str(issue.get("code", "")) == "GEOMETRY_FIELD_FORBIDDEN":
			return true
	return false

func _test_condition_operators() -> bool:
	var model := _load_model(MISSION_FIXTURE)
	if model == null:
		return false
	var state: WorldState = WorldStateScript.create_for_level(model)
	var all_expr := {"op": "ALL", "children": [
		{"op": "HAS_ITEM", "item_id": "staff_card"},
		{"op": "FLAG", "flag_id": "power_restored", "equals": true}
	]}
	if bool(ConditionEvaluatorScript.evaluate(all_expr, state, model).get("ok", false)):
		return false
	state.add_item("staff_card")
	state.flags["power_restored"] = true
	if not bool(ConditionEvaluatorScript.evaluate(all_expr, state, model).get("ok", false)):
		return false
	var any_expr := {"op": "ANY", "children": [
		{"op": "HAS_ITEM", "item_id": "missing_key"},
		{"op": "FLAG", "flag_id": "power_restored", "equals": true}
	]}
	if not bool(ConditionEvaluatorScript.evaluate(any_expr, state, model).get("ok", false)):
		return false
	var not_expr := {"op": "NOT", "child": {"op": "HAS_ITEM", "item_id": "missing_key"}}
	return bool(ConditionEvaluatorScript.evaluate(not_expr, state, model).get("ok", false))

func _test_reveal_before_key() -> bool:
	var model := _load_model(MISSION_FIXTURE)
	if model == null:
		return false
	var session: TextSession = TextSessionScript.new(model)
	if bool(session.execute_command("взять staff_card").get("ok", false)):
		return false
	if not bool(session.execute_command("осмотреть archive_gate").get("ok", false)):
		return false
	return bool(session.execute_command("взять staff_card").get("ok", false)) and session.state.has_item("staff_card")

func _test_branch_orders() -> bool:
	return _run_mission_route(["staff", "power"]) and _run_mission_route(["power", "staff"])

func _run_mission_route(order: Array) -> bool:
	var model := _load_model(MISSION_FIXTURE)
	if model == null:
		return false
	var session: TextSession = TextSessionScript.new(model)
	if not bool(session.execute_command("осмотреть archive_gate").get("ok", false)):
		return false
	for branch: String in order:
		if branch == "staff":
			if not bool(session.execute_command("взять staff_card").get("ok", false)):
				return false
		else:
			if not bool(session.execute_command("взять fuse").get("ok", false)):
				return false
			if not bool(session.execute_command("использовать fuse на power_panel").get("ok", false)):
				return false
	var opened := session.execute_command("использовать staff_card на archive_gate")
	if not bool(opened.get("ok", false)):
		return false
	var completed := session.execute_command("взять case_file")
	return bool(completed.get("ok", false)) and bool(session.state.completed_tasks.get("case_file", false))

func _test_and_gate() -> bool:
	var model := _load_model(MISSION_FIXTURE)
	if model == null:
		return false
	var session: TextSession = TextSessionScript.new(model)
	if not session.execute_command("осмотреть archive_gate").get("ok", false):
		return false
	if not session.execute_command("взять staff_card").get("ok", false):
		return false
	if session.execute_command("использовать staff_card на archive_gate").get("ok", false):
		return false
	if not session.execute_command("взять fuse").get("ok", false):
		return false
	if not session.execute_command("использовать fuse на power_panel").get("ok", false):
		return false
	return bool(session.execute_command("использовать staff_card на archive_gate").get("ok", false))

func _test_atomic_effects() -> bool:
	var model_data: Dictionary = {
		"level_id": "atomic_test",
		"state_flags": [],
		"entities": [{"id": "fuse", "type": "item_tool"}],
		"actions": [{
			"id": "atomic_test",
			"verb": "act",
			"prerequisite": {"op": "HAS_ITEM", "item_id": "fuse"},
			"effects": [
				{"op": "REMOVE_ITEM", "item_id": "fuse"},
				{"op": "REMOVE_RESOURCE", "resource_id": "ammo", "amount": 99}
			]
		}]
	}
	var model: LevelModel = LevelModelScript.from_dictionary(model_data)
	var state: WorldState = WorldStateScript.create_for_level(model)
	state.add_item("fuse")
	var result: Dictionary = ActionExecutorScript.execute("atomic_test", model, state)
	return not bool(result.get("ok", false)) and state.has_item("fuse")

func _test_spatial_playthrough() -> bool:
	var model := _load_model(SPATIAL_FIXTURE)
	if model == null:
		return false
	var session: TextSession = TextSessionScript.new(model)
	if session.execute_command("перейти archive").get("ok", false):
		return false
	var commands: Array[String] = [
		"перейти records_office", "взять staff_card", "перейти reception",
		"перейти generator_room", "взять fuse", "использовать fuse на power_panel",
		"перейти reception", "использовать staff_card на archive_gate",
		"перейти archive", "взять case_file"
	]
	for command: String in commands:
		if not bool(session.execute_command(command).get("ok", false)):
			return false
	return bool(session.state.completed_tasks.get("case_file", false))

func _test_mission_reachability() -> bool:
	var model := _load_model(MISSION_FIXTURE)
	if model == null:
		return false
	var report: Dictionary = LevelValidatorScript.validate(model)
	return bool(report.get("valid", false)) and str(report.get("reachability", {}).get("status", "")) == "REACHABLE"

func _test_spatial_reachability() -> bool:
	var model := _load_model(SPATIAL_FIXTURE)
	if model == null:
		return false
	return str(ReachabilitySolverScript.solve(model).get("status", "")) == "REACHABLE"

func _test_search_cap() -> bool:
	var model := _load_model(MISSION_FIXTURE)
	if model == null:
		return false
	return str(ReachabilitySolverScript.solve(model, 1).get("status", "")) == "INCONCLUSIVE"

func _test_russian_command_aliases() -> bool:
	var model := _load_model(MISSION_FIXTURE)
	if model == null:
		return false
	var session: TextSession = TextSessionScript.new(model)
	var inspect_result := session.execute_command("осмотреть archive_gate")
	if not bool(inspect_result.get("ok", false)):
		return false
	var take_result := session.execute_command("взять staff_card")
	if not bool(take_result.get("ok", false)):
		return false
	var help_result := session.execute_command("помощь")
	return bool(help_result.get("ok", false)) and str(help_result.get("message", "")).contains("осмотреться")

func _test_solver_enumerates_solve_options() -> bool:
	var puzzle_data: Dictionary = {
		"level_id": "puzzle_option_search",
		"entities": [
			{"id": "glyph_panel", "type": "puzzle", "globally_inspectable": true},
			{"id": "archive_gate", "type": "gate"},
			{"id": "case_file", "type": "objective"}
		],
		"goal_entity_ids": ["case_file"],
		"actions": [
			{
				"id": "solve_glyph_panel",
				"verb": "solve",
				"target_id": "glyph_panel",
				"allowed_options": ["wrong", "correct"],
				"prerequisite": {"op": "ENTITY_REVEALED", "entity_id": "glyph_panel"},
				"effects": [{"op": "SET_CHOICE", "choice_id": "glyph_answer"}]
			},
			{
				"id": "open_archive_gate",
				"verb": "act",
				"prerequisite": {"op": "CHOICE", "choice_id": "glyph_answer", "value": "correct"},
				"effects": [{"op": "OPEN_GATE", "gate_id": "archive_gate"}]
			},
			{
				"id": "complete_case_file",
				"verb": "take",
				"target_id": "case_file",
				"prerequisite": {"op": "GATE_OPEN", "gate_id": "archive_gate"},
				"effects": [{"op": "COMPLETE_TASK", "task_id": "case_file"}]
			}
		]
	}
	var model: LevelModel = LevelModelScript.from_dictionary(puzzle_data)
	if not model.validate_structure().is_empty():
		return false
	return str(ReachabilitySolverScript.solve(model).get("status", "")) == "REACHABLE"

func _load_model(path: String) -> LevelModel:
	if not FileAccess.file_exists(path):
		return null
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(parsed) != TYPE_DICTIONARY:
		return null
	return LevelModelScript.from_dictionary(parsed)

func _append_result(command: String, result: Dictionary) -> void:
	var status := "УСПЕХ" if bool(result.get("ok", false)) else "ЗАБЛОКИРОВАНО"
	_append_line("> %s" % command)
	_append_line("[%s] %s" % [status, str(result.get("message", "Нет сообщения."))])

func _append_line(value: String) -> void:
	_output.append_text(value + "\n")

func _clear_output() -> void:
	_output.clear()
