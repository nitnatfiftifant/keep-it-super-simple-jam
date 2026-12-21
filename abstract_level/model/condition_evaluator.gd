extends RefCounted
class_name ConditionEvaluator

static func evaluate(condition: Variant, state: WorldState, model: LevelModel) -> Dictionary:
	if condition == null:
		return {"ok": true, "reason": ""}
	if typeof(condition) != TYPE_DICTIONARY:
		return {"ok": false, "invalid": true, "reason": "Условие должно быть словарём условий."}
	if condition.is_empty():
		return {"ok": true, "reason": ""}
	var expr: Dictionary = condition
	var op := str(expr.get("op", ""))

	match op:
		"ALL":
			var children: Array = expr.get("children", [])
			for child: Variant in children:
				var child_result := evaluate(child, state, model)
				if bool(child_result.get("invalid", false)):
					return child_result
				if not bool(child_result.get("ok", false)):
					return {"ok": false, "reason": str(child_result.get("reason", "Не выполнено одно или несколько обязательных условий (AND)."))}
			return {"ok": true, "reason": ""}
		"ANY":
			var any_children: Array = expr.get("children", [])
			var failures: Array[String] = []
			for child: Variant in any_children:
				var any_result := evaluate(child, state, model)
				if bool(any_result.get("invalid", false)):
					return any_result
				if bool(any_result.get("ok", false)):
					return {"ok": true, "reason": ""}
				failures.append(str(any_result.get("reason", "Условие не выполнено")))
			return {"ok": false, "reason": "Ни один альтернативный вариант недоступен. " + "; ".join(PackedStringArray(failures))}
		"NOT":
			var child_expr: Variant = expr.get("child", {})
			var not_result := evaluate(child_expr, state, model)
			if bool(not_result.get("invalid", false)):
				return not_result
			if bool(not_result.get("ok", false)):
				return {"ok": false, "reason": "Отрицательное условие (NOT) сейчас истинно."}
			return {"ok": true, "reason": ""}
		"HAS_ITEM":
			var item_id := str(expr.get("item_id", ""))
			var amount := int(expr.get("amount", 1))
			if state.has_item(item_id, amount):
				return {"ok": true, "reason": ""}
			return {"ok": false, "reason": "Требуется предмет: %s (количество: %d)." % [item_id, amount]}
		"FLAG":
			var flag_id := str(expr.get("flag_id", ""))
			var expected: Variant = expr.get("equals", true)
			if state.flags.get(flag_id, false) == expected:
				return {"ok": true, "reason": ""}
			return {"ok": false, "reason": "Требуется флаг %s = %s." % [flag_id, str(expected)]}
		"ENTITY_REVEALED":
			var entity_id := str(expr.get("entity_id", ""))
			if state.is_entity_revealed(entity_id):
				return {"ok": true, "reason": ""}
			return {"ok": false, "reason": "Вы ещё не обнаружили: %s." % entity_id}
		"TASK_COMPLETED":
			var task_id := str(expr.get("task_id", ""))
			if bool(state.completed_tasks.get(task_id, false)):
				return {"ok": true, "reason": ""}
			return {"ok": false, "reason": "Задача ещё не выполнена: %s." % task_id}
		"GATE_OPEN":
			var gate_id := str(expr.get("gate_id", ""))
			if state.is_gate_open(gate_id):
				return {"ok": true, "reason": ""}
			return {"ok": false, "reason": "Дверь всё ещё закрыта: %s." % gate_id}
		"THREAT_RESOLVED":
			var threat_id := str(expr.get("threat_id", ""))
			if bool(state.resolved_threats.get(threat_id, false)):
				return {"ok": true, "reason": ""}
			return {"ok": false, "reason": "Угроза всё ещё активна: %s." % threat_id}
		"AT_LOCATION":
			var location_id := str(expr.get("location_id", ""))
			if state.current_location == location_id:
				return {"ok": true, "reason": ""}
			return {"ok": false, "reason": "Нужно находиться в области: %s." % location_id}
		"RESOURCE_AT_LEAST":
			var resource_id := str(expr.get("resource_id", ""))
			var amount := float(expr.get("amount", 0.0))
			if float(state.resources.get(resource_id, 0.0)) >= amount:
				return {"ok": true, "reason": ""}
			return {"ok": false, "reason": "Требуется не менее %s единиц ресурса %s." % [str(amount), resource_id]}
		"CHOICE":
			var choice_id := str(expr.get("choice_id", ""))
			var expected_choice: Variant = expr.get("value", null)
			if state.choices.get(choice_id, null) == expected_choice:
				return {"ok": true, "reason": ""}
			return {"ok": false, "reason": "Не выбран обязательный вариант: %s." % choice_id}
		"ACTION_COMPLETED":
			var action_id := str(expr.get("action_id", ""))
			if bool(state.completed_actions.get(action_id, false)):
				return {"ok": true, "reason": ""}
			return {"ok": false, "reason": "Действие ещё не выполнено: %s." % action_id}
		_:
			return {"ok": false, "invalid": true, "reason": "Неизвестный оператор условия: %s." % op}
