extends RefCounted
class_name TextSession

var model: LevelModel
var state: WorldState

func _init(level_model: LevelModel) -> void:
	model = level_model
	state = WorldState.create_for_level(model)

func execute_command(line: String) -> Dictionary:
	var tokens := line.strip_edges().split(" ", false)
	if tokens.is_empty():
		return _result(false, "Введите команду. Список команд: помощь.")

	var command := str(tokens[0]).to_lower()
	match command:
		"help", "помощь":
			return _result(true, "Команды: помощь, осмотреться, осмотреть <id_сущности>, перейти <id_локации>, взять <id_предмета>, использовать <id_предмета> на <id_цели>, решить <id_головоломки> <вариант>, действие <id_действия>, зацепки, инвентарь, состояние. Идентификаторы сущностей вводятся без перевода.")
		"look", "осмотреться":
			return _look()
		"inspect", "осмотреть":
			if tokens.size() < 2:
				return _result(false, "Формат: осмотреть <id_сущности>")
			return _inspect(str(tokens[1]))
		"move", "перейти":
			if tokens.size() < 2:
				return _result(false, "Формат: перейти <id_локации>")
			return _move(str(tokens[1]))
		"take", "взять", "забрать":
			if tokens.size() < 2:
				return _result(false, "Формат: взять <id_предмета>")
			return _execute_matching_action("take", str(tokens[1]), "", "")
		"use", "использовать":
			if tokens.size() < 4 or str(tokens[2]).to_lower() not in ["on", "на"]:
				return _result(false, "Формат: использовать <id_предмета> на <id_цели>")
			return _execute_matching_action("use", str(tokens[3]), str(tokens[1]), "")
		"solve", "решить":
			if tokens.size() < 3:
				return _result(false, "Формат: решить <id_головоломки> <вариант>")
			return _execute_matching_action("solve", str(tokens[1]), "", str(tokens[2]))
		"act", "действие":
			if tokens.size() < 2:
				return _result(false, "Формат: действие <id_действия>")
			return _execute_action(str(tokens[1]), {})
		"leads", "зацепки":
			return _leads()
		"inventory", "инвентарь":
			return _result(true, "Инвентарь: %s | Ресурсы: %s" % [str(state.inventory), str(state.resources)])
		"state", "состояние":
			return _result(true, "Текущая область: %s | Флаги: %s | Известные сущности: %s | Открытые двери: %s | Выполненные задачи: %s" % [state.current_location, str(state.flags), str(state.known_entities.keys()), str(state.opened_gates.keys()), str(state.completed_tasks.keys())])
		_:
			return _result(false, "Неизвестная команда. Введите «помощь», чтобы посмотреть список команд.")

func _look() -> Dictionary:
	if not model.is_spatialized():
		var available: Array[String] = []
		for entity: Dictionary in model.entities.values():
			if bool(entity.get("globally_inspectable", false)) and not state.is_entity_revealed(str(entity.get("id", ""))):
				available.append("%s (%s)" % [str(entity.get("name", entity.get("id", "?"))), str(entity.get("id", "?"))])
		return _result(true, "Модель без пространственного слоя. Известно: %s | Можно осмотреть: %s" % [str(state.known_entities.keys()), ", ".join(PackedStringArray(available))])

	var location: Dictionary = model.get_location(state.current_location)
	var visible_names: Array[String] = []
	var unexamined_names: Array[String] = []
	for entity: Dictionary in model.get_entities_at(state.current_location):
		var entity_id := str(entity.get("id", ""))
		var entity_name := "%s (%s)" % [str(entity.get("name", entity_id)), entity_id]
		if state.is_entity_revealed(entity_id):
			visible_names.append(entity_name)
		elif bool(entity.get("visible", true)):
			unexamined_names.append(entity_name)
	var exits: Array[String] = []
	for raw_connection: Variant in location.get("connections", []):
		var connection: Dictionary = {}
		if typeof(raw_connection) == TYPE_STRING:
			connection = {"to": str(raw_connection)}
		elif typeof(raw_connection) == TYPE_DICTIONARY:
			connection = raw_connection
		var destination := str(connection.get("to", ""))
		var gate_id := str(connection.get("gate_id", ""))
		if not gate_id.is_empty() and not state.is_gate_open(gate_id):
			exits.append("%s (закрыто: %s)" % [destination, gate_id])
		else:
			exits.append(destination)
	return _result(true, "%s | Известно: %s | Можно заметить: %s | Выходы: %s" % [str(location.get("name", state.current_location)), ", ".join(PackedStringArray(visible_names)), ", ".join(PackedStringArray(unexamined_names)), ", ".join(PackedStringArray(exits))])

func _inspect(entity_id: String) -> Dictionary:
	var entity := model.get_entity(entity_id)
	if entity.is_empty():
		return _result(false, "Неизвестная сущность: %s." % entity_id)
	var entity_location := str(entity.get("location_id", ""))
	var globally_inspectable := bool(entity.get("globally_inspectable", false))
	if entity_location.is_empty() and not globally_inspectable:
		return _result(false, "В текущем контексте нет источника информации о сущности %s." % entity_id)
	if not entity_location.is_empty() and model.is_spatialized() and entity_location != state.current_location:
		return _result(false, "Нельзя осмотреть %s из текущей области." % entity_id)
	if not bool(entity.get("visible", true)) and not globally_inspectable:
		return _result(false, "Сущность %s сейчас незаметна." % entity_id)
	state.reveal_entity(entity_id)
	for revealed_id: String in entity.get("reveals", []):
		state.reveal_entity(revealed_id)
	state.event_log.append({"type": "ENTITY_INSPECTED", "entity_id": entity_id})
	return _result(true, "Обнаружено: %s." % str(entity.get("name", entity_id)))

func _move(target_location: String) -> Dictionary:
	if not model.is_spatialized():
		return _result(false, "У этой модели нет пространственного слоя.")
	var connection := model.get_connection(state.current_location, target_location)
	if connection.is_empty():
		return _result(false, "Нет абстрактного перехода из %s в %s." % [state.current_location, target_location])
	var gate_id := str(connection.get("gate_id", ""))
	if not gate_id.is_empty() and not state.is_gate_open(gate_id):
		return _result(false, "Переход заблокирован: %s." % gate_id)
	state.enter_location(target_location, model)
	return _result(true, "Переход выполнен: %s." % str(model.get_location(target_location).get("name", target_location)))

func _execute_matching_action(verb: String, target_id: String, item_id: String, option: String) -> Dictionary:
	var found_match := false
	var last_failure := "Для цели %s не определено действие «%s»." % [target_id, verb]
	for action: Dictionary in model.actions.values():
		if str(action.get("verb", "")) != verb:
			continue
		if str(action.get("target_id", "")) != target_id:
			continue
		if verb == "use" and str(action.get("item_id", "")) != item_id:
			continue
		found_match = true
		var context: Dictionary = {}
		if not option.is_empty():
			context["option"] = option
		var result := _execute_action(str(action.get("id", "")), context)
		if bool(result.get("ok", false)):
			return result
		last_failure = str(result.get("message", last_failure))
	if found_match:
		return _result(false, last_failure)
	return _result(false, "Для цели %s не определено действие «%s»." % [target_id, verb])

func _execute_action(action_id: String, context: Dictionary) -> Dictionary:
	var result := ActionExecutor.execute(action_id, model, state, context)
	return _result(bool(result.get("ok", false)), str(result.get("message", "Действие не выполнено.")))

func _leads() -> Dictionary:
	var descriptions: Array[String] = []
	for entity: Dictionary in state.get_active_leads(model):
		descriptions.append(str(entity.get("name", entity.get("id", "Неизвестная зацепка"))))
	if descriptions.is_empty():
		return _result(true, "Активных зацепок нет.")
	return _result(true, "Активные зацепки (%d): %s" % [descriptions.size(), ", ".join(PackedStringArray(descriptions))])

func _result(ok: bool, message: String) -> Dictionary:
	return {"ok": ok, "message": message}
