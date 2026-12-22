extends RefCounted
class_name LevelValidator

const LevelMetricsAnalyzerScript = preload("res://abstract_level/analysis/level_metrics_analyzer.gd")

static func validate(model: LevelModel, max_states: int = 10000, cancellation_token: Variant = null) -> Dictionary:
	if _is_cancelled(cancellation_token):
		return _cancelled_report([], {"status": "CANCELLED", "explored_states": 0, "reason": "Проверка отменена до начала перебора."})
	var issues: Array = model.validate_structure()
	if _is_cancelled(cancellation_token):
		return _cancelled_report(issues, {"status": "CANCELLED", "explored_states": 0, "reason": "Проверка отменена во время структурной проверки."})
	issues.append_array(model.survival.validate_structure(model))
	if _is_cancelled(cancellation_token):
		return _cancelled_report(issues, {"status": "CANCELLED", "explored_states": 0, "reason": "Проверка отменена во время проверки survival-слоя."})
	_check_unlock_relations(model, issues)
	if _is_cancelled(cancellation_token):
		return _cancelled_report(issues, {"status": "CANCELLED", "explored_states": 0, "reason": "Проверка отменена во время проверки связей ключей и замков."})

	var has_structural_error := _has_errors(issues)
	var reachability: Dictionary
	if has_structural_error:
		reachability = {"status": "SKIPPED_INVALID_MODEL", "explored_states": 0, "reason": "Проверка достижимости пропущена: сначала необходимо исправить структурные ошибки."}
	else:
		reachability = ReachabilitySolver.solve(model, max_states, cancellation_token)
	if str(reachability.get("status", "")) == "CANCELLED":
		return _cancelled_report(issues, reachability)
	match str(reachability.get("status", "")):
		"NO_GOAL":
			issues.append(_issue("ERROR", "GOAL_NOT_DEFINED", str(reachability.get("reason", "Цель не задана.")), []))
		"UNREACHABLE":
			issues.append(_issue("ERROR", "GOAL_UNREACHABLE", str(reachability.get("reason", "Цель недостижима.")), model.goal_entity_ids))
		"SOFTLOCKS_FOUND":
			for softlock: Dictionary in reachability.get("softlocks", []):
				var chain: Array = softlock.get("action_chain", [])
				issues.append(_issue("ERROR", "SOFTLOCK_DEAD_END", "После последовательности [%s] цель становится недостижимой." % " → ".join(PackedStringArray(chain)), []))
		"INCONCLUSIVE":
			issues.append(_issue("WARNING", "REACHABILITY_INCONCLUSIVE", str(reachability.get("reason", "Не удалось полностью проверить достижимость.")), []))

	if reachability.has("_states"):
		if _check_key_reveal_policies(model, reachability, issues, cancellation_token):
			return _cancelled_report(issues, {"status": "CANCELLED", "explored_states": int(reachability.get("explored_states", 0)), "reason": "Проверка отменена во время анализа D01."})
	if _is_cancelled(cancellation_token):
		return _cancelled_report(issues, {"status": "CANCELLED", "explored_states": int(reachability.get("explored_states", 0)), "reason": "Проверка отменена перед формированием отчёта."})
	var tension_report := _build_tension_report(model, issues)
	if _is_cancelled(cancellation_token):
		return _cancelled_report(issues, {"status": "CANCELLED", "explored_states": int(reachability.get("explored_states", 0)), "reason": "Проверка отменена во время формирования отчёта."})
	var structure_metrics: Dictionary
	if has_structural_error:
		structure_metrics = {"status": "SKIPPED_INVALID_MODEL", "reason": "Анализ структуры пропущен: сначала необходимо исправить структурные ошибки."}
	else:
		structure_metrics = LevelMetricsAnalyzerScript.analyze(model, reachability)
	if _is_cancelled(cancellation_token):
		return _cancelled_report(issues, {"status": "CANCELLED", "explored_states": int(reachability.get("explored_states", 0)), "reason": "Проверка отменена во время анализа структуры уровня."})

	var error_count := 0
	var warning_count := 0
	for issue: Dictionary in issues:
		if str(issue.get("severity", "")) == "ERROR":
			error_count += 1
		elif str(issue.get("severity", "")) == "WARNING":
			warning_count += 1
	var inconclusive := str(reachability.get("status", "")) == "INCONCLUSIVE"
	return {
		"valid": error_count == 0 and not inconclusive,
		"status": "INCONCLUSIVE" if inconclusive else ("INVALID" if error_count > 0 else "VALID"),
		"error_count": error_count,
		"warning_count": warning_count,
		"issues": issues,
		"reachability": reachability,
		"metrics": reachability.get("metrics", {}),
		"structure_metrics": structure_metrics,
		"tension_report": tension_report
	}

static func _check_unlock_relations(model: LevelModel, issues: Array) -> void:
	var action_pairs: Dictionary = {}
	for action_id: String in model.actions:
		var action: Dictionary = model.get_action(action_id)
		var key_id := str(action.get("item_id", ""))
		if key_id.is_empty() or str(model.get_entity(key_id).get("type", "")) != "item_key":
			continue
		var raw_effects: Variant = action.get("effects", [])
		if typeof(raw_effects) != TYPE_ARRAY:
			continue
		for effect: Variant in raw_effects:
			if typeof(effect) != TYPE_DICTIONARY or str(effect.get("op", "")) != "OPEN_GATE":
				continue
			var gate_id := str(effect.get("gate_id", ""))
			if gate_id.is_empty():
				continue
			var pair := "%s|%s" % [key_id, gate_id]
			var gate: Dictionary = model.get_entity(gate_id)
			var policy := str(action.get("reveal_policy", gate.get("reveal_policy", "")))
			var raw_target: Variant = action.get("reveal_target", gate.get("reveal_target", 1.0))
			var target := 1.0
			if policy == "probable":
				if not (typeof(raw_target) in [TYPE_INT, TYPE_FLOAT]):
					issues.append(_issue("ERROR", "D01_TARGET_INVALID", "reveal_target для пары %s / %s должен быть числом от 0 до 1." % [key_id, gate_id], [key_id, gate_id]))
				else:
					target = float(raw_target)
			if action_pairs.has(pair):
				var existing_pair: Dictionary = action_pairs[pair]
				if str(existing_pair.get("policy", "")) != policy or float(existing_pair.get("target", 1.0)) != target:
					issues.append(_issue("ERROR", "D01_POLICY_CONFLICT", "Действия для пары %s / %s задают разные политики D01." % [key_id, gate_id], [key_id, gate_id]))
			else:
				action_pairs[pair] = {"key_id": key_id, "gate_id": gate_id, "action_id": action_id, "policy": policy, "target": target}
	if model.relations.is_empty():
		return
	var relation_pairs: Dictionary = {}
	for raw_relation: Variant in model.relations:
		if typeof(raw_relation) != TYPE_DICTIONARY:
			continue
		var relation: Dictionary = raw_relation
		if str(relation.get("type", "")) != "unlocks":
			continue
		var key_id := str(relation.get("source", ""))
		var gate_id := str(relation.get("target", ""))
		if str(model.get_entity(key_id).get("type", "")) != "item_key" or str(model.get_entity(gate_id).get("type", "")) != "gate":
			continue
		var pair := "%s|%s" % [key_id, gate_id]
		relation_pairs[pair] = true
		if not action_pairs.has(pair):
			issues.append(_issue("ERROR", "D01_RELATION_WITHOUT_ACTION", "Связь unlocks %s → %s не подтверждается действием с эффектом OPEN_GATE." % [key_id, gate_id], [key_id, gate_id]))
	for pair: String in action_pairs:
		if not relation_pairs.has(pair):
			var pair_data: Dictionary = action_pairs[pair]
			issues.append(_issue("ERROR", "D01_ACTION_WITHOUT_RELATION", "Действие %s открывает замок ключом %s, но соответствующая связь unlocks отсутствует." % [pair_data.action_id, pair_data.key_id], [pair_data.key_id, pair_data.gate_id]))

static func _check_key_reveal_policies(model: LevelModel, reachability: Dictionary, issues: Array, cancellation_token: Variant = null) -> bool:
	var states: Array = reachability.get("_states", [])
	for raw_pair: Variant in _get_action_key_pairs(model):
		if _is_cancelled(cancellation_token):
			return true
		var pair: Dictionary = raw_pair
		var key_id := str(pair.get("key_id", ""))
		var gate_id := str(pair.get("gate_id", ""))
		var policy := str(pair.get("policy", ""))
		var target := float(pair.get("target", 1.0))
		if policy == "ignore":
			continue
		if not ["guaranteed", "probable"].has(policy):
			issues.append(_issue("ERROR", "D01_POLICY_INVALID", "Для пары ключ–замок %s / %s нужно явно задать reveal_policy: guaranteed, probable или ignore." % [key_id, gate_id], [key_id, gate_id]))
			continue
		if policy == "guaranteed":
			for state_index in range(states.size()):
				if (state_index % 64) == 0 and _is_cancelled(cancellation_token):
					return true
				var state: QuestState = states[state_index]
				if state.has_item(key_id) and not state.is_entity_revealed(gate_id):
					issues.append(_issue("ERROR", "D01_GUARANTEED_ORDER_VIOLATION", "Существует достижимое состояние, в котором ключ %s уже получен, а замок %s ещё не раскрыт." % [key_id, gate_id], [key_id, gate_id]))
					break
		elif policy == "probable":
			if target < 0.0 or target > 1.0:
				issues.append(_issue("ERROR", "D01_TARGET_INVALID", "Целевая вероятность D01 для пары %s / %s должна быть от 0 до 1." % [key_id, gate_id], [key_id, gate_id]))
				continue
			var sample := ReachabilitySolver.estimate_key_order_probability_from_graph(reachability, key_id, gate_id, model.seed, 1000, cancellation_token)
			if str(sample.get("status", "")) == "CANCELLED":
				return true
			if str(sample.get("status", "")) != "SAMPLED":
				issues.append(_issue("WARNING", "D01_PROBABILITY_NOT_MEASURED", "Не удалось получить выборку прохождений для пары %s / %s." % [key_id, gate_id], [key_id, gate_id]))
			elif float(sample.get("probability", 0.0)) < target:
				issues.append(_issue("WARNING", "D01_PROBABILITY_BELOW_TARGET", "Порядок раскрытия для %s / %s соблюдается в %.1f%% выборки, целевое значение %.1f%% (seed %d, %d прохождений)." % [key_id, gate_id, float(sample.probability) * 100.0, target * 100.0, int(sample.seed), int(sample.samples)], [key_id, gate_id]))
	return false

static func _get_action_key_pairs(model: LevelModel) -> Array:
	var result_by_pair: Dictionary = {}
	for action_id: String in model.actions:
		var action: Dictionary = model.get_action(action_id)
		var key_id := str(action.get("item_id", ""))
		if key_id.is_empty() or str(model.get_entity(key_id).get("type", "")) != "item_key":
			continue
		var raw_effects: Variant = action.get("effects", [])
		if typeof(raw_effects) != TYPE_ARRAY:
			continue
		for effect: Variant in raw_effects:
			if typeof(effect) != TYPE_DICTIONARY or str(effect.get("op", "")) != "OPEN_GATE":
				continue
			var gate_id := str(effect.get("gate_id", ""))
			if gate_id.is_empty():
				continue
			var gate: Dictionary = model.get_entity(gate_id)
			var pair := "%s|%s" % [key_id, gate_id]
			result_by_pair[pair] = {"key_id": key_id, "gate_id": gate_id, "policy": str(action.get("reveal_policy", gate.get("reveal_policy", ""))), "target": float(action.get("reveal_target", gate.get("reveal_target", 1.0)))}
	return result_by_pair.values()

static func _build_tension_report(model: LevelModel, issues: Array) -> Dictionary:
	var report: Dictionary = {"expected_length_actions": model.expected_length_actions, "segments": []}
	var channels_value: Variant = model.tension_budget.get("channels", [])
	var channels: Array = channels_value if typeof(channels_value) == TYPE_ARRAY else []
	var segments_value: Variant = model.tension_budget.get("segments", [])
	var segments: Array = segments_value if typeof(segments_value) == TYPE_ARRAY else []
	var segment_lookup: Dictionary = {}
	for segment: Variant in segments:
		if typeof(segment) == TYPE_DICTIONARY:
			segment_lookup[str(segment.get("id", ""))] = segment
	for segment_id: String in segment_lookup:
		var segment: Dictionary = segment_lookup[segment_id]
		var target_value: Variant = segment.get("budget", {})
		var target: Dictionary = target_value if typeof(target_value) == TYPE_DICTIONARY else {}
		var quest_used: Dictionary = {}
		var slot_used: Dictionary = {}
		var resource_delta: Dictionary = {}
		var expected_actions := 0.0
		var threat_peak := 0.0
		for channel: Variant in channels:
			quest_used[str(channel)] = 0.0
			slot_used[str(channel)] = 0.0
		for action: Dictionary in model.actions.values():
			if str(action.get("segment_id", "")) == segment_id:
				var action_metrics_value: Variant = action.get("metrics", {})
				var action_metrics: Dictionary = action_metrics_value if typeof(action_metrics_value) == TYPE_DICTIONARY else {}
				_add_intensity(quest_used, action_metrics.get("intensity", {}), channels)
				expected_actions += float(action_metrics.get("expected_actions", 0.0))
				threat_peak = maxf(threat_peak, float(action_metrics.get("threat", 0.0)))
				_collect_resource_delta(resource_delta, action, model)
		for location_value: Variant in model.locations.values():
			if typeof(location_value) != TYPE_DICTIONARY:
				continue
			var location: Dictionary = location_value
			for connection: Variant in location.get("connections", []):
				if typeof(connection) == TYPE_DICTIONARY and str(connection.get("segment_id", "")) == segment_id:
					var transition_metrics_value: Variant = connection.get("metrics", {})
					var transition_metrics: Dictionary = transition_metrics_value if typeof(transition_metrics_value) == TYPE_DICTIONARY else {}
					_add_intensity(quest_used, transition_metrics.get("intensity", {}), channels)
					expected_actions += float(transition_metrics.get("expected_actions", 0.0))
					threat_peak = maxf(threat_peak, float(transition_metrics.get("threat", 0.0)))
		for placement: Variant in model.survival.placements:
			if typeof(placement) != TYPE_DICTIONARY:
				continue
			var placement_slot_id := str(placement.get("slot_id", ""))
			var slot_segment := ""
			for slot_value: Variant in model.reserve_slots:
				if typeof(slot_value) != TYPE_DICTIONARY:
					continue
				var slot: Dictionary = slot_value
				if str(slot.get("id", "")) == placement_slot_id:
					slot_segment = str(slot.get("segment_id", ""))
					break
			if slot_segment == segment_id:
				_add_intensity(slot_used, placement.get("intensity", {}), channels)
		var remaining: Dictionary = {}
		for channel: Variant in channels:
			remaining[str(channel)] = float(target.get(str(channel), 0.0)) - float(quest_used[str(channel)])
			var total := float(quest_used[str(channel)]) + float(slot_used[str(channel)])
			if total > float(target.get(str(channel), 0.0)):
				issues.append(_issue("WARNING", "TENSION_BUDGET_EXCEEDED", "Отрезок %s превышает бюджет канала %s: %.2f / %.2f (квест %.2f, слоты %.2f)." % [segment_id, channel, total, float(target.get(str(channel), 0.0)), float(quest_used[str(channel)]), float(slot_used[str(channel)])], []))
		report.segments.append({"segment_id": segment_id, "target": target.duplicate(true), "quest_occupied": quest_used, "remaining_after_quest": remaining, "slots_occupied": slot_used, "resource_delta_from_effects": resource_delta, "declared_action_weight": expected_actions, "threat_peak": threat_peak})
	return report

static func _collect_resource_delta(destination: Dictionary, action: Dictionary, model: LevelModel) -> void:
	var raw_effects: Variant = action.get("effects", [])
	if typeof(raw_effects) != TYPE_ARRAY:
		return
	for raw_effect: Variant in raw_effects:
		if typeof(raw_effect) != TYPE_DICTIONARY:
			continue
		var effect: Dictionary = raw_effect
		var op := str(effect.get("op", ""))
		var resource_id := ""
		var amount := float(effect.get("amount", 1.0 if op in ["ADD_ITEM", "REMOVE_ITEM"] else 0.0))
		if op == "ADD_RESOURCE":
			resource_id = str(effect.get("resource_id", ""))
		elif op == "REMOVE_RESOURCE":
			resource_id = str(effect.get("resource_id", ""))
			amount = -amount
		elif op == "ADD_ITEM":
			var item_id := str(effect.get("item_id", ""))
			if str(model.get_entity(item_id).get("type", "")) == "item_resource":
				resource_id = item_id
		elif op == "REMOVE_ITEM":
			var item_id := str(effect.get("item_id", ""))
			if str(model.get_entity(item_id).get("type", "")) == "item_resource":
				resource_id = item_id
				amount = -amount
		if not resource_id.is_empty():
			destination[resource_id] = float(destination.get(resource_id, 0.0)) + amount

static func _add_intensity(destination: Dictionary, source: Variant, channels: Array) -> void:
	if typeof(source) != TYPE_DICTIONARY:
		return
	for channel: Variant in channels:
		destination[str(channel)] = float(destination.get(str(channel), 0.0)) + float(source.get(str(channel), 0.0))

static func _has_errors(issues: Array) -> bool:
	for issue: Dictionary in issues:
		if str(issue.get("severity", "")) == "ERROR":
			return true
	return false

static func _issue(severity: String, code: String, message: String, entity_ids: Array) -> Dictionary:
	return {"severity": severity, "code": code, "message": message, "entity_ids": entity_ids}

static func _is_cancelled(cancellation_token: Variant) -> bool:
	if cancellation_token == null:
		return false
	return bool(cancellation_token.call("is_cancelled"))

static func _cancelled_report(issues: Array, reachability: Dictionary) -> Dictionary:
	return {
		"valid": false,
		"status": "CANCELLED",
		"cancelled": true,
		"error_count": 0,
		"warning_count": 0,
		"issues": issues,
		"reachability": reachability,
		"metrics": {},
		"structure_metrics": {},
		"tension_report": {},
		"reason": str(reachability.get("reason", "Проверка отменена пользователем."))
	}
