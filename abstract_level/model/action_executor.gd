extends RefCounted
class_name ActionExecutor

static func execute(action_id: String, model: LevelModel, state: WorldState, context: Dictionary = {}) -> Dictionary:
	var action: Dictionary = model.get_action(action_id)
	if action.is_empty():
		return _failure("Неизвестное действие: %s." % action_id)
	if bool(action.get("one_shot", true)) and bool(state.completed_actions.get(action_id, false)):
		return _failure("Действие уже выполнено: %s." % action_id)

	var required_location := str(action.get("location_id", ""))
	if not required_location.is_empty() and state.current_location != required_location:
		return _failure("Это действие доступно только в области %s." % required_location)
	if str(action.get("verb", "")) == "use":
		var required_item := str(action.get("item_id", ""))
		if required_item.is_empty() or not state.has_item(required_item):
			return _failure("У вас нет необходимого предмета: %s." % required_item)

	var condition_result := ConditionEvaluator.evaluate(action.get("prerequisite", {}), state, model)
	if not bool(condition_result.get("ok", false)):
		return _failure(str(condition_result.get("reason", "Не выполнены предварительные условия.")))

	if str(action.get("verb", "")) == "solve":
		var allowed_options: Array = action.get("allowed_options", [])
		var selected_option := str(context.get("option", ""))
		if not allowed_options.is_empty() and not allowed_options.has(selected_option):
			return _failure("Неизвестный вариант решения: %s." % selected_option)

	var snapshot := state.to_dictionary()
	var raw_effects: Variant = action.get("effects", [])
	if typeof(raw_effects) != TYPE_ARRAY:
		return _failure("Список эффектов действия должен быть массивом (Array).")
	for raw_effect: Variant in raw_effects:
		if typeof(raw_effect) != TYPE_DICTIONARY:
			state.restore(snapshot)
			return _failure("Действие содержит некорректный эффект. Все изменения отменены.")
		var effect_result := _apply_effect(raw_effect, state, model, context)
		if not bool(effect_result.get("ok", false)):
			state.restore(snapshot)
			return _failure(str(effect_result.get("reason", "Эффект не выполнен. Все изменения отменены.")))

	state.completed_actions[action_id] = true
	state.event_log.append({"type": "ACTION_COMPLETED", "action_id": action_id})
	return {"ok": true, "message": str(action.get("success_message", "Действие выполнено: %s." % action_id)), "action_id": action_id}

static func _apply_effect(effect: Dictionary, state: WorldState, model: LevelModel, context: Dictionary) -> Dictionary:
	var op := str(effect.get("op", ""))
	match op:
		"REVEAL_ENTITY":
			var reveal_id := str(effect.get("entity_id", ""))
			if not model.has_entity(reveal_id):
				return _effect_failure("Нельзя раскрыть отсутствующую сущность: %s." % reveal_id)
			state.reveal_entity(reveal_id)
		"ADD_ITEM":
			var add_item_id := str(effect.get("item_id", ""))
			var add_item: Dictionary = model.get_entity(add_item_id)
			var add_amount := int(effect.get("amount", 1))
			if add_item.is_empty() or not str(add_item.get("type", "")).begins_with("item_") or add_amount <= 0:
				return _effect_failure("Нельзя добавить отсутствующую сущность, не являющуюся предметом, или некорректное количество: %s." % add_item_id)
			state.add_item(add_item_id, add_amount)
		"REMOVE_ITEM":
			var remove_item_id := str(effect.get("item_id", ""))
			var remove_item: Dictionary = model.get_entity(remove_item_id)
			var remove_amount := int(effect.get("amount", 1))
			if remove_item.is_empty() or not str(remove_item.get("type", "")).begins_with("item_"):
				return _effect_failure("Нельзя удалить отсутствующую сущность или сущность, не являющуюся предметом: %s." % remove_item_id)
			if not state.remove_item(remove_item_id, remove_amount):
				return _effect_failure("Недостаточное количество предмета: %s." % remove_item_id)
		"ADD_RESOURCE":
			var add_resource_id := str(effect.get("resource_id", ""))
			var add_resource_amount := float(effect.get("amount", 0.0))
			if add_resource_id.is_empty() or add_resource_amount <= 0.0:
				return _effect_failure("Нельзя добавить некорректное количество ресурса.")
			state.add_resource(add_resource_id, add_resource_amount)
		"REMOVE_RESOURCE":
			var resource_id := str(effect.get("resource_id", ""))
			var remove_resource_amount := float(effect.get("amount", 0.0))
			if not state.remove_resource(resource_id, remove_resource_amount):
				return _effect_failure("Недостаточно ресурса: %s." % resource_id)
		"SET_FLAG":
			var flag_id := str(effect.get("flag_id", ""))
			if flag_id.is_empty():
				return _effect_failure("Оператор SET_FLAG требует непустой flag_id.")
			state.flags[flag_id] = effect.get("value", true)
		"COMPLETE_TASK":
			var task_id := str(effect.get("task_id", ""))
			var task: Dictionary = model.get_entity(task_id)
			if task.is_empty() or not ["task", "objective"].has(str(task.get("type", ""))):
				return _effect_failure("Нельзя завершить отсутствующую сущность или сущность, не являющуюся задачей: %s." % task_id)
			state.completed_tasks[task_id] = true
		"OPEN_GATE":
			var gate_id := str(effect.get("gate_id", ""))
			var gate: Dictionary = model.get_entity(gate_id)
			if gate.is_empty() or str(gate.get("type", "")) != "gate":
				return _effect_failure("Нельзя открыть отсутствующую сущность или сущность, не являющуюся замком: %s." % gate_id)
			state.opened_gates[gate_id] = true
		"RESOLVE_THREAT":
			var threat_id := str(effect.get("threat_id", ""))
			var threat: Dictionary = model.get_entity(threat_id)
			if threat.is_empty() or str(threat.get("type", "")) != "threat":
				return _effect_failure("Нельзя устранить отсутствующую сущность или сущность, не являющуюся угрозой: %s." % threat_id)
			state.resolved_threats[threat_id] = true
		"SET_CHOICE":
			var choice_id := str(effect.get("choice_id", ""))
			if choice_id.is_empty():
				return _effect_failure("Оператор SET_CHOICE требует непустой choice_id.")
			state.choices[choice_id] = effect.get("value", context.get("option", ""))
		"SET_ENTITY_STATE":
			var entity_id := str(effect.get("entity_id", ""))
			if not model.has_entity(entity_id):
				return _effect_failure("Нельзя изменить состояние отсутствующей сущности: %s." % entity_id)
			state.entity_states[entity_id] = effect.get("value", "changed")
		"TRIGGER_EVENT":
			var event_id := str(effect.get("event_id", ""))
			var event_entity: Dictionary = model.get_entity(event_id)
			if event_entity.is_empty() or str(event_entity.get("type", "")) != "event":
				return _effect_failure("Нельзя вызвать отсутствующую сущность или сущность, не являющуюся событием: %s." % event_id)
			state.triggered_events[event_id] = true
		_:
			return _effect_failure("Неизвестный оператор эффекта: %s." % op)
	return {"ok": true, "reason": ""}

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "message": message}

static func _effect_failure(message: String) -> Dictionary:
	return {"ok": false, "reason": message}
