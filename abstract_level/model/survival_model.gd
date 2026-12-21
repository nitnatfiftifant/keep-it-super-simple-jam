extends RefCounted
class_name SurvivalModel

var threats: Array = []
var resources: Array = []
var healing: Array = []
var encounters: Array = []
var saves: Array = []
var placements: Array = []
var source_issues: Array = []

static func from_dictionary(data: Dictionary) -> SurvivalModel:
	var model := SurvivalModel.new()
	for field_name: String in ["threats", "resources", "healing", "encounters", "saves", "placements"]:
		var value: Variant = data.get(field_name, [])
		if typeof(value) != TYPE_ARRAY:
			model.source_issues.append({"severity": "ERROR", "code": "SURVIVAL_FIELD_INVALID", "message": "Поле survival.%s должно быть списком." % field_name})
			continue
		match field_name:
			"threats": model.threats = value.duplicate(true)
			"resources": model.resources = value.duplicate(true)
			"healing": model.healing = value.duplicate(true)
			"encounters": model.encounters = value.duplicate(true)
			"saves": model.saves = value.duplicate(true)
			"placements": model.placements = value.duplicate(true)
	return model

func validate_structure(quest: QuestModel) -> Array:
	var issues: Array = source_issues.duplicate(true)
	var slot_by_id: Dictionary = {}
	for slot_value: Variant in quest.reserve_slots:
		if typeof(slot_value) == TYPE_DICTIONARY:
			var slot: Dictionary = slot_value
			slot_by_id[str(slot.get("id", ""))] = slot
	var ids: Dictionary = {}
	for collection_name: String in ["threats", "resources", "healing", "encounters", "saves"]:
		var collection: Array = get_field(collection_name)
		for entry: Variant in collection:
			if typeof(entry) != TYPE_DICTIONARY:
				issues.append(_issue("ERROR", "SURVIVAL_ENTRY_INVALID", "Запись survival.%s должна быть словарём." % collection_name))
				continue
			var item: Dictionary = entry
			var entry_id := str(item.get("id", ""))
			if entry_id.is_empty():
				issues.append(_issue("ERROR", "SURVIVAL_ID_MISSING", "Запись survival.%s не содержит id." % collection_name))
			elif ids.has(entry_id):
				issues.append(_issue("ERROR", "SURVIVAL_ID_DUPLICATE", "Повторяется ID survival-содержимого: %s." % entry_id))
			else:
				ids[entry_id] = true
			if item.has("prerequisite") or item.has("conditions") or item.has("effects") or item.has("quest_effects"):
				issues.append(_issue("ERROR", "SURVIVAL_MUTATES_QUEST", "Элемент %s содержит условия или эффекты, которые не должны менять квестовый слой." % entry_id))
			var quest_refs: Variant = item.get("quest_refs", [])
			if typeof(quest_refs) != TYPE_ARRAY:
				issues.append(_issue("ERROR", "SURVIVAL_QUEST_REFS_INVALID", "Поле quest_refs элемента %s должно быть списком ID." % entry_id))
			else:
				for quest_ref: Variant in quest_refs:
					if not quest.has_entity(str(quest_ref)) and not quest.actions.has(str(quest_ref)):
						issues.append(_issue("ERROR", "SURVIVAL_QUEST_REFERENCE_MISSING", "Элемент %s ссылается на отсутствующий квестовый ID %s." % [entry_id, quest_ref]))
	var placement_ids: Dictionary = {}
	var channels_value: Variant = quest.tension_budget.get("channels", [])
	var channels: Array = channels_value if typeof(channels_value) == TYPE_ARRAY else []
	for placement: Variant in placements:
		if typeof(placement) != TYPE_DICTIONARY:
			issues.append(_issue("ERROR", "SURVIVAL_PLACEMENT_INVALID", "Размещение survival-слоя должно быть словарём."))
			continue
		var placement_id := str(placement.get("id", ""))
		if placement_id.is_empty() or placement_ids.has(placement_id):
			issues.append(_issue("ERROR", "SURVIVAL_PLACEMENT_ID_INVALID", "Размещение должно иметь уникальный непустой id."))
		else:
			placement_ids[placement_id] = true
		var slot_id := str(placement.get("slot_id", ""))
		if not slot_by_id.has(slot_id):
			issues.append(_issue("ERROR", "SURVIVAL_SLOT_MISSING", "Размещение ссылается на отсутствующий резервный слот %s." % slot_id))
		if placement.has("prerequisite") or placement.has("effects") or placement.has("quest_effects"):
			issues.append(_issue("ERROR", "SURVIVAL_MUTATES_QUEST", "Размещение %s пытается изменить квестовые условия или эффекты." % str(placement.get("id", "?"))))
		var placement_intensity: Variant = placement.get("intensity", {})
		if typeof(placement_intensity) != TYPE_DICTIONARY:
			issues.append(_issue("ERROR", "SURVIVAL_PLACEMENT_INTENSITY_INVALID", "Размещение %s должно содержать intensity-словарь." % placement_id))
		else:
			for channel: Variant in placement_intensity.keys():
				if not channels.has(str(channel)) or not (typeof(placement_intensity[channel]) in [TYPE_INT, TYPE_FLOAT]) or float(placement_intensity[channel]) < 0.0 or float(placement_intensity[channel]) > 10.0:
					issues.append(_issue("ERROR", "SURVIVAL_PLACEMENT_INTENSITY_INVALID", "Размещение %s содержит неизвестный канал или некорректное значение интенсивности." % placement_id))
		var placement_refs: Variant = placement.get("quest_refs", [])
		if typeof(placement_refs) != TYPE_ARRAY:
			issues.append(_issue("ERROR", "SURVIVAL_QUEST_REFS_INVALID", "Поле quest_refs размещения %s должно быть списком ID." % placement_id))
		else:
			for quest_ref: Variant in placement_refs:
				if not quest.has_entity(str(quest_ref)) and not quest.actions.has(str(quest_ref)):
					issues.append(_issue("ERROR", "SURVIVAL_QUEST_REFERENCE_MISSING", "Размещение ссылается на отсутствующий квестовый ID %s." % quest_ref))
	var occupancy: Dictionary = {}
	for placement: Variant in placements:
		if typeof(placement) != TYPE_DICTIONARY:
			continue
		var slot_id := str(placement.get("slot_id", ""))
		occupancy[slot_id] = int(occupancy.get(slot_id, 0)) + 1
	for slot_id: String in occupancy:
		if not slot_by_id.has(slot_id):
			continue
		var limit := int(slot_by_id[slot_id].get("limit", 1))
		if occupancy[slot_id] > limit:
			issues.append(_issue("ERROR", "SURVIVAL_SLOT_LIMIT_EXCEEDED", "Резервный слот %s заполнен сверх лимита: %d / %d." % [slot_id, occupancy[slot_id], limit]))
	var survival_resource_ids: Dictionary = {}
	for resource: Variant in resources:
		if typeof(resource) == TYPE_DICTIONARY:
			survival_resource_ids[str(resource.get("id", ""))] = true
	for healing_item: Variant in healing:
		if typeof(healing_item) == TYPE_DICTIONARY:
			survival_resource_ids[str(healing_item.get("id", ""))] = true
	for action_id: String in quest.actions:
		var action: Dictionary = quest.actions[action_id]
		var required_item_id := str(action.get("item_id", ""))
		if not required_item_id.is_empty() and survival_resource_ids.has(required_item_id):
			issues.append(_issue("ERROR", "SURVIVAL_RESOURCE_USED_BY_QUEST", "Квестовое действие %s требует survival-ресурс %s. Перенесите ресурс в квестовый слой." % [action_id, required_item_id]))
		_check_quest_resource_refs(action.get("prerequisite", {}), survival_resource_ids, "action:%s" % action_id, issues)
		var effects: Variant = action.get("effects", [])
		if typeof(effects) == TYPE_ARRAY:
			for effect: Variant in effects:
				if typeof(effect) != TYPE_DICTIONARY:
					continue
				var op := str(effect.get("op", ""))
				var resource_id := str(effect.get("resource_id", "")) if op in ["ADD_RESOURCE", "REMOVE_RESOURCE"] else ""
				if op in ["ADD_ITEM", "REMOVE_ITEM"]:
					resource_id = str(effect.get("item_id", ""))
				if not resource_id.is_empty() and survival_resource_ids.has(resource_id):
					issues.append(_issue("ERROR", "SURVIVAL_RESOURCE_USED_BY_QUEST", "Квестовое действие %s зависит от survival-ресурса %s. Перенесите ресурс в квестовый слой." % [action_id, resource_id]))
	return issues

func _check_quest_resource_refs(condition: Variant, survival_resource_ids: Dictionary, owner: String, issues: Array) -> void:
	if typeof(condition) != TYPE_DICTIONARY:
		return
	var expression: Dictionary = condition
	var op := str(expression.get("op", ""))
	var resource_id := str(expression.get("resource_id", "")) if op == "RESOURCE_AT_LEAST" else (str(expression.get("item_id", "")) if op == "HAS_ITEM" else "")
	if not resource_id.is_empty() and survival_resource_ids.has(resource_id):
		issues.append(_issue("ERROR", "SURVIVAL_RESOURCE_USED_BY_QUEST", "%s зависит от survival-ресурса %s. Перенесите ресурс в квестовый слой." % [owner, resource_id]))
	var children: Variant = expression.get("children", [])
	if typeof(children) == TYPE_ARRAY:
		for child: Variant in children:
			_check_quest_resource_refs(child, survival_resource_ids, owner, issues)
	if expression.has("child"):
		_check_quest_resource_refs(expression["child"], survival_resource_ids, owner, issues)

func get_field(field_name: String) -> Array:
	match field_name:
		"threats": return threats
		"resources": return resources
		"healing": return healing
		"encounters": return encounters
		"saves": return saves
	return []

func _issue(severity: String, code: String, message: String) -> Dictionary:
	return {"severity": severity, "code": code, "message": message}
