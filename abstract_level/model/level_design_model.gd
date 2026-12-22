extends RefCounted
class_name LevelDesignModel

const SUPPORTED_SCHEMA_VERSION := 1

var schema_version: int = SUPPORTED_SCHEMA_VERSION
var level_id: String = ""
var display_name: String = ""
var places: Dictionary = {}
var subplaces: Dictionary = {}
var spaces: Dictionary = {}
var transitions: Dictionary = {}
var routes: Dictionary = {}
var sequences: Dictionary = {}
var landmarks: Dictionary = {}
var anchors: Dictionary = {}
var event_placements: Dictionary = {}
var constraints: Dictionary = {}
var source_issues: Array = []

static func from_dictionary(data: Dictionary) -> LevelDesignModel:
	var model := LevelDesignModel.new()
	model.schema_version = int(data.get("schema_version", 1))
	model.level_id = str(data.get("level_id", ""))
	model.display_name = str(data.get("display_name", ""))

	if model.schema_version != SUPPORTED_SCHEMA_VERSION:
		model.source_issues.append(_issue("ERROR", "LEVEL_DESIGN_SCHEMA_UNSUPPORTED", "Неподдерживаемая версия LevelDesignModel: %d." % model.schema_version))

	_read_indexed(data, "places", model.places, model.source_issues)
	_read_indexed(data, "subplaces", model.subplaces, model.source_issues)
	_read_indexed(data, "spaces", model.spaces, model.source_issues)
	_read_indexed(data, "transitions", model.transitions, model.source_issues)
	_read_indexed(data, "routes", model.routes, model.source_issues)
	_read_indexed(data, "sequences", model.sequences, model.source_issues)
	_read_indexed(data, "landmarks", model.landmarks, model.source_issues)
	_read_indexed(data, "anchors", model.anchors, model.source_issues)
	_read_indexed(data, "event_placements", model.event_placements, model.source_issues)
	_read_indexed(data, "constraints", model.constraints, model.source_issues)
	return model

func get_place(place_id: String) -> Dictionary:
	return places.get(place_id, {})

func get_subplace(subplace_id: String) -> Dictionary:
	return subplaces.get(subplace_id, {})

func get_space(space_id: String) -> Dictionary:
	return spaces.get(space_id, {})

func get_transition(transition_id: String) -> Dictionary:
	return transitions.get(transition_id, {})

func get_route(route_id: String) -> Dictionary:
	return routes.get(route_id, {})

func to_dictionary() -> Dictionary:
	return {
		"schema_version": schema_version,
		"level_id": level_id,
		"display_name": display_name,
		"places": places.values().duplicate(true),
		"subplaces": subplaces.values().duplicate(true),
		"spaces": spaces.values().duplicate(true),
		"transitions": transitions.values().duplicate(true),
		"routes": routes.values().duplicate(true),
		"sequences": sequences.values().duplicate(true),
		"landmarks": landmarks.values().duplicate(true),
		"anchors": anchors.values().duplicate(true),
		"event_placements": event_placements.values().duplicate(true),
		"constraints": constraints.values().duplicate(true)
	}

static func _read_indexed(source: Dictionary, field_name: String, destination: Dictionary, issues: Array) -> void:
	var raw: Variant = source.get(field_name, [])
	if typeof(raw) != TYPE_ARRAY:
		issues.append(_issue("ERROR", "LEVEL_DESIGN_FIELD_NOT_ARRAY", "Поле level_design.%s должно быть массивом." % field_name))
		return
	for index in range(raw.size()):
		var value: Variant = raw[index]
		if typeof(value) != TYPE_DICTIONARY:
			issues.append(_issue("ERROR", "LEVEL_DESIGN_ENTRY_INVALID", "Запись %s[%d] должна быть объектом." % [field_name, index]))
			continue
		var entry: Dictionary = value.duplicate(true)
		var entry_id := str(entry.get("id", "")).strip_edges()
		if entry_id.is_empty():
			issues.append(_issue("ERROR", "LEVEL_DESIGN_ENTRY_ID_MISSING", "У записи %s[%d] отсутствует id." % [field_name, index]))
			continue
		if destination.has(entry_id):
			issues.append(_issue("ERROR", "LEVEL_DESIGN_ENTRY_ID_DUPLICATE", "Повторяется id '%s' в level_design.%s." % [entry_id, field_name]))
			continue
		destination[entry_id] = entry

static func _issue(severity: String, code: String, message: String) -> Dictionary:
	return {"severity": severity, "code": code, "message": message, "entity_ids": []}
