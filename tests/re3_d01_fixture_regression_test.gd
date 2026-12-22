extends Node

const LevelModelScript = preload("res://abstract_level/model/level_model.gd")
const LevelValidatorScript = preload("res://abstract_level/validation/level_validator.gd")
const FIXTURE_PATH := "res://tests/fixtures/re3_nemesis_clock_hospital.json"
const EXPECTED_ACTIONS := ["open_balcony", "open_chronos_gate", "open_sickroom"]

func _ready() -> void:
	print("=== RE3 D01 FIXTURE REGRESSION TEST ===")
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(FIXTURE_PATH))
	if typeof(parsed) != TYPE_DICTIONARY or not parsed.has("quest"):
		_fail("Не удалось загрузить RE3 fixture.")
		return

	var quest: Dictionary = parsed["quest"]
	var action_lookup: Dictionary = {}
	for action_value: Variant in quest.get("actions", []):
		if typeof(action_value) == TYPE_DICTIONARY:
			var action: Dictionary = action_value
			action_lookup[str(action.get("id", ""))] = action

	for action_id: String in EXPECTED_ACTIONS:
		if not action_lookup.has(action_id):
			_fail("Отсутствует действие %s." % action_id)
			return
		if str(action_lookup[action_id].get("reveal_policy", "")) != "guaranteed":
			_fail("Для %s ожидалась политика guaranteed." % action_id)
			return
	print("[УСПЕХ] Все три пары RE3 используют явную политику guaranteed.")

	var model: LevelModel = LevelModelScript.from_dictionary(parsed)
	var report: Dictionary = LevelValidatorScript.validate(model)
	if str(report.get("reachability", {}).get("status", "")) != "REACHABLE":
		_fail("Ожидался REACHABLE, получено: %s" % str(report.get("reachability", {}).get("status", "нет статуса")))
		return

	for issue_value: Variant in report.get("issues", []):
		if typeof(issue_value) != TYPE_DICTIONARY:
			continue
		var issue: Dictionary = issue_value
		var code := str(issue.get("code", ""))
		if code in ["D01_POLICY_INVALID", "D01_GUARANTEED_ORDER_VIOLATION"]:
			_fail("D01 ошибка осталась: %s | %s" % [code, str(issue.get("message", ""))])
			return
	print("[УСПЕХ] Валидатор не обнаружил ошибок D01.")

	var hospital_budget_warning := false
	for issue_value: Variant in report.get("issues", []):
		if typeof(issue_value) == TYPE_DICTIONARY and str(issue_value.get("code", "")) == "TENSION_BUDGET_EXCEEDED":
			var issue: Dictionary = issue_value
			if str(issue.get("message", "")).contains("hospital"):
				hospital_budget_warning = true
	if hospital_budget_warning:
		print("[УСПЕХ] Предупреждение tension budget госпиталя сохранено.")
	else:
		print("[ИНФО] Предупреждение tension budget госпиталя не найдено в текущем отчёте.")

	print("Статус валидатора: %s | ошибок: %d | предупреждений: %d" % [str(report.get("status", "?")), int(report.get("error_count", -1)), int(report.get("warning_count", -1))])
	print("=== TEST PASSED ===")
	get_tree().quit(0)

func _fail(message: String) -> void:
	push_error("[ОШИБКА] %s" % message)
	print("=== TEST FAILED ===")
	get_tree().quit(1)
