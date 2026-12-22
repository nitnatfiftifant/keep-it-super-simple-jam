extends RefCounted
class_name SpatialCompositionModel

## Abstract 2D spatial arrangement. This model is intentionally independent
## from LevelDesignModel and from any physical 3D realization.

const SUPPORTED_SCHEMA_VERSION := 1

var schema_version: int = SUPPORTED_SCHEMA_VERSION
var composition_id: String = ""
var source_topology_id: String = ""
var start_region_id: String = ""
var coordinate_system: Dictionary = {
	"units": "meters",
	"plane": "xy"
}
var regions: Dictionary = {}
var ports: Dictionary = {}
var connectors: Dictionary = {}
var landmarks: Dictionary = {}
var fields: Dictionary = {}
var constraints: Dictionary = {}
var source_issues: Array = []

static func from_dictionary(data: Dictionary) -> SpatialCompositionModel:
	var model := SpatialCompositionModel.new()
	model.schema_version = int(data.get("schema_version", 1))
	model.composition_id = str(data.get("composition_id", ""))
	model.source_topology_id = str(data.get("source_topology_id", ""))
	model.start_region_id = str(data.get("start_region_id", ""))

	var raw_coordinate_system: Variant = data.get("coordinate_system", model.coordinate_system)
	if typeof(raw_coordinate_system) == TYPE_DICTIONARY:
		model.coordinate_system = raw_coordinate_system.duplicate(true)
	else:
		model.source_issues.append(_issue("SPATIAL_COMPOSITION_COORDINATE_SYSTEM_INVALID", "coordinate_system должен быть объектом."))

	if model.schema_version != SUPPORTED_SCHEMA_VERSION:
		model.source_issues.append(_issue(
			"SPATIAL_COMPOSITION_SCHEMA_UNSUPPORTED",
			"Неподдерживаемая версия SpatialCompositionModel: %d." % model.schema_version
		))

	_read_indexed(data, "regions", model.regions, model.source_issues)
	_read_indexed(data, "ports", model.ports, model.source_issues)
	_read_indexed(data, "connectors", model.connectors, model.source_issues)
	_read_indexed(data, "landmarks", model.landmarks, model.source_issues)
	_read_indexed(data, "fields", model.fields, model.source_issues)
	_read_indexed(data, "constraints", model.constraints, model.source_issues)
	return model

func get_region(region_id: String) -> Dictionary:
	return regions.get(region_id, {})

func get_port(port_id: String) -> Dictionary:
	return ports.get(port_id, {})

func get_connector(connector_id: String) -> Dictionary:
	return connectors.get(connector_id, {})

func to_dictionary() -> Dictionary:
	return {
		"schema_version": schema_version,
		"composition_id": composition_id,
		"source_topology_id": source_topology_id,
		"start_region_id": start_region_id,
		"coordinate_system": coordinate_system.duplicate(true),
		"regions": regions.values().duplicate(true),
		"ports": ports.values().duplicate(true),
		"connectors": connectors.values().duplicate(true),
		"landmarks": landmarks.values().duplicate(true),
		"fields": fields.values().duplicate(true),
		"constraints": constraints.values().duplicate(true)
	}

static func _read_indexed(source: Dictionary, field_name: String, destination: Dictionary, issues: Array) -> void:
	var raw: Variant = source.get(field_name, [])
	if typeof(raw) != TYPE_ARRAY:
		issues.append(_issue(
			"SPATIAL_COMPOSITION_FIELD_NOT_ARRAY",
			"Поле SpatialCompositionModel.%s должно быть массивом." % field_name
		))
		return
	for index in range(raw.size()):
		var value: Variant = raw[index]
		if typeof(value) != TYPE_DICTIONARY:
			issues.append(_issue(
				"SPATIAL_COMPOSITION_ENTRY_INVALID",
				"Запись %s[%d] должна быть объектом." % [field_name, index]
			))
			continue
		var entry: Dictionary = value.duplicate(true)
		var entry_id := str(entry.get("id", "")).strip_edges()
		if entry_id.is_empty():
			issues.append(_issue(
				"SPATIAL_COMPOSITION_ENTRY_ID_MISSING",
				"У записи %s[%d] отсутствует id." % [field_name, index]
			))
			continue
		if destination.has(entry_id):
			issues.append(_issue(
				"SPATIAL_COMPOSITION_ENTRY_ID_DUPLICATE",
				"Повторяется id '%s' в SpatialCompositionModel.%s." % [entry_id, field_name]
			))
			continue
		destination[entry_id] = entry

static func _issue(code: String, message: String) -> Dictionary:
	return {
		"severity": "ERROR",
		"code": code,
		"message": message,
		"entity_ids": []
	}
