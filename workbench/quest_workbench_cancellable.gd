extends "res://workbench/quest_workbench.gd"

const CancellationTokenScript = preload("res://abstract_level/analysis/cancellation_token.gd")
const CancellableLevelModelScript = preload("res://abstract_level/model/level_model.gd")
const CancellableValidatorScript = preload("res://abstract_level/validation/level_validator.gd")
const CancellableTextSessionScript = preload("res://abstract_level/simulation/text_session.gd")

var _cancellation_token: Variant = null

func _run_fixture_validation(data: Dictionary, label: String) -> Dictionary:
	if _cancellation_token == null or _cancellation_token.is_cancelled():
		_cancellation_token = CancellationTokenScript.new()

	var worker := Thread.new()
	var token: Variant = _cancellation_token
	var start_error: Error = worker.start(Callable(self, "_validate_fixture_worker_cancellable").bind(data.duplicate(true), label, token))
	if start_error != OK:
		return {
			"label": label,
			"ok": false,
			"status": "THREAD_START_FAILED",
			"issues": [],
			"demo_status": "не проверено",
			"reason": "Не удалось запустить фоновую проверку: %s" % error_string(start_error)
		}

	while worker.is_alive():
		await get_tree().process_frame

	var raw_result: Variant = worker.wait_to_finish()
	if typeof(raw_result) != TYPE_DICTIONARY:
		return {
			"label": label,
			"ok": false,
			"status": "THREAD_FAILED",
			"issues": [],
			"demo_status": "не проверено",
			"reason": "Фоновая проверка завершилась без корректного результата. Смотрите ошибки Godot в Output."
		}
	return raw_result

func _validate_fixture_worker_cancellable(data: Dictionary, label: String, cancellation_token: Variant) -> Dictionary:
	var model: LevelModel = CancellableLevelModelScript.from_dictionary(data)
	if cancellation_token.is_cancelled():
		return _cancelled_fixture_result(label)

	var report: Dictionary = CancellableValidatorScript.validate(model, 50000, cancellation_token)
	if str(report.get("status", "")) == "CANCELLED" or cancellation_token.is_cancelled():
		return _cancelled_fixture_result(label, report)

	var routes: Array = data.get("demo_routes", []) if typeof(data.get("demo_routes", [])) == TYPE_ARRAY else []
	if routes.is_empty():
		var default_commands: Variant = data.get("demo_commands", [])
		if typeof(default_commands) == TYPE_ARRAY and not default_commands.is_empty():
			routes = [{"label": "Основной маршрут", "commands": default_commands}]

	var demo_ok := true
	var demo_error := ""
	var demo_count := 0
	for route_value: Variant in routes:
		if cancellation_token.is_cancelled():
			return _cancelled_fixture_result(label, report)
		if typeof(route_value) != TYPE_DICTIONARY:
			continue
		var route: Dictionary = route_value
		var commands: Variant = route.get("commands", [])
		if typeof(commands) != TYPE_ARRAY or commands.is_empty():
			continue
		demo_count += 1
		var test_session: TextSession = CancellableTextSessionScript.new(model)
		for command_value: Variant in commands:
			if cancellation_token.is_cancelled():
				return _cancelled_fixture_result(label, report)
			var command := str(command_value)
			var command_result: Dictionary = test_session.execute_command(command)
			if not bool(command_result.get("ok", false)):
				demo_ok = false
				demo_error = "%s / %s → %s" % [str(route.get("label", "Маршрут")), command, str(command_result.get("message", "команда отклонена"))]
				break
		if not demo_ok:
			break
		for goal_id: String in model.goal_entity_ids:
			if not bool(test_session.state.completed_tasks.get(goal_id, false)):
				demo_ok = false
				var goal: Dictionary = model.get_entity(goal_id)
				demo_error = "%s / цель не завершена: %s" % [str(route.get("label", "Маршрут")), str(goal.get("name", goal_id))]
				break
		if not demo_ok:
			break

	if cancellation_token.is_cancelled():
		return _cancelled_fixture_result(label, report)
	var has_demo := demo_count > 0
	var ok := bool(report.get("valid", false)) and (demo_ok or not has_demo)
	var reachability: Dictionary = report.get("reachability", {})
	return {
		"label": label,
		"ok": ok,
		"status": str(report.get("status", "UNKNOWN")),
		"reachability_status": str(reachability.get("status", "?")),
		"explored_states": int(reachability.get("explored_states", 0)),
		"error_count": int(report.get("error_count", 0)),
		"warning_count": int(report.get("warning_count", 0)),
		"locations": model.locations.size(),
		"entities": model.entities.size(),
		"actions": model.actions.size(),
		"demo_status": ("OK × %d" % demo_count if demo_ok else "FAIL") if has_demo else "нет маршрута",
		"demo_error": demo_error,
		"issues": report.get("issues", []),
		"reason": ""
	}

func _cancelled_fixture_result(label: String, report: Dictionary = {}) -> Dictionary:
	var reachability: Dictionary = report.get("reachability", {})
	return {
		"label": label,
		"ok": false,
		"status": "CANCELLED",
		"reachability_status": "CANCELLED",
		"explored_states": int(reachability.get("explored_states", 0)),
		"error_count": 0,
		"warning_count": 0,
		"demo_status": "не проверено",
		"issues": [],
		"reason": "Проверка остановлена по запросу."
	}

func _cancel_validation() -> void:
	if not _validation_running:
		return
	if _cancellation_token != null:
		_cancellation_token.request_cancel()
	super._cancel_validation()
	_validation_progress_label.text = "Отмена: останавливается текущий перебор…"

func _format_validation_result(result: Dictionary) -> String:
	if str(result.get("status", "")) == "CANCELLED":
		return "[color=%s][b][ОТМЕНЕНО][/b][/color] [color=%s][b]%s[/b][/color]\n[color=%s]Проверка остановлена по запросу. Сценарий не считается ни успешным, ни ошибочным.[/color]" % [COLOR_WARN, COLOR_TEXT, _bb(str(result.get("label", "Сценарий"))), COLOR_MUTED]
	return super._format_validation_result(result)

func _validate_all_fixtures() -> void:
	if _validation_running:
		return
	_validation_running = true
	_validation_cancel_requested = false
	_cancellation_token = CancellationTokenScript.new()
	_validation_output.clear()
	var valid_count := 0
	var invalid_count := 0
	var checked_count := 0
	var cancelled := false

	for index in range(FIXTURES.size()):
		if _validation_cancel_requested or _cancellation_token.is_cancelled():
			cancelled = true
			break
		var fixture: Dictionary = FIXTURES[index]
		_set_validation_controls(true, index + 1, FIXTURES.size(), "Проверка %d/%d: %s" % [index + 1, FIXTURES.size(), str(fixture["label"])])
		await get_tree().process_frame
		var path := str(fixture["path"])
		var result: Dictionary
		if not FileAccess.file_exists(path):
			result = {"label": fixture["label"], "ok": false, "status": "FILE_MISSING", "issues": [], "demo_status": "не проверено", "reason": "Файл сценария не найден: %s" % path}
		else:
			var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
			if typeof(parsed) != TYPE_DICTIONARY:
				result = {"label": fixture["label"], "ok": false, "status": "INVALID_JSON", "issues": [], "demo_status": "не проверено", "reason": "Некорректный JSON."}
			else:
				result = await _run_fixture_validation(parsed, str(fixture["label"]))

		if str(result.get("status", "")) == "CANCELLED":
			cancelled = true
			_validation_output.append_text(_format_validation_result(result) + "\n")
			break

		checked_count += 1
		if bool(result.get("ok", false)):
			valid_count += 1
		else:
			invalid_count += 1
		_validation_output.append_text(_format_validation_result(result) + "\n")
		await get_tree().process_frame

	if _validation_cancel_requested or (_cancellation_token != null and _cancellation_token.is_cancelled()):
		cancelled = true
	var summary_color := COLOR_OK if invalid_count == 0 and not cancelled else COLOR_WARN
	_validation_output.append_text("\n[color=%s][b]ИТОГ[/b][/color]  [color=%s]Успешно: %d[/color]   [color=%s]Проблем: %d[/color]   [color=%s]Проверено: %d/%d%s[/color]\n" % [COLOR_ACCENT, COLOR_OK, valid_count, COLOR_ERROR if invalid_count > 0 else COLOR_MUTED, invalid_count, summary_color, checked_count, FIXTURES.size(), " · отменено" if cancelled else ""])
	_record_event("Проверка набора: %d успешно, %d с проблемами%s" % [valid_count, invalid_count, " · отменено" if cancelled else ""])
	_finish_validation()
