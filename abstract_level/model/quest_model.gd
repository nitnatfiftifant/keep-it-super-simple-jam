extends RefCounted
class_name QuestModel

const CONDITION_OPERATORS := ["ALL", "ANY", "NOT", "HAS_ITEM", "FLAG", "ENTITY_REVEALED", "TASK_COMPLETED", "GATE_OPEN", "AT_LOCATION", "RESOURCE_AT_LEAST", "CHOICE", "ACTION_COMPLETED"]
const EFFECT_OPERATORS := ["REVEAL_ENTITY", "ADD_ITEM", "REMOVE_ITEM", "ADD_RESOURCE", "REMOVE_RESOURCE", "SET_FLAG", "COMPLETE_TASK", "OPEN_GATE", "SET_CHOICE", "SET_ENTITY_STATE", "TRIGGER_EVENT"]

var level_id: String = ""
var display_name: String = ""
var schema_version: int = 1
var seed: int = 0
var profile_id: String = ""
var start_location_id: String = ""
var goal_entity_ids: Array = []
var goal_mode: String = "ALL"
var entities: Dictionary = {}
var actions: Dictionary = {}
var locations: Dictionary = {}
var relations: Array = []
var beats: Array = []
var reserve_slots: Array = []
var tension_budget: Dictionary = {}
var expected_length_actions: int = 0
var state_flags: Array = []
var metadata: Dictionary = {}
var source_issues: Array = []

static func from_quest_dictionary(data: Dictionary) -> QuestModel:
	var model := QuestModel.new()
	model.load_from_dictionary(data)
	return model

func load_from_dictionary(data: Dictionary) -> void:
	level_id = str(data.get("level_id", "untitled_level"))
	display_name = str(data.get("display_name", "Без названия"))
	schema_version = int(data.get("schema_version", 1))
	seed = int(data.get("seed", 0))
	profile_id = str(data.get("profile_id", ""))
	start_location_id = str(data.get("start_location_id", ""))
	var raw_goals: Variant = data.get("goal_entity_ids", [])
	if typeof(raw_goals) == TYPE_ARRAY:
		goal_entity_ids = raw_goals.duplicate(true)
	else:
		source_issues.append(_issue("ERROR", "GOALS_NOT_ARRAY", "Поле `goal_entity_ids` должно содержать список идентификаторов целей."))
	goal_mode = str(data.get("goal_mode", "ALL"))
	var raw_flags: Variant = data.get("state_flags", [])
	if typeof(raw_flags) == TYPE_ARRAY:
		state_flags = raw_flags.duplicate(true)
	else:
		source_issues.append(_issue("ERROR", "FLAGS_NOT_ARRAY", "Поле `state_flags` должно содержать список флагов состояния."))
	var raw_relations: Variant = data.get("relations", [])
	if typeof(raw_relations) == TYPE_ARRAY:
		relations = raw_relations.duplicate(true)
	else:
		source_issues.append(_issue("ERROR", "RELATIONS_NOT_ARRAY", "Поле `relations` должно содержать список отношений."))
	var raw_beats: Variant = data.get("beats", [])
	if typeof(raw_beats) == TYPE_ARRAY:
		beats = raw_beats.duplicate(true)
	else:
		source_issues.append(_issue("ERROR", "BEATS_NOT_ARRAY", "Поле `beats` должно содержать список игровых битов."))
	var raw_slots: Variant = data.get("reserve_slots", [])
	if typeof(raw_slots) == TYPE_ARRAY:
		reserve_slots = raw_slots.duplicate(true)
	else:
		source_issues.append(_issue("ERROR", "RESERVE_SLOTS_NOT_ARRAY", "Поле `reserve_slots` должно содержать список резервных слотов."))
	var raw_budget: Variant = data.get("tension_budget", {})
	if typeof(raw_budget) == TYPE_DICTIONARY:
		tension_budget = raw_budget.duplicate(true)
	else:
		source_issues.append(_issue("ERROR", "TENSION_BUDGET_INVALID", "Поле `tension_budget` должно быть словарём."))
	expected_length_actions = int(data.get("expected_length_actions", tension_budget.get("expected_length_actions", 0)))
	var raw_locations: Variant = data.get("locations", {})
	if typeof(raw_locations) == TYPE_DICTIONARY:
		locations = raw_locations.duplicate(true)
	else:
		source_issues.append(_issue("ERROR", "LOCATIONS_NOT_DICTIONARY", "Поле `locations` должно быть словарём локаций."))
	var raw_metadata: Variant = data.get("metadata", {})
	if typeof(raw_metadata) == TYPE_DICTIONARY:
		metadata = raw_metadata.duplicate(true)
	else:
		source_issues.append(_issue("ERROR", "METADATA_NOT_DICTIONARY", "Поле `metadata` должно быть словарём метаданных."))
	_check_forbidden_geometry_fields(data, "model", source_issues)

	var raw_entities: Variant = data.get("entities", [])
	if typeof(raw_entities) != TYPE_ARRAY:
		source_issues.append(_issue("ERROR", "ENTITIES_NOT_ARRAY", "Поле `entities` должно содержать список сущностей."))
		raw_entities = []
	for raw_entity: Variant in raw_entities:
		if typeof(raw_entity) != TYPE_DICTIONARY:
			source_issues.append(_issue("ERROR", "ENTITY_INVALID", "Каждая запись сущности должна быть словарём параметров."))
			continue
		var entity: Dictionary = raw_entity.duplicate(true)
		var entity_id := str(entity.get("id", ""))
		if entity_id.is_empty():
			source_issues.append(_issue("ERROR", "ENTITY_ID_MISSING", "У сущности отсутствует id."))
		else:
			if entities.has(entity_id):
				source_issues.append(_issue("ERROR", "ENTITY_ID_DUPLICATE", "Повторяется id сущности: %s." % entity_id))
			else:
				entities[entity_id] = entity

	var raw_actions: Variant = data.get("actions", [])
	if typeof(raw_actions) != TYPE_ARRAY:
		source_issues.append(_issue("ERROR", "ACTIONS_NOT_ARRAY", "Поле `actions` должно содержать список действий."))
		raw_actions = []
	for raw_action: Variant in raw_actions:
		if typeof(raw_action) != TYPE_DICTIONARY:
			source_issues.append(_issue("ERROR", "ACTION_INVALID", "Каждая запись действия должна быть словарём параметров."))
			continue
		var action: Dictionary = raw_action.duplicate(true)
		var action_id := str(action.get("id", ""))
		if action_id.is_empty():
			source_issues.append(_issue("ERROR", "ACTION_ID_MISSING", "У действия отсутствует id."))
		else:
			if actions.has(action_id):
				source_issues.append(_issue("ERROR", "ACTION_ID_DUPLICATE", "Повторяется id действия: %s." % action_id))
			else:
				actions[action_id] = action


func has_entity(entity_id: String) -> bool:
	return entities.has(entity_id)

func get_entity(entity_id: String) -> Dictionary:
	return entities.get(entity_id, {})

func get_action(action_id: String) -> Dictionary:
	return actions.get(action_id, {})

func get_location(location_id: String) -> Dictionary:
	return locations.get(location_id, {})

func is_spatialized() -> bool:
	return not locations.is_empty()

func get_entities_at(location_id: String) -> Array:
	var result: Array = []
	for entity: Dictionary in entities.values():
		if str(entity.get("location_id", "")) == location_id:
			result.append(entity)
	return result

func get_connection(from_location: String, to_location: String) -> Dictionary:
	var location: Dictionary = get_location(from_location)
	for raw_connection: Variant in location.get("connections", []):
		if typeof(raw_connection) == TYPE_STRING:
			if str(raw_connection) == to_location:
				return {"to": to_location}
		elif typeof(raw_connection) == TYPE_DICTIONARY:
			var connection: Dictionary = raw_connection
			if str(connection.get("to", "")) == to_location:
				return connection
	return {}

func validate_structure() -> Array:
	var issues: Array = source_issues.duplicate(true)

	if level_id.is_empty():
		issues.append(_issue("ERROR", "MODEL_ID_MISSING", "Поле level_id не заполнено."))
	if not ["ALL", "ANY"].has(goal_mode):
		issues.append(_issue("ERROR", "GOAL_MODE_INVALID", "Поле goal_mode должно иметь значение ALL или ANY."))
	for goal_id: String in goal_entity_ids:
		if not entities.has(goal_id):
			issues.append(_issue("ERROR", "GOAL_ENTITY_MISSING", "Цель ссылается на отсутствующую сущность %s." % goal_id))

	for entity_id: String in entities.keys():
		var entity: Dictionary = entities[entity_id]
		_check_forbidden_geometry_fields(entity, "entity:%s" % entity_id, issues)
		var raw_entity_reveals: Variant = entity.get("reveals", [])
		if typeof(raw_entity_reveals) != TYPE_ARRAY:
			issues.append(_issue("ERROR", "ENTITY_REVEALS_NOT_ARRAY", "Поле `reveals` сущности %s должно содержать список идентификаторов." % entity_id))
		else:
			for revealed_id: Variant in raw_entity_reveals:
				if not entities.has(str(revealed_id)):
					issues.append(_issue("ERROR", "ENTITY_REVEAL_REFERENCE_MISSING", "Поле reveals сущности %s ссылается на отсутствующую сущность %s." % [entity_id, revealed_id]))
		if str(entity.get("type", "")).is_empty():
			issues.append(_issue("ERROR", "ENTITY_TYPE_MISSING", "У сущности %s не указан тип (`type`)." % entity_id))
		if str(entity.get("type", "")) == "abstract_location":
			issues.append(_issue("ERROR", "LOCATION_ENTITY_NOT_ALLOWED", "Локация %s должна быть объявлена в locations, а не в entities." % entity_id))
		if str(entity.get("type", "")) in ["threat", "encounter"]:
			issues.append(_issue("ERROR", "SURVIVAL_ENTITY_IN_QUEST", "Сущность %s относится к survival-слою и не должна находиться в quest.entities." % entity_id))
		if str(entity.get("id", "")) != entity_id:
			issues.append(_issue("ERROR", "ENTITY_ID_MISMATCH", "Ключ сущности в словаре не совпадает с её id: %s." % entity_id))
		var location_id := str(entity.get("location_id", ""))
		if not location_id.is_empty() and not locations.has(location_id):
			issues.append(_issue("ERROR", "ENTITY_LOCATION_MISSING", "Сущность %s ссылается на отсутствующую локацию %s." % [entity_id, location_id]))

	for action_id: String in actions.keys():
		var action: Dictionary = actions[action_id]
		_check_forbidden_geometry_fields(action, "action:%s" % action_id, issues)
		if str(action.get("id", "")) != action_id:
			issues.append(_issue("ERROR", "ACTION_ID_MISMATCH", "Ключ действия в словаре не совпадает с его id: %s." % action_id))
		if str(action.get("verb", "")).is_empty():
			issues.append(_issue("ERROR", "ACTION_VERB_MISSING", "У действия %s не указана команда (`verb`)." % action_id))
		for reference_field: String in ["target_id", "item_id"]:
			var referenced_entity := str(action.get(reference_field, ""))
			if not referenced_entity.is_empty() and not entities.has(referenced_entity):
				issues.append(_issue("ERROR", "ACTION_ENTITY_MISSING", "Действие %s ссылается на отсутствующую сущность %s в поле %s." % [action_id, referenced_entity, reference_field]))
		var action_location := str(action.get("location_id", ""))
		if not action_location.is_empty() and not locations.has(action_location):
			issues.append(_issue("ERROR", "ACTION_LOCATION_MISSING", "Действие %s ссылается на отсутствующую локацию %s." % [action_id, action_location]))
		_validate_condition_refs(action.get("prerequisite", {}), "action:%s" % action_id, issues)
		var raw_effects: Variant = action.get("effects", [])
		if typeof(raw_effects) != TYPE_ARRAY:
			issues.append(_issue("ERROR", "ACTION_EFFECTS_NOT_ARRAY", "Поле `effects` действия %s должно содержать список эффектов." % action_id))
		else:
			for raw_effect: Variant in raw_effects:
				if typeof(raw_effect) != TYPE_DICTIONARY:
					issues.append(_issue("ERROR", "ACTION_EFFECT_INVALID", "Действие %s содержит некорректное описание эффекта." % action_id))
				else:
					_validate_effect_refs(raw_effect, "action:%s" % action_id, issues)

	var valid_relation_refs: Dictionary = {}
	for entity_id: String in entities.keys():
		valid_relation_refs[entity_id] = true
	for flag_id: String in state_flags:
		valid_relation_refs[str(flag_id)] = true
	var relation_ids: Dictionary = {}
	for raw_relation: Variant in relations:
		if typeof(raw_relation) != TYPE_DICTIONARY:
			issues.append(_issue("ERROR", "RELATION_INVALID", "Каждая запись отношения должна быть словарём параметров."))
			continue
		var relation: Dictionary = raw_relation
		var relation_id := str(relation.get("id", ""))
		if not relation_id.is_empty() and relation_ids.has(relation_id):
			issues.append(_issue("ERROR", "RELATION_ID_DUPLICATE", "Повторяется id отношения: %s." % relation_id))
		relation_ids[relation_id] = true
		var source_id := str(relation.get("source", ""))
		var target_id := str(relation.get("target", ""))
		if not valid_relation_refs.has(source_id):
			issues.append(_issue("ERROR", "RELATION_SOURCE_MISSING", "Отношение %s ссылается на отсутствующий источник %s." % [relation.get("id", "?"), source_id]))
		if not valid_relation_refs.has(target_id):
			issues.append(_issue("ERROR", "RELATION_TARGET_MISSING", "Отношение %s ссылается на отсутствующую цель %s." % [relation.get("id", "?"), target_id]))

	if is_spatialized():
		if not locations.has(start_location_id):
			issues.append(_issue("ERROR", "START_LOCATION_MISSING", "Значение start_location_id отсутствует в locations."))
		for location_id: String in locations.keys():
			var raw_location: Variant = locations[location_id]
			if typeof(raw_location) != TYPE_DICTIONARY:
				issues.append(_issue("ERROR", "LOCATION_INVALID", "Описание локации %s должно быть словарём параметров." % location_id))
				continue
			var location: Dictionary = raw_location
			_check_forbidden_geometry_fields(location, "location:%s" % location_id, issues)
			var raw_location_reveals: Variant = location.get("reveals", [])
			if typeof(raw_location_reveals) != TYPE_ARRAY:
				issues.append(_issue("ERROR", "LOCATION_REVEALS_NOT_ARRAY", "Поле `reveals` локации %s должно содержать список идентификаторов." % location_id))
			else:
				for revealed_id: Variant in raw_location_reveals:
					if not entities.has(str(revealed_id)):
						issues.append(_issue("ERROR", "LOCATION_REVEAL_REFERENCE_MISSING", "Поле reveals локации %s ссылается на отсутствующую сущность %s." % [location_id, revealed_id]))
			var raw_connections: Variant = location.get("connections", [])
			if typeof(raw_connections) != TYPE_ARRAY:
				issues.append(_issue("ERROR", "LOCATION_CONNECTIONS_NOT_ARRAY", "Поле `connections` локации %s должно содержать список переходов." % location_id))
				continue
			for raw_connection: Variant in raw_connections:
				var connection: Dictionary = {}
				if typeof(raw_connection) == TYPE_STRING:
					connection = {"to": str(raw_connection)}
				elif typeof(raw_connection) == TYPE_DICTIONARY:
					connection = raw_connection
				else:
					issues.append(_issue("ERROR", "CONNECTION_INVALID", "Локация %s содержит некорректную запись перехода." % location_id))
					continue
				var target_location := str(connection.get("to", ""))
				if not locations.has(target_location):
					issues.append(_issue("ERROR", "CONNECTION_TARGET_MISSING", "Локация %s соединена с отсутствующей локацией %s." % [location_id, target_location]))
				var gate_id := str(connection.get("gate_id", ""))
				if not gate_id.is_empty():
					if not entities.has(gate_id) or str(entities[gate_id].get("type", "")) != "gate":
						issues.append(_issue("ERROR", "CONNECTION_GATE_MISSING", "Переход %s -> %s ссылается на отсутствующий замок %s." % [location_id, target_location, gate_id]))

	_validate_experience_contract(issues)
	return issues

func _validate_experience_contract(issues: Array) -> void:
	var channels_value: Variant = tension_budget.get("channels", [])
	var channels: Array = channels_value if typeof(channels_value) == TYPE_ARRAY else []
	if not tension_budget.is_empty() and channels.is_empty():
		issues.append(_issue("ERROR", "TENSION_CHANNELS_MISSING", "tension_budget.channels должен объявлять хотя бы один канал."))
	var seen_channels: Dictionary = {}
	for channel: Variant in channels:
		var channel_id := str(channel)
		if channel_id.is_empty() or seen_channels.has(channel_id):
			issues.append(_issue("ERROR", "TENSION_CHANNEL_INVALID", "Каналы напряжения должны иметь непустые уникальные ID."))
		seen_channels[channel_id] = true
	var segments_value: Variant = tension_budget.get("segments", [])
	var segments: Array = segments_value if typeof(segments_value) == TYPE_ARRAY else []
	if not tension_budget.is_empty() and segments.is_empty():
		issues.append(_issue("ERROR", "TENSION_SEGMENTS_MISSING", "tension_budget.segments должен содержать хотя бы один стабильный отрезок."))
	var segment_ids: Dictionary = {}
	for segment: Variant in segments:
		if typeof(segment) != TYPE_DICTIONARY:
			issues.append(_issue("ERROR", "SEGMENT_INVALID", "Каждый отрезок tension_budget должен быть словарём."))
			continue
		var segment_id := str(segment.get("id", ""))
		if segment_id.is_empty() or segment_ids.has(segment_id):
			issues.append(_issue("ERROR", "SEGMENT_ID_INVALID", "У отрезка отсутствует уникальный id."))
		else:
			segment_ids[segment_id] = true
		var segment_budget_value: Variant = segment.get("budget", {})
		_validate_budget(segment_budget_value, channels, "segment:%s" % segment_id, issues)
		var segment_budget: Dictionary = segment_budget_value if typeof(segment_budget_value) == TYPE_DICTIONARY else {}
		for channel: Variant in channels:
			if not segment_budget.has(str(channel)):
				issues.append(_issue("ERROR", "SEGMENT_BUDGET_CHANNEL_MISSING", "Бюджет отрезка %s не содержит канал %s." % [segment_id, channel]))
	if expected_length_actions < 0 or (not tension_budget.is_empty() and expected_length_actions == 0):
		issues.append(_issue("ERROR", "EXPECTED_LENGTH_INVALID", "expected_length_actions должен быть положительным при заданном бюджете и не может быть отрицательным."))
	for action_id: String in actions:
		var action: Dictionary = actions[action_id]
		_validate_segment_and_metrics(action, "action:%s" % action_id, segment_ids, channels, issues)
	for location_id: String in locations:
		if typeof(locations[location_id]) != TYPE_DICTIONARY:
			continue
		var location: Dictionary = locations[location_id]
		for raw_connection: Variant in location.get("connections", []):
			if typeof(raw_connection) == TYPE_DICTIONARY:
				var connection: Dictionary = raw_connection
				_validate_segment_and_metrics(connection, "transition:%s->%s" % [location_id, str(connection.get("to", "?"))], segment_ids, channels, issues)
			elif not segment_ids.is_empty():
				issues.append(_issue("ERROR", "TRANSITION_SEGMENT_MISSING", "Переход %s -> %s должен быть объектом с segment_id и metrics." % [location_id, str(raw_connection)]))
	var beat_ids: Dictionary = {}
	for beat: Variant in beats:
		if typeof(beat) != TYPE_DICTIONARY:
			issues.append(_issue("ERROR", "BEAT_INVALID", "Каждый beat должен быть словарём."))
			continue
		var beat_id := str(beat.get("id", ""))
		if beat_id.is_empty() or beat_ids.has(beat_id):
			issues.append(_issue("ERROR", "BEAT_ID_INVALID", "У beat отсутствует уникальный id."))
		else:
			beat_ids[beat_id] = true
		var action_refs: Variant = beat.get("action_ids", [])
		if typeof(action_refs) != TYPE_ARRAY or action_refs.is_empty():
			issues.append(_issue("ERROR", "BEAT_ACTIONS_MISSING", "Beat %s должен ссылаться хотя бы на одно действие через action_ids." % beat_id))
		else:
			for action_ref: Variant in action_refs:
				if not actions.has(str(action_ref)):
					issues.append(_issue("ERROR", "BEAT_ACTION_REFERENCE_MISSING", "Beat %s ссылается на отсутствующее действие %s." % [beat_id, action_ref]))
		if beat.has("intensity"):
			_validate_intensity(beat.get("intensity", {}), channels, "beat:%s" % beat_id, issues)
	var slot_ids: Dictionary = {}
	for slot: Variant in reserve_slots:
		if typeof(slot) != TYPE_DICTIONARY:
			issues.append(_issue("ERROR", "RESERVE_SLOT_INVALID", "Резервный слот должен быть словарём."))
			continue
		var slot_id := str(slot.get("id", ""))
		if slot_id.is_empty() or slot_ids.has(slot_id):
			issues.append(_issue("ERROR", "RESERVE_SLOT_ID_INVALID", "У резервного слота отсутствует уникальный id."))
		else:
			slot_ids[slot_id] = true
		var slot_type := str(slot.get("type", ""))
		if not ["transition_encounter", "side_branch_cache", "return_threat", "safe_point"].has(slot_type):
			issues.append(_issue("ERROR", "RESERVE_SLOT_TYPE_INVALID", "У резервного слота %s указан неизвестный type %s." % [slot_id, slot_type]))
		var limit := int(slot.get("limit", 1))
		if limit < 0:
			issues.append(_issue("ERROR", "RESERVE_SLOT_LIMIT_INVALID", "Лимит резервного слота %s не может быть отрицательным." % slot_id))
		var action_ref := str(slot.get("action_id", ""))
		if not action_ref.is_empty() and not actions.has(action_ref):
			issues.append(_issue("ERROR", "RESERVE_SLOT_ACTION_MISSING", "Слот %s ссылается на отсутствующее действие %s." % [slot_id, action_ref]))
		var from_id := str(slot.get("from_location_id", ""))
		var to_id := str(slot.get("to_location_id", ""))
		var has_action_anchor := not action_ref.is_empty()
		var has_transition_anchor := not from_id.is_empty() or not to_id.is_empty()
		if has_action_anchor == has_transition_anchor:
			issues.append(_issue("ERROR", "RESERVE_SLOT_ANCHOR_INVALID", "Слот %s должен быть привязан ровно к одному действию или переходу." % slot_id))
		if has_transition_anchor:
			if from_id.is_empty() or to_id.is_empty() or get_connection(from_id, to_id).is_empty():
				issues.append(_issue("ERROR", "RESERVE_SLOT_TRANSITION_MISSING", "Слот %s ссылается на отсутствующий или неполный переход." % slot_id))
		var segment_ref := str(slot.get("segment_id", ""))
		if not segment_ids.is_empty() and (segment_ref.is_empty() or not segment_ids.has(segment_ref)):
			issues.append(_issue("ERROR", "RESERVE_SLOT_SEGMENT_MISSING", "Слот %s должен ссылаться на объявленный отрезок." % slot_id))
		if slot.has("intensity"):
			_validate_intensity(slot.get("intensity", {}), channels, "slot:%s" % slot_id, issues)

func _validate_budget(value: Variant, channels: Array, owner: String, issues: Array) -> void:
	if typeof(value) != TYPE_DICTIONARY:
		issues.append(_issue("ERROR", "SEGMENT_BUDGET_INVALID", "Бюджет %s должен быть словарём каналов." % owner))
		return
	for channel: Variant in value.keys():
		if not channels.has(str(channel)):
			issues.append(_issue("ERROR", "INTENSITY_CHANNEL_UNKNOWN", "Неизвестный канал бюджета %s в %s." % [channel, owner]))
		elif not (typeof(value[channel]) in [TYPE_INT, TYPE_FLOAT]) or float(value[channel]) < 0.0:
			issues.append(_issue("ERROR", "SEGMENT_BUDGET_VALUE_INVALID", "Значение бюджета %s в %s должно быть неотрицательным числом." % [channel, owner]))

func _validate_segment_and_metrics(owner: Dictionary, label: String, segment_ids: Dictionary, channels: Array, issues: Array) -> void:
	if not segment_ids.is_empty():
		var segment_id := str(owner.get("segment_id", ""))
		if segment_id.is_empty() or not segment_ids.has(segment_id):
			issues.append(_issue("ERROR", "SEGMENT_REFERENCE_INVALID", "%s должен ссылаться на объявленный segment_id." % label))
	var metrics: Variant = owner.get("metrics", {})
	if not segment_ids.is_empty() and (not owner.has("metrics") or typeof(metrics) != TYPE_DICTIONARY):
		issues.append(_issue("ERROR", "METRICS_MISSING", "%s должен содержать metrics с threat, expected_actions и intensity." % label))
		return
	if typeof(metrics) != TYPE_DICTIONARY:
		issues.append(_issue("ERROR", "METRICS_INVALID", "Поле metrics в %s должно быть словарём." % label))
		return
	for metric_name: Variant in metrics.keys():
		if not ["threat", "expected_actions", "intensity"].has(str(metric_name)):
			issues.append(_issue("ERROR", "METRIC_PARAMETER_UNKNOWN", "Неизвестный параметр metrics.%s в %s." % [metric_name, label]))
	if not segment_ids.is_empty() and (not metrics.has("threat") or not metrics.has("expected_actions") or not metrics.has("intensity")):
		issues.append(_issue("ERROR", "METRICS_FIELDS_MISSING", "%s должен содержать threat, expected_actions и intensity." % label))
	if metrics.has("threat") and (not (typeof(metrics["threat"]) in [TYPE_INT, TYPE_FLOAT]) or float(metrics["threat"]) < 0.0 or float(metrics["threat"]) > 10.0):
		issues.append(_issue("ERROR", "THREAT_METRIC_INVALID", "metrics.threat в %s должен быть числом от 0 до 10." % label))
	if metrics.has("expected_actions") and (not (typeof(metrics["expected_actions"]) in [TYPE_INT, TYPE_FLOAT]) or float(metrics["expected_actions"]) < 0.0):
		issues.append(_issue("ERROR", "EXPECTED_ACTIONS_INVALID", "metrics.expected_actions в %s должен быть неотрицательным числом." % label))
	if metrics.has("intensity"):
		_validate_intensity(metrics["intensity"], channels, label, issues)

func _validate_intensity(value: Variant, channels: Array, owner: String, issues: Array) -> void:
	if typeof(value) != TYPE_DICTIONARY:
		issues.append(_issue("ERROR", "INTENSITY_INVALID", "Интенсивность в %s должна быть словарём." % owner))
		return
	for channel: Variant in value.keys():
		if not channels.has(str(channel)):
			issues.append(_issue("ERROR", "INTENSITY_CHANNEL_UNKNOWN", "Неизвестный канал напряжения %s в %s." % [channel, owner]))
		elif not (typeof(value[channel]) in [TYPE_INT, TYPE_FLOAT]) or float(value[channel]) < 0.0 or float(value[channel]) > 10.0:
			issues.append(_issue("ERROR", "INTENSITY_VALUE_INVALID", "Значение канала %s в %s должно быть числом от 0 до 10." % [channel, owner]))

func _validate_condition_refs(condition: Variant, owner: String, issues: Array) -> void:
	if condition == null:
		return
	if typeof(condition) != TYPE_DICTIONARY:
		issues.append(_issue("ERROR", "CONDITION_INVALID", "Предварительное условие %s должно быть словарём условий." % owner))
		return
	if condition.is_empty():
		return
	var condition_dict: Dictionary = condition
	var op := str(condition_dict.get("op", ""))
	if not CONDITION_OPERATORS.has(op):
		issues.append(_issue("ERROR", "CONDITION_OPERATOR_UNKNOWN", "%s использует неизвестный оператор условия %s." % [owner, op]))
	if op in ["ALL", "ANY"]:
		var children_value: Variant = condition_dict.get("children", [])
		if typeof(children_value) != TYPE_ARRAY or children_value.is_empty():
			issues.append(_issue("ERROR", "CONDITION_CHILDREN_INVALID", "Оператор %s в %s требует непустой массив children." % [owner, op]))
	if op == "NOT":
		var not_child: Variant = condition_dict.get("child", null)
		if typeof(not_child) != TYPE_DICTIONARY or not_child.is_empty():
			issues.append(_issue("ERROR", "CONDITION_CHILD_MISSING", "Оператор NOT в %s требует непустого дочернего выражения." % owner))
	var referenced_id := ""
	match op:
		"HAS_ITEM":
			referenced_id = str(condition_dict.get("item_id", ""))
		"ENTITY_REVEALED":
			referenced_id = str(condition_dict.get("entity_id", ""))
		"TASK_COMPLETED":
			referenced_id = str(condition_dict.get("task_id", ""))
		"GATE_OPEN":
			referenced_id = str(condition_dict.get("gate_id", ""))
		"ACTION_COMPLETED":
			referenced_id = str(condition_dict.get("action_id", ""))
		"FLAG":
			var flag_ref := str(condition_dict.get("flag_id", ""))
			if flag_ref.is_empty() or not state_flags.has(flag_ref):
				issues.append(_issue("ERROR", "FLAG_REFERENCE_MISSING", "%s ссылается на незадекларированный или пустой флаг состояния %s." % [owner, flag_ref]))
		"CHOICE":
			if str(condition_dict.get("choice_id", "")).is_empty():
				issues.append(_issue("ERROR", "CHOICE_REFERENCE_MISSING", "В %s не заполнен choice_id." % owner))
		"RESOURCE_AT_LEAST":
			if str(condition_dict.get("resource_id", "")).is_empty():
				issues.append(_issue("ERROR", "RESOURCE_REFERENCE_MISSING", "В %s не заполнен resource_id." % owner))
			if float(condition_dict.get("amount", 0.0)) < 0.0:
				issues.append(_issue("ERROR", "RESOURCE_AMOUNT_INVALID", "В %s указан отрицательный порог ресурса." % owner))
		"AT_LOCATION":
			var location_ref := str(condition_dict.get("location_id", ""))
			if location_ref.is_empty() or not locations.has(location_ref):
				issues.append(_issue("ERROR", "CONDITION_LOCATION_MISSING", "%s ссылается на отсутствующую локацию %s." % [owner, location_ref]))
	if op in ["HAS_ITEM", "ENTITY_REVEALED", "TASK_COMPLETED", "GATE_OPEN", "ACTION_COMPLETED"] and referenced_id.is_empty():
		issues.append(_issue("ERROR", "CONDITION_REFERENCE_EMPTY", "Условия %s с оператором %s не содержат ссылки на сущность." % [owner, op]))
	if not referenced_id.is_empty():
		var is_action_ref := op == "ACTION_COMPLETED"
		if is_action_ref and not actions.has(referenced_id):
			issues.append(_issue("ERROR", "CONDITION_REFERENCE_MISSING", "%s ссылается на отсутствующее действие %s." % [owner, referenced_id]))
		elif not is_action_ref and not entities.has(referenced_id):
			issues.append(_issue("ERROR", "CONDITION_REFERENCE_MISSING", "%s ссылается на отсутствующую сущность %s." % [owner, referenced_id]))
	var raw_children: Variant = condition_dict.get("children", [])
	if typeof(raw_children) == TYPE_ARRAY:
		for child: Variant in raw_children:
			_validate_condition_refs(child, owner, issues)
	if condition_dict.has("child"):
		_validate_condition_refs(condition_dict["child"], owner, issues)

func _validate_effect_refs(effect: Dictionary, owner: String, issues: Array) -> void:
	var op := str(effect.get("op", ""))
	if not EFFECT_OPERATORS.has(op):
		issues.append(_issue("ERROR", "EFFECT_OPERATOR_UNKNOWN", "%s использует неизвестный оператор эффекта %s." % [owner, op]))
	var entity_id := ""
	match op:
		"REVEAL_ENTITY":
			entity_id = str(effect.get("entity_id", ""))
		"ADD_ITEM", "REMOVE_ITEM":
			entity_id = str(effect.get("item_id", ""))
		"OPEN_GATE":
			entity_id = str(effect.get("gate_id", ""))
		"COMPLETE_TASK":
			entity_id = str(effect.get("task_id", ""))
		"SET_ENTITY_STATE":
			entity_id = str(effect.get("entity_id", ""))
	if op in ["REVEAL_ENTITY", "ADD_ITEM", "REMOVE_ITEM", "OPEN_GATE", "COMPLETE_TASK", "SET_ENTITY_STATE"] and entity_id.is_empty():
		issues.append(_issue("ERROR", "EFFECT_REFERENCE_EMPTY", "Эффект %s в %s не содержит ссылки на сущность." % [owner, op]))
	if not entity_id.is_empty() and not entities.has(entity_id):
		issues.append(_issue("ERROR", "EFFECT_REFERENCE_MISSING", "Эффект %s (%s) ссылается на отсутствующую сущность %s." % [owner, op, entity_id]))
	if op in ["ADD_ITEM", "REMOVE_ITEM"] and entities.has(entity_id) and not str(entities[entity_id].get("type", "")).begins_with("item_"):
		issues.append(_issue("ERROR", "EFFECT_ITEM_TYPE_INVALID", "Эффект %s в %s ссылается на сущность %s, которая не является предметом." % [owner, op, entity_id]))
	if op == "OPEN_GATE" and entities.has(entity_id) and str(entities[entity_id].get("type", "")) != "gate":
		issues.append(_issue("ERROR", "EFFECT_GATE_TYPE_INVALID", "%s ссылается на сущность %s, которая не является замком." % [owner, entity_id]))
	if op == "COMPLETE_TASK" and entities.has(entity_id) and not ["task", "objective"].has(str(entities[entity_id].get("type", ""))):
		issues.append(_issue("ERROR", "EFFECT_TASK_TYPE_INVALID", "%s ссылается на сущность %s, которая не является задачей." % [owner, entity_id]))
	if op == "SET_FLAG":
		var flag_id := str(effect.get("flag_id", ""))
		if flag_id.is_empty() or not state_flags.has(flag_id):
			issues.append(_issue("ERROR", "EFFECT_FLAG_MISSING", "%s пытается установить незадекларированный флаг состояния %s." % [owner, flag_id]))
	if op == "SET_CHOICE" and str(effect.get("choice_id", "")).is_empty():
		issues.append(_issue("ERROR", "EFFECT_CHOICE_MISSING", "В %s оператор SET_CHOICE не содержит choice_id." % owner))
	if op == "TRIGGER_EVENT":
		var event_id := str(effect.get("event_id", ""))
		var event_entity: Dictionary = get_entity(event_id)
		if event_id.is_empty() or event_entity.is_empty() or str(event_entity.get("type", "")) != "event":
			issues.append(_issue("ERROR", "EFFECT_EVENT_MISSING", "%s ссылается на отсутствующее событие %s." % [owner, event_id]))
	if op in ["ADD_RESOURCE", "REMOVE_RESOURCE"]:
		if str(effect.get("resource_id", "")).is_empty() or float(effect.get("amount", 0.0)) <= 0.0:
			issues.append(_issue("ERROR", "EFFECT_RESOURCE_INVALID", "В %s указан некорректный эффект изменения ресурса." % owner))

func _check_forbidden_geometry_fields(data: Variant, owner: String, issues: Array) -> void:
	var forbidden_fields := ["position", "rotation", "scale", "transform", "mesh", "navmesh", "collision", "collision_shape", "vertices", "faces", "width", "height", "depth", "world_position", "world_transform", "coordinates"]
	if typeof(data) == TYPE_DICTIONARY:
		var dictionary: Dictionary = data
		for field_name: Variant in dictionary.keys():
			var field_string := str(field_name)
			if forbidden_fields.has(field_string):
				issues.append(_issue("ERROR", "GEOMETRY_FIELD_FORBIDDEN", "%s содержит поле геометрии «%s»." % [owner, field_string]))
			_check_forbidden_geometry_fields(dictionary[field_name], "%s.%s" % [owner, field_string], issues)
	elif typeof(data) == TYPE_ARRAY:
		for index in range(data.size()):
			_check_forbidden_geometry_fields(data[index], "%s[%d]" % [owner, index], issues)

func _issue(severity: String, code: String, message: String) -> Dictionary:
	return {"severity": severity, "code": code, "message": message}
