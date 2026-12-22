extends Node

const ModelScript = preload("res://abstract_level/model/spatial_composition_model.gd")
const AnalyzerScript = preload("res://gameplay/spatial_composition_analyzer.gd")
const ConverterScript = preload("res://abstract_level/generation/backbone_topology_to_spatial_composition.gd")
const TopologyScript = preload("res://abstract_level/generation/backbone_topology_generator.gd")

func _ready() -> void:
	_test_detects_overlapping_regions()
	_test_detects_obstructed_connector()
	_test_analyzes_generated_compositions()
	print("=== SPATIAL COMPOSITION ANALYZER TEST PASSED ===")
	get_tree().quit()

func _test_detects_overlapping_regions() -> void:
	var model: SpatialCompositionModel = ModelScript.new()
	model.composition_id = "overlap_test"
	model.regions["a"] = {"id": "a", "polygon": [[0, 0], [4, 0], [4, 4], [0, 4]]}
	model.regions["b"] = {"id": "b", "polygon": [[2, 2], [6, 2], [6, 6], [2, 6]]}
	var report: Dictionary = AnalyzerScript.analyze(model)
	assert(int(report.overlap_count) == 1)
	assert(bool(report.has_conflicts))
	print("[УСПЕХ] Обнаружено пересечение полигонов регионов.")

func _test_detects_obstructed_connector() -> void:
	var model: SpatialCompositionModel = ModelScript.new()
	model.composition_id = "obstruction_test"
	model.regions["a"] = {"id": "a", "polygon": [[0, 0], [2, 0], [2, 2], [0, 2]]}
	model.regions["b"] = {"id": "b", "polygon": [[8, 0], [10, 0], [10, 2], [8, 2]]}
	model.regions["blocker"] = {"id": "blocker", "polygon": [[4, -1], [6, -1], [6, 3], [4, 3]]}
	model.ports["pa"] = {"id": "pa", "region_id": "a", "position": [2, 1]}
	model.ports["pb"] = {"id": "pb", "region_id": "b", "position": [8, 1]}
	model.connectors["c"] = {"id": "c", "from_port_id": "pa", "to_port_id": "pb", "path": [[2, 1], [8, 1]]}
	var report: Dictionary = AnalyzerScript.analyze(model)
	assert(int(report.obstructed_connector_count) == 1)
	assert(bool(report.has_conflicts))
	print("[УСПЕХ] Обнаружен коннектор, проходящий через посторонний регион.")

func _test_analyzes_generated_compositions() -> void:
	var overlap_total := 0
	var obstructed_total := 0
	for seed_value in range(100):
		var topology: Dictionary = TopologyScript.generate(seed_value, 4)
		var model: SpatialCompositionModel = ConverterScript.convert(topology)
		var report: Dictionary = AnalyzerScript.analyze(model)
		overlap_total += int(report.overlap_count)
		obstructed_total += int(report.obstructed_connector_count)
	print("[ИНФО] 100 композиций: пересечений регионов=%d, заблокированных коннекторов=%d." % [overlap_total, obstructed_total])
	print("[УСПЕХ] Анализатор обработал 100 сгенерированных композиций.")
