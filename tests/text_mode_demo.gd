extends SceneTree

const LevelModelScript = preload("res://abstract_level/model/level_model.gd")
const TextSessionScript = preload("res://abstract_level/simulation/text_session.gd")
const FIXTURE_PATH := "res://tests/fixtures/mission_only_sample.json"

func _initialize() -> void:
	print("=== АБСТРАКТНЫЙ УРОВЕНЬ: ТЕКСТОВОЕ ПРОХОЖДЕНИЕ БЕЗ ЛОКАЦИЙ ===")
	if not FileAccess.file_exists(FIXTURE_PATH):
		printerr("Не найден тестовый сценарий: " + FIXTURE_PATH)
		quit(1)
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(FIXTURE_PATH))
	if typeof(parsed) != TYPE_DICTIONARY:
		printerr("Корень тестового JSON-файла должен быть объектом.")
		quit(1)
		return

	var model: LevelModel = LevelModelScript.from_dictionary(parsed)
	var issues: Array = model.validate_structure()
	if not issues.is_empty():
		for issue: Dictionary in issues:
			var severity := "ОШИБКА" if str(issue.get("severity", "")) == "ERROR" else "ПРЕДУПРЕЖДЕНИЕ"
			printerr("[%s] %s: %s" % [severity, issue.get("code", "?"), issue.get("message", "")])
		quit(1)
		return

	var session: TextSession = TextSessionScript.new(model)
	var commands: Array[String] = [
		"осмотреться",
		"зацепки",
		"взять staff_card",
		"осмотреть archive_gate",
		"зацепки",
		"взять staff_card",
		"осмотреть fuse",
		"взять fuse",
		"осмотреть power_panel",
		"использовать fuse на power_panel",
		"использовать staff_card на archive_gate",
		"осмотреть case_file",
		"взять case_file",
		"инвентарь",
		"состояние",
		"зацепки"
	]

	for command_index: int in range(commands.size()):
		var command: String = commands[command_index]
		print("> " + command)
		var result: Dictionary = session.execute_command(command)
		print(str(result.get("message", "")))
		var should_be_blocked := command_index == 2
		if should_be_blocked and bool(result.get("ok", false)):
			printerr("Правило «сначала обнаружить замок, потом получить ключ» не сработало.")
			quit(1)
			return
		if not should_be_blocked and not bool(result.get("ok", false)):
			printerr("Демонстрационное прохождение остановлено из-за неожиданной ошибки команды.")
			quit(1)
			return

	if not bool(session.state.completed_tasks.get("case_file", false)):
		printerr("Демонстрационное прохождение завершилось без выполнения цели.")
		quit(1)
		return
	print("РЕЗУЛЬТАТ: ЦЕЛЬ ДОСТИГНУТА")
	quit(0)
