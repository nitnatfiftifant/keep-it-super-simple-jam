extends Node

const LevelModelScript = preload("res://abstract_level/model/level_model.gd")
const CancellationTokenScript = preload("res://abstract_level/analysis/cancellation_token.gd")
const ReachabilitySolverScript = preload("res://abstract_level/analysis/reachability_solver.gd")
const LevelValidatorScript = preload("res://abstract_level/validation/level_validator.gd")
const FIXTURE_PATH := "res://tests/fixtures/mission_only_sample.json"

func _ready() -> void:
	await _run_tests()

func _run_tests() -> void:
	print("=== CANCELLATION REGRESSION TEST ===")
	var model := _load_model()
	if model == null:
		_fail("Не удалось загрузить fixture.")
		return

	var pre_cancelled_token = CancellationTokenScript.new()
	pre_cancelled_token.request_cancel()
	var solver_result: Dictionary = ReachabilitySolverScript.solve(model, 10000, pre_cancelled_token)
	if str(solver_result.get("status", "")) != "CANCELLED":
		_fail("ReachabilitySolver не распознал отмену до начала поиска.")
		return
	print("[УСПЕХ] Solver возвращает CANCELLED для отменённого token.")

	var validator_result: Dictionary = LevelValidatorScript.validate(model, 10000, pre_cancelled_token)
	if str(validator_result.get("status", "")) != "CANCELLED" or bool(validator_result.get("valid", true)):
		_fail("LevelValidator не передал статус отмены.")
		return
	print("[УСПЕХ] Validator возвращает CANCELLED, а не VALID.")

	var stress_model := _load_stress_model()
	if stress_model == null:
		_fail("Не удалось собрать стрессовую модель.")
		return
	var live_token = CancellationTokenScript.new()
	var worker := Thread.new()
	var start_error: Error = worker.start(Callable(self, "_solve_worker").bind(stress_model, live_token))
	if start_error != OK:
		_fail("Не удалось запустить поток теста: %s" % error_string(start_error))
		return

	# Даём worker начать обход, затем отправляем запрос отмены из основного потока.
	await get_tree().process_frame
	live_token.request_cancel()
	while worker.is_alive():
		await get_tree().process_frame
	var threaded_result: Variant = worker.wait_to_finish()
	if typeof(threaded_result) != TYPE_DICTIONARY or str(threaded_result.get("status", "")) != "CANCELLED":
		_fail("Фоновый перебор не завершился со статусом CANCELLED.")
		return
	print("[УСПЕХ] Запрос отмены из главного потока останавливает worker-перебор.")
	print("=== TEST PASSED ===")
	get_tree().quit()

func _solve_worker(model: LevelModel, token: Variant) -> Dictionary:
	return ReachabilitySolverScript.solve(model, 2000000, token)

func _load_model() -> LevelModel:
	if not FileAccess.file_exists(FIXTURE_PATH):
		return null
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(FIXTURE_PATH))
	if typeof(parsed) != TYPE_DICTIONARY:
		return null
	return LevelModelScript.from_dictionary(parsed)

func _load_stress_model() -> LevelModel:
	if not FileAccess.file_exists(FIXTURE_PATH):
		return null
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(FIXTURE_PATH))
	if typeof(parsed) != TYPE_DICTIONARY:
		return null
	var data: Dictionary = parsed.duplicate(true)
	var quest: Dictionary = data.get("quest", {})
	var entities: Array = quest.get("entities", [])
	for index in range(24):
		entities.append({
			"id": "cancel_probe_%02d" % index,
			"type": "clue",
			"name": "Cancellation probe %02d" % index,
			"globally_inspectable": true,
			"visible": true
		})
	quest["entities"] = entities
	data["quest"] = quest
	return LevelModelScript.from_dictionary(data)

func _fail(message: String) -> void:
	push_error(message)
	print("[ОШИБКА] %s" % message)
	print("=== TEST FAILED ===")
	get_tree().quit()
