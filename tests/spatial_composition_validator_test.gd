extends Node

const ModelScript = preload("res://abstract_level/model/spatial_composition_model.gd")
const ValidatorScript = preload("res://gameplay/spatial_composition_validator.gd")

func _ready() -> void:
	_test_valid_composition()
	_test_invalid_reference()
	_test_self_intersecting_polygon()
	_test_disconnected_regions()
	print("=== SPATIAL COMPOSITION VALIDATOR TEST PASSED ===")
	get_tree().quit(0)

func _test_valid_composition() -> void:
	var model = ModelScript.from_dictionary(_valid_fixture())
	var issues: Array = ValidatorScript.validate(model)
	if not issues.is_empty():
		_fail("Корректная композиция отклонена: %s" % _format_issues(issues))
	if model.to_dictionary().get("start_region_id", "") != "region_a":
		_fail("start_region_id потерян при round-trip модели.")
	print("[УСПЕХ] Валидация корректной композиции и round-trip модели.")

func _test_invalid_reference() -> void:
	var data := _valid_fixture()
	data["ports"][0]["region_id"] = "missing_region"
	var model = ModelScript.from_dictionary(data)
	var issues: Array = ValidatorScript.validate(model)
	if not _has_issue(issues, "SPATIAL_PORT_REGION_UNKNOWN"):
		_fail("Не обнаружена ссылка Port на неизвестный Region.")
	print("[УСПЕХ] Обнаружена ссылка на отсутствующий регион.")

func _test_self_intersecting_polygon() -> void:
	var data := _valid_fixture()
	data["regions"][0]["polygon"] = [[0, 0], [4, 4], [0, 4], [4, 0]]
	var model = ModelScript.from_dictionary(data)
	var issues: Array = ValidatorScript.validate(model)
	if not _has_issue(issues, "SPATIAL_REGION_POLYGON_INVALID"):
		_fail("Не обнаружен самопересекающийся полигон.")
	print("[УСПЕХ] Обнаружен самопересекающийся полигон.")

func _test_disconnected_regions() -> void:
	var data := _valid_fixture()
	data["regions"].append({
		"id": "region_c",
		"kind": "chamber",
		"polygon": [[20, 0], [24, 0], [24, 4], [20, 4]]
	})
	var model = ModelScript.from_dictionary(data)
	var issues: Array = ValidatorScript.validate(model)
	if not _has_issue(issues, "SPATIAL_REGION_DISCONNECTED"):
		_fail("Не обнаружен изолированный регион.")
	print("[УСПЕХ] Обнаружен несвязанный регион.")

func _valid_fixture() -> Dictionary:
	return {
		"schema_version": 1,
		"composition_id": "validator_test",
		"source_topology_id": "topology_test",
		"start_region_id": "region_a",
		"coordinate_system": {"units": "meters", "plane": "xy"},
		"regions": [
			{"id": "region_a", "kind": "chamber", "polygon": [[0, 0], [4, 0], [4, 4], [0, 4]]},
			{"id": "region_b", "kind": "open_area", "polygon": [[8, 0], [12, 0], [12, 4], [8, 4]]}
		],
		"ports": [
			{"id": "port_a", "region_id": "region_a", "position": [4, 2], "normal": [1, 0], "width": 1.5},
			{"id": "port_b", "region_id": "region_b", "position": [8, 2], "normal": [-1, 0], "width": 1.5}
		],
		"connectors": [
			{"id": "connector_ab", "kind": "passage", "from_port_id": "port_a", "to_port_id": "port_b", "path": [[4, 2], [6, 2], [8, 2]]}
		],
		"landmarks": [
			{"id": "landmark_a", "region_id": "region_a", "position": [2, 2], "kind": "visual_anchor"}
		],
		"fields": [
			{"id": "tension", "field_type": "tension", "values": {"region_a": 0.2, "region_b": 0.8}, "range": [0.0, 1.0]}
		],
		"constraints": [
			{"id": "keep_entry_clear", "kind": "clearance", "region_ids": ["region_a"], "params": {"minimum_clearance": 2.0}}
		]
	}

func _has_issue(issues: Array, code: String) -> bool:
	for issue: Dictionary in issues:
		if str(issue.get("code", "")) == code:
			return true
	return false

func _format_issues(issues: Array) -> String:
	var messages: Array[String] = []
	for issue: Dictionary in issues:
		messages.append("%s: %s" % [str(issue.get("code", "")), str(issue.get("message", ""))])
	return "\n".join(messages)

func _fail(message: String) -> void:
	push_error(message)
	print("=== SPATIAL COMPOSITION VALIDATOR TEST FAILED ===")
	get_tree().quit(1)
