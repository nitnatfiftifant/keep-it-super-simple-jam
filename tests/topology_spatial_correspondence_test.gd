extends Node

const TopologyGenerator = preload("res://abstract_level/generation/backbone_topology_generator.gd")
const CompositionConverter = preload("res://abstract_level/generation/backbone_topology_to_spatial_composition.gd")
const LayoutRefiner = preload("res://gameplay/spatial_composition_layout_refiner.gd")

const TEST_SEED_COUNT := 100

func _ready() -> void:
	_run_test()


func _run_test() -> void:
	var graph_failures := 0
	var mapping_failures := 0
	var source_issue_count := 0
	var overlaps_before := 0
	var overlaps_after := 0
	var failed_routes := 0
	var tested_edges := 0

	for seed_value in range(TEST_SEED_COUNT):
		var topology: Dictionary = TopologyGenerator.generate(seed_value, 4)
		var model = CompositionConverter.convert(topology)
		source_issue_count += model.source_issues.size()

		var mapping_report := _check_node_mapping(topology, model)
		if not bool(mapping_report.get("valid", false)):
			mapping_failures += 1

		var graph_report := _check_edge_correspondence(topology, model)
		if not bool(graph_report.get("valid", false)):
			graph_failures += 1
		tested_edges += int(graph_report.get("expected_edges", 0))

		overlaps_before += _count_region_overlaps(model)
		var refine_report: Dictionary = LayoutRefiner.refine(model, topology)
		failed_routes += int(refine_report.get("failed_routes", 0))
		overlaps_after += _count_region_overlaps(model)

		# Refinement may move geometry, but it must never change graph identity.
		var refined_graph_report := _check_edge_correspondence(topology, model)
		if not bool(refined_graph_report.get("valid", false)):
			graph_failures += 1

	print("[INFO] Топологий: %d; проверено исходных рёбер: %d" % [TEST_SEED_COUNT, tested_edges])
	print("[INFO] Ошибки сопоставления узлов: %d; ошибки соответствия рёбер: %d" % [mapping_failures, graph_failures])
	print("[INFO] Source issues конвертера: %d" % source_issue_count)
	print("[INFO] Пересечения регионов до/после refinement: %d / %d" % [overlaps_before, overlaps_after])
	print("[INFO] Не построено маршрутов refinement: %d" % failed_routes)

	if mapping_failures > 0:
		push_error("Нарушено соответствие исходных узлов и пространственных регионов.")
		get_tree().quit(1)
		return
	if graph_failures > 0:
		push_error("Пространственная модель изменила набор рёбер исходной топологии.")
		get_tree().quit(1)
		return
	if source_issue_count > 0:
		push_error("Конвертер сообщил об ошибках исходной топологии.")
		get_tree().quit(1)
		return
	if failed_routes > 0:
		push_error("LayoutRefiner не смог построить все маршруты.")
		get_tree().quit(1)
		return
	if overlaps_after > 0:
		push_error("После refinement остались геометрические пересечения регионов.")
		get_tree().quit(1)
		return

	print("=== TOPOLOGY SPATIAL CORRESPONDENCE TEST PASSED ===")
	get_tree().quit(0)


func _check_node_mapping(topology: Dictionary, model) -> Dictionary:
	var source_nodes: Array = topology.get("nodes", [])
	if model.regions.size() != source_nodes.size():
		return {"valid": false, "reason": "region count mismatch"}

	var seen_source_ids: Dictionary = {}
	for region_value: Variant in model.regions.values():
		if typeof(region_value) != TYPE_DICTIONARY:
			return {"valid": false, "reason": "invalid region record"}
		var source_id := str(region_value.get("source_node_id", ""))
		if source_id.is_empty() or seen_source_ids.has(source_id):
			return {"valid": false, "reason": "missing or duplicate source node id"}
		seen_source_ids[source_id] = true

	for node_value: Variant in source_nodes:
		if typeof(node_value) != TYPE_DICTIONARY:
			return {"valid": false, "reason": "invalid source node"}
		if not seen_source_ids.has(str(node_value.get("id", ""))):
			return {"valid": false, "reason": "source node has no region"}
	return {"valid": true}


func _check_edge_correspondence(topology: Dictionary, model) -> Dictionary:
	var expected: Dictionary = {}
	for edge_value: Variant in topology.get("edges", []):
		if typeof(edge_value) != TYPE_DICTIONARY:
			return {"valid": false, "reason": "invalid source edge", "expected_edges": expected.size()}
		var edge: Dictionary = edge_value
		var key := _edge_key(str(edge.get("from", "")), str(edge.get("to", "")))
		if expected.has(key):
			return {"valid": false, "reason": "duplicate source edge", "expected_edges": expected.size()}
		expected[key] = true

	var actual: Dictionary = {}
	for connector_value: Variant in model.connectors.values():
		if typeof(connector_value) != TYPE_DICTIONARY:
			return {"valid": false, "reason": "invalid connector", "expected_edges": expected.size()}
		var connector: Dictionary = connector_value
		var from_id := str(connector.get("source_from_node_id", ""))
		var to_id := str(connector.get("source_to_node_id", ""))
		if from_id.is_empty() or to_id.is_empty():
			return {"valid": false, "reason": "connector has no source endpoints", "expected_edges": expected.size()}
		var key := _edge_key(from_id, to_id)
		if actual.has(key):
			return {"valid": false, "reason": "duplicate spatial edge", "expected_edges": expected.size()}
		actual[key] = true

	if expected.size() != actual.size():
		return {"valid": false, "reason": "edge count mismatch", "expected_edges": expected.size()}
	for key in expected.keys():
		if not actual.has(key):
			return {"valid": false, "reason": "missing spatial edge %s" % key, "expected_edges": expected.size()}
	for key in actual.keys():
		if not expected.has(key):
			return {"valid": false, "reason": "extra spatial edge %s" % key, "expected_edges": expected.size()}
	return {"valid": true, "expected_edges": expected.size()}


func _count_region_overlaps(model) -> int:
	var ids: Array = model.regions.keys()
	var count := 0
	for i in range(ids.size()):
		var a := _to_polygon(model.regions[str(ids[i])].get("polygon", []))
		for j in range(i + 1, ids.size()):
			var b := _to_polygon(model.regions[str(ids[j])].get("polygon", []))
			if _polygons_intersect(a, b):
				count += 1
	return count


func _to_polygon(values: Array) -> PackedVector2Array:
	var points := PackedVector2Array()
	for value: Variant in values:
		if typeof(value) == TYPE_ARRAY and value.size() >= 2:
			points.append(Vector2(float(value[0]), float(value[1])))
	return points


func _polygons_intersect(a: PackedVector2Array, b: PackedVector2Array) -> bool:
	if a.size() < 3 or b.size() < 3:
		return false
	for i in range(a.size()):
		for j in range(b.size()):
			if Geometry2D.segment_intersects_segment(a[i], a[(i + 1) % a.size()], b[j], b[(j + 1) % b.size()]) != null:
				return true
	return Geometry2D.is_point_in_polygon(a[0], b) or Geometry2D.is_point_in_polygon(b[0], a)


func _edge_key(a: String, b: String) -> String:
	return a + "|" + b if a < b else b + "|" + a
