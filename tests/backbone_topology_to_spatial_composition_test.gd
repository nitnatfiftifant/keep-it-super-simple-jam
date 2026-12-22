extends Node

const GeneratorScript = preload("res://abstract_level/generation/backbone_topology_generator.gd")
const ConverterScript = preload("res://abstract_level/generation/backbone_topology_to_spatial_composition.gd")
const ValidatorScript = preload("res://gameplay/spatial_composition_validator.gd")

const TEST_COUNT := 500


func _ready() -> void:
	_run_regression()


func _run_regression() -> void:
	for index in range(TEST_COUNT):
		var seed_value := index * 7919 - 173
		var branch_count := 2 + (index % 5)
		var topology: Dictionary = GeneratorScript.generate(seed_value, branch_count)
		var composition: SpatialCompositionModel = ConverterScript.convert(topology)
		var issues: Array = ValidatorScript.validate(composition, true)
		if not issues.is_empty():
			_fail("Seed %d: композиция не прошла валидацию: %s" % [seed_value, _format_issues(issues)])
			return
		if composition.regions.size() != topology.get("nodes", []).size():
			_fail("Seed %d: число регионов не совпадает с числом узлов." % seed_value)
			return
		if composition.connectors.size() != topology.get("edges", []).size():
			_fail("Seed %d: число коннекторов не совпадает с числом рёбер." % seed_value)
			return
		if composition.start_region_id.is_empty() or not composition.regions.has(composition.start_region_id):
			_fail("Seed %d: отсутствует корректный стартовый регион." % seed_value)
			return

	print("[УСПЕХ] %d топологий преобразованы в валидные пространственные композиции." % TEST_COUNT)
	if not _test_source_positions_are_ignored():
		return
	if not _test_determinism():
		return
	print("=== BACKBONE TO SPATIAL COMPOSITION TEST PASSED ===")
	get_tree().quit(0)


func _test_source_positions_are_ignored() -> bool:
	var topology: Dictionary = GeneratorScript.generate(91273, 5)
	var original: SpatialCompositionModel = ConverterScript.convert(topology)
	var mutated := topology.duplicate(true)
	for node_value: Variant in mutated.get("nodes", []):
		if typeof(node_value) == TYPE_DICTIONARY:
			node_value["position"] = Vector2(99999.0, -99999.0)
	var converted: SpatialCompositionModel = ConverterScript.convert(mutated)
	for region_id: String in original.regions:
		if not converted.regions.has(region_id):
			_fail("Изменение source position повлияло на состав регионов.")
			return false
		if original.regions[region_id].get("polygon", []) != converted.regions[region_id].get("polygon", []):
			_fail("Геометрия зависит от schematic node.position: %s." % region_id)
			return false
	print("[УСПЕХ] Условные координаты исходного графа не влияют на пространственное размещение.")
	return true


func _test_determinism() -> bool:
	var topology: Dictionary = GeneratorScript.generate(44119, 4)
	var first: SpatialCompositionModel = ConverterScript.convert(topology)
	var second: SpatialCompositionModel = ConverterScript.convert(topology)
	if first.to_dictionary() != second.to_dictionary():
		_fail("Преобразование не детерминировано для одинаковой топологии.")
		return false
	print("[УСПЕХ] Преобразование детерминировано.")
	return true


func _format_issues(issues: Array) -> String:
	var messages: Array[String] = []
	for issue_value: Variant in issues:
		if typeof(issue_value) == TYPE_DICTIONARY:
			messages.append("%s: %s" % [str(issue_value.get("code", "ERROR")), str(issue_value.get("message", ""))])
	return " | ".join(messages)


func _fail(message: String) -> void:
	push_error(message)
	print("=== BACKBONE TO SPATIAL COMPOSITION TEST FAILED ===")
	get_tree().quit(1)
