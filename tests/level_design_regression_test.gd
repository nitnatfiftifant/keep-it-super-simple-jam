extends Node

const LevelModelScript = preload("res://abstract_level/model/level_model.gd")
const LevelDesignModelScript = preload("res://abstract_level/model/level_design_model.gd")
const LevelValidatorScript = preload("res://abstract_level/validation/level_validator.gd")
const LevelDesignValidatorScript = preload("res://abstract_level/validation/level_design_validator.gd")

func _ready() -> void:
	var quest_path := "res://tests/fixtures/sample_clinic.json"
	var design_path := "res://tests/fixtures/sample_clinic_level_design.json"
	if not FileAccess.file_exists(quest_path) or not FileAccess.file_exists(design_path):
		_fail("Не найдены fixtures для Level Design regression test.")
		return
	var quest_data: Variant = JSON.parse_string(FileAccess.get_file_as_string(quest_path))
	var design_data: Variant = JSON.parse_string(FileAccess.get_file_as_string(design_path))
	if typeof(quest_data) != TYPE_DICTIONARY or typeof(design_data) != TYPE_DICTIONARY:
		_fail("Не удалось разобрать JSON fixtures.")
		return

	# Проверяем реальный package contract: level_design является соседним слоем quest/survival.
	var package_data: Dictionary = quest_data.duplicate(true)
	package_data["level_design"] = design_data
	var model = LevelModelScript.from_dictionary(package_data)
	if model.level_design == null:
		_fail("LevelModel не загрузил optional level_design layer.")
		return
	if model.level_design.spaces.size() <= model.locations.size():
		_fail("Fixture не демонстрирует несколько LevelSpaces внутри одной Quest Location.")
		return
	print("[УСПЕХ] LevelDesignModel загружается как отдельный слой LevelModel.")
	print("[УСПЕХ] %d LevelSpaces описывают %d Quest Locations." % [model.level_design.spaces.size(), model.locations.size()])

	var quest_report: Dictionary = LevelValidatorScript.validate(model, 50000)
	if not bool(quest_report.get("valid", false)):
		for issue: Dictionary in quest_report.get("issues", []):
			print("[ОШИБКА QUEST] %s: %s" % [issue.get("code", "UNKNOWN"), issue.get("message", "")])
		_fail("Исходный QuestModel не прошёл существующий LevelValidator.")
		return
	var design_issues: Array = model.validate_level_design()
	if _has_errors(design_issues):
		for issue: Dictionary in design_issues:
			print("[ОШИБКА DESIGN] %s: %s" % [issue.get("code", "UNKNOWN"), issue.get("message", "")])
		_fail("LevelDesignModel не прошёл LevelDesignValidator.")
		return
	print("[УСПЕХ] QuestValidator и LevelDesignValidator независимо проверили связанные модели.")

	# Проверяем, что валидатор действительно замечает сломанную ссылку маршрута.
	var broken_design = LevelDesignModelScript.from_dictionary(design_data)
	broken_design.transitions.erase("tr_lobby_records")
	var broken_issues: Array = LevelDesignValidatorScript.validate(model, broken_design)
	if not _has_issue(broken_issues, "ROUTE_TRANSITION_MISSING"):
		_fail("Валидатор не обнаружил отсутствующий Transition в Route.")
		return
	print("[УСПЕХ] Обнаружена ссылка маршрута на отсутствующий Transition.")

	# Broken Level Design must not change the result of the independent quest validator.
	model.level_design = broken_design
	var quest_after_design_error: Dictionary = LevelValidatorScript.validate(model, 50000)
	if not bool(quest_after_design_error.get("valid", false)):
		_fail("Ошибка Level Design неожиданно заблокировала независимую проверку QuestModel.")
		return
	print("[УСПЕХ] Ошибка Level Design не блокирует проверку достижимости QuestModel.")
	print("=== LEVEL DESIGN REGRESSION TEST PASSED ===")
	get_tree().quit(0)

func _has_errors(issues: Array) -> bool:
	for issue: Dictionary in issues:
		if str(issue.get("severity", "")) == "ERROR":
			return true
	return false

func _has_issue(issues: Array, code: String) -> bool:
	for issue: Dictionary in issues:
		if str(issue.get("code", "")) == code:
			return true
	return false

func _fail(message: String) -> void:
	push_error(message)
	print("=== LEVEL DESIGN REGRESSION TEST FAILED ===")
	get_tree().quit(1)
