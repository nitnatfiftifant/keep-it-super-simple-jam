extends SceneTree

const LevelModelScript = preload("res://abstract_level/model/level_model.gd")
const WorldStateScript = preload("res://abstract_level/model/world_state.gd")
const ConditionEvaluatorScript = preload("res://abstract_level/model/condition_evaluator.gd")
const ActionExecutorScript = preload("res://abstract_level/model/action_executor.gd")
const LevelValidatorScript = preload("res://abstract_level/validation/level_validator.gd")
const ReachabilitySolverScript = preload("res://abstract_level/analysis/reachability_solver.gd")
const TextSessionScript = preload("res://abstract_level/simulation/text_session.gd")

const MISSION_FIXTURE := "res://tests/fixtures/mission_only_sample.json"
const SPATIAL_FIXTURE := "res://tests/fixtures/sample_clinic.json"

var _passed: int = 0
var _failed: int = 0
var _mission: LevelModel
var _spatial: LevelModel

func _initialize() -> void:
	print("=== АБСТРАКТНЫЙ УРОВЕНЬ: ПРОВЕРКИ УНИВЕРСАЛЬНОГО ЯДРА ===")
	_mission = _load_model(MISSION_FIXTURE)
	_spatial = _load_model(SPATIAL_FIXTURE)
	if _mission == null or _spatial == null:
		quit(1)
		return

	_run_test("Тестовая модель миссии не содержит пространственного слоя", Callable(self, "_test_mission_only"))
	_run_test("Пространственная модель содержит корректный граф абстрактных локаций", Callable(self, "_test_spatial_structure"))
	_run_test("Модель миссии проходит структурную проверку", Callable(self, "_test_mission_validation"))
	_run_test("Пространственная модель проходит структурную проверку", Callable(self, "_test_spatial_validation"))
	_run_test("Абстрактная модель отклоняет поля геометрии", Callable(self, "_test_geometry_rejected"))
	_run_test("Проверка условий поддерживает ALL, ANY и NOT", Callable(self, "_test_condition_operators"))
	_run_test("Получение ключа заблокировано до обнаружения замка", Callable(self, "_test_reveal_before_key"))
	_run_test("Зависимости миссии работают при любом порядке ветвей", Callable(self, "_test_branch_orders"))
	_run_test("Эффекты действия откатываются при последующей ошибке", Callable(self, "_test_atomic_effects"))
	_run_test("Перемещение учитывает состояние абстрактного замка", Callable(self, "_test_spatial_playthrough"))
	_run_test("Валидатор подтверждает достижимость цели модели миссии", Callable(self, "_test_mission_reachability"))
	_run_test("Валидатор обнаруживает нарушение правила «замок до ключа»", Callable(self, "_test_reveal_warning"))
	_run_test("Поиск по состояниям находит цель пространственной модели", Callable(self, "_test_spatial_reachability"))
	_run_test("Поиск сообщает о незавершённой проверке при достижении лимита", Callable(self, "_test_search_cap"))
	_run_test("Осмотр модели миссии учитывает объявленные источники обнаружения", Callable(self, "_test_discovery_source_required"))
	_run_test("BFS проверяет объявленные варианты решения головоломки", Callable(self, "_test_solver_enumerates_solve_options"))
	_run_test("Текстовая сессия принимает русские команды", Callable(self, "_test_russian_command_aliases"))

	print("--- ИТОГ: успешно %d, ошибок %d ---" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)

func _load_model(path: String) -> LevelModel:
	if not FileAccess.file_exists(path):
		printerr("Не найден тестовый сценарий: " + path)
		return null
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(parsed) != TYPE_DICTIONARY:
		printerr("Корень тестового JSON-файла должен быть объектом: " + path)
		return null
	var model: LevelModel = LevelModelScript.from_dictionary(parsed)
	return model

func _run_test(test_name: String, test_callable: Callable) -> void:
	var passed := bool(test_callable.call())
	if passed:
		_passed += 1
		print("[УСПЕХ] " + test_name)
	else:
		_failed += 1
		printerr("[ОШИБКА] " + test_name)

func _test_mission_only() -> bool:
	return not _mission.is_spatialized() and _mission.entities.size() == 5 and _mission.actions.size() == 5

func _test_spatial_structure() -> bool:
	return _spatial.is_spatialized() and _spatial.locations.size() == 4 and _spatial.start_location_id == "reception"

func _test_mission_validation() -> bool:
	return _mission.validate_structure().is_empty()

func _test_spatial_validation() -> bool:
	return _spatial.validate_structure().is_empty()

func _test_geometry_rejected() -> bool:
	var invalid_data: Dictionary = {
		"level_id":"invalid_geometry",
		"entities":[{"id":"bad_room","type":"task","position":{"x":1,"y":2,"z":3}}]
	}
	var invalid_model: LevelModel = LevelModelScript.from_dictionary(invalid_data)
	for issue: Dictionary in invalid_model.validate_structure():
		if str(issue.get("code", "")) == "GEOMETRY_FIELD_FORBIDDEN":
			return true
	return false

func _test_condition_operators() -> bool:
	var state: WorldState = WorldStateScript.create_for_level(_mission)
	var all_expr := {"op":"ALL","children":[
		{"op":"HAS_ITEM","item_id":"staff_card"},
		{"op":"FLAG","flag_id":"power_restored","equals":true}
	]}
	if bool(ConditionEvaluatorScript.evaluate(all_expr, state, _mission).get("ok", false)):
		return false
	state.add_item("staff_card")
	state.flags["power_restored"] = true
	if not bool(ConditionEvaluatorScript.evaluate(all_expr, state, _mission).get("ok", false)):
		return false
	var any_expr := {"op":"ANY","children":[
		{"op":"HAS_ITEM","item_id":"missing_key"},
		{"op":"FLAG","flag_id":"power_restored","equals":true}
	]}
	if not bool(ConditionEvaluatorScript.evaluate(any_expr, state, _mission).get("ok", false)):
		return false
	var not_expr := {"op":"NOT","child":{"op":"HAS_ITEM","item_id":"missing_key"}}
	return bool(ConditionEvaluatorScript.evaluate(not_expr, state, _mission).get("ok", false))

func _test_reveal_before_key() -> bool:
	var session: TextSession = TextSessionScript.new(_mission)
	var blocked := session.execute_command("take staff_card")
	if bool(blocked.get("ok", false)):
		return false
	var discovered := session.execute_command("inspect archive_gate")
	if not bool(discovered.get("ok", false)):
		return false
	var acquired := session.execute_command("take staff_card")
	return bool(acquired.get("ok", false)) and session.state.has_item("staff_card")

func _test_branch_orders() -> bool:
	return _run_mission_route(["staff", "power"]) and _run_mission_route(["power", "staff"])

func _run_mission_route(order: Array) -> bool:
	var session: TextSession = TextSessionScript.new(_mission)
	if not session.execute_command("inspect archive_gate").get("ok", false):
		return false
	for branch: String in order:
		if branch == "staff":
			if not session.execute_command("take staff_card").get("ok", false):
				return false
		else:
			if not session.execute_command("take fuse").get("ok", false):
				return false
			if not session.execute_command("use fuse on power_panel").get("ok", false):
				return false
	var gate_result := session.execute_command("use staff_card on archive_gate")
	if not bool(gate_result.get("ok", false)):
		return false
	var goal_result := session.execute_command("take case_file")
	return bool(goal_result.get("ok", false)) and bool(session.state.completed_tasks.get("case_file", false))

func _test_atomic_effects() -> bool:
	var state: WorldState = WorldStateScript.create_for_level(_mission)
	state.add_item("fuse")
	var invalid_action := {
		"id":"atomic_test",
		"prerequisite":{"op":"HAS_ITEM","item_id":"fuse"},
		"effects":[
			{"op":"REMOVE_ITEM","item_id":"fuse"},
			{"op":"REMOVE_RESOURCE","resource_id":"ammo","amount":99}
		]
	}
	var temporary_data: Dictionary = {
		"level_id":"atomic_test",
		"entities":[{"id":"fuse","type":"item_tool"}],
		"actions":[invalid_action]
	}
	var temporary_model: LevelModel = LevelModelScript.from_dictionary(temporary_data)
	var result := ActionExecutorScript.execute("atomic_test", temporary_model, state)
	return not bool(result.get("ok", false)) and state.has_item("fuse")

func _test_spatial_playthrough() -> bool:
	var session: TextSession = TextSessionScript.new(_spatial)
	var blocked := session.execute_command("move archive")
	if bool(blocked.get("ok", false)):
		return false
	if not session.execute_command("move records_office").get("ok", false):
		return false
	if not session.execute_command("take staff_card").get("ok", false):
		return false
	if not session.execute_command("move reception").get("ok", false):
		return false
	if not session.execute_command("move generator_room").get("ok", false):
		return false
	if not session.execute_command("take fuse").get("ok", false):
		return false
	if not session.execute_command("use fuse on power_panel").get("ok", false):
		return false
	if not session.execute_command("move reception").get("ok", false):
		return false
	if not session.execute_command("use staff_card on archive_gate").get("ok", false):
		return false
	if not session.execute_command("move archive").get("ok", false):
		return false
	if not session.execute_command("take case_file").get("ok", false):
		return false
	return bool(session.state.completed_tasks.get("case_file", false))

func _test_mission_reachability() -> bool:
	var report: Dictionary = LevelValidatorScript.validate(_mission)
	return bool(report.get("valid", false)) and str(report.get("reachability", {}).get("status", "")) == "REACHABLE"

func _test_reveal_warning() -> bool:
	var model := _load_model(MISSION_FIXTURE)
	if model == null:
		return false
	var take_action: Dictionary = model.actions.get("take_staff_card", {})
	take_action["prerequisite"] = {"op":"ANY","children":[
		{"op":"ENTITY_REVEALED","entity_id":"archive_gate"},
		{"op":"FLAG","flag_id":"power_restored","equals":true}
	]}
	model.actions["take_staff_card"] = take_action
	var report: Dictionary = LevelValidatorScript.validate(model)
	for issue: Dictionary in report.get("issues", []):
		if str(issue.get("code", "")) == "D01_REVEAL_BEFORE_KEY":
			return true
	return false

func _test_spatial_reachability() -> bool:
	var result: Dictionary = ReachabilitySolverScript.solve(_spatial)
	return str(result.get("status", "")) == "REACHABLE"

func _test_search_cap() -> bool:
	var result: Dictionary = ReachabilitySolverScript.solve(_mission, 1)
	return str(result.get("status", "")) == "INCONCLUSIVE"

func _test_discovery_source_required() -> bool:
	var hidden_model: LevelModel = _load_model(MISSION_FIXTURE)
	if hidden_model == null:
		return false
	var gate: Dictionary = hidden_model.entities.get("archive_gate", {})
	gate["globally_inspectable"] = false
	hidden_model.entities["archive_gate"] = gate
	var session: TextSession = TextSessionScript.new(hidden_model)
	var inspect_result := session.execute_command("inspect archive_gate")
	if bool(inspect_result.get("ok", false)):
		return false
	var reachability: Dictionary = ReachabilitySolverScript.solve(hidden_model)
	return str(reachability.get("status", "")) == "UNREACHABLE"

func _test_russian_command_aliases() -> bool:
	var session: TextSession = TextSessionScript.new(_mission)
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
	var puzzle_model: LevelModel = LevelModelScript.from_dictionary(puzzle_data)
	if not puzzle_model.validate_structure().is_empty():
		return false
	var result: Dictionary = ReachabilitySolverScript.solve(puzzle_model)
	return str(result.get("status", "")) == "REACHABLE"
