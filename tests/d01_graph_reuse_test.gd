extends Node

const LevelModelScript = preload("res://abstract_level/model/level_model.gd")
const ReachabilitySolverScript = preload("res://abstract_level/analysis/reachability_solver.gd")
const LevelValidatorScript = preload("res://abstract_level/validation/level_validator.gd")
const FIXTURE_PATH := "res://tests/fixtures/mission_only_sample.json"

func _ready() -> void:
	_run_test()

func _run_test() -> void:
	print("=== D01 graph reuse regression test ===")
	if not FileAccess.file_exists(FIXTURE_PATH):
		_fail("Не найден fixture: %s" % FIXTURE_PATH)
		return

	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(FIXTURE_PATH))
	if typeof(parsed) != TYPE_DICTIONARY:
		_fail("Fixture содержит некорректный JSON.")
		return

	var mutable: Dictionary = parsed.duplicate(true)
	var quest_data: Dictionary = mutable.get("quest", {})
	var actions: Array = quest_data.get("actions", [])
	var found_action := false
	for action_value: Variant in actions:
		if typeof(action_value) != TYPE_DICTIONARY:
			continue
		var action: Dictionary = action_value
		if str(action.get("id", "")) == "open_archive_gate":
			action["reveal_target"] = 1.0
			found_action = true
			break
	if not found_action:
		_fail("В fixture не найдено действие open_archive_gate.")
		return
	quest_data["actions"] = actions
	mutable["quest"] = quest_data

	var model = LevelModelScript.from_dictionary(mutable)
	if model == null:
		_fail("Не удалось создать модель из fixture.")
		return

	var key_id := "staff_card"
	var gate_id := "archive_gate"
	var seed_value := int(model.seed)
	var trials := 1000
	var graph: Dictionary = ReachabilitySolverScript.solve(model)
	if not graph.has("_states"):
		_fail("Solver не вернул граф состояний. Статус: %s" % str(graph.get("status", "нет статуса")))
		return

	var through_wrapper: Dictionary = ReachabilitySolverScript.estimate_key_order_probability(
		model, key_id, gate_id, seed_value, trials
	)
	var from_existing_graph: Dictionary = ReachabilitySolverScript.estimate_key_order_probability_from_graph(
		graph, key_id, gate_id, seed_value, trials
	)

	if str(through_wrapper.get("status", "")) != str(from_existing_graph.get("status", "")):
		_fail("Статусы расчёта различаются: wrapper=%s, graph=%s" % [through_wrapper.get("status"), from_existing_graph.get("status")])
		return
	if float(through_wrapper.get("probability", -1.0)) != float(from_existing_graph.get("probability", -2.0)):
		_fail("Вероятности различаются: wrapper=%s, graph=%s" % [through_wrapper.get("probability"), from_existing_graph.get("probability")])
		return
	if int(through_wrapper.get("samples", -1)) != int(from_existing_graph.get("samples", -2)):
		_fail("Количество выборок различается: wrapper=%s, graph=%s" % [through_wrapper.get("samples"), from_existing_graph.get("samples")])
		return
	if int(from_existing_graph.get("seed", -1)) != seed_value:
		_fail("Результат не сохранил исходный seed.")
		return

	var validator_report: Dictionary = LevelValidatorScript.validate(model)
	var expected_warning := float(from_existing_graph.get("probability", 1.0)) < 1.0
	var warning_found := false
	for issue_value: Variant in validator_report.get("issues", []):
		if typeof(issue_value) == TYPE_DICTIONARY and str(issue_value.get("code", "")) == "D01_PROBABILITY_BELOW_TARGET":
			warning_found = true
			break
	if expected_warning != warning_found:
		_fail("Результат D01 в валидаторе не соответствует расчёту из графа. probability=%.4f, warning=%s" % [float(from_existing_graph.get("probability", -1.0)), warning_found])
		return

	print("[УСПЕХ] Расчёт через wrapper совпадает с расчётом из готового графа.")
	print("[УСПЕХ] Валидатор согласован с результатом D01.")
	print("Статус: %s | вероятность: %.4f | выборок: %d | seed: %d" % [
		str(from_existing_graph.get("status", "")),
		float(from_existing_graph.get("probability", 0.0)),
		int(from_existing_graph.get("samples", 0)),
		seed_value
	])
	print("=== TEST PASSED ===")

func _fail(message: String) -> void:
	push_error(message)
	print("[ОШИБКА] %s" % message)
	print("=== TEST FAILED ===")
