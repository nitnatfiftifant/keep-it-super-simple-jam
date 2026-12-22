extends Node

const TopologyGenerator = preload("res://abstract_level/generation/backbone_topology_generator.gd")
const CompositionConverter = preload("res://abstract_level/generation/backbone_topology_to_spatial_composition.gd")
const LayoutRefiner = preload("res://gameplay/spatial_composition_layout_refiner.gd")


func _ready() -> void:
	_run_test()


func _run_test() -> void:
	var overlap_before := 0
	var overlap_after := 0
	var failed_routes := 0
	var obstructed_routes := 0
	var route_count := 0
	var routed_count := 0
	var moved_total := 0
	var failed_compositions := 0

	for seed_value in range(100):
		if seed_value % 10 == 0:
			print("[PROGRESS] Обработано композиций: %d / 100" % seed_value)
		var topology: Dictionary = TopologyGenerator.generate(seed_value, 4)
		var model = CompositionConverter.convert(topology)
		var before := _count_overlaps(model)
		overlap_before += before
		var report: Dictionary = LayoutRefiner.refine(model, topology)
		if int(report.get("remaining_overlaps", -1)) < 0:
			failed_compositions += 1
			continue
		overlap_after += int(report.get("remaining_overlaps", 0))
		failed_routes += int(report.get("failed_routes", 0))
		routed_count += int(report.get("routed_connectors", 0))
		obstructed_routes += _count_obstructed_connectors(model)
		route_count += model.connectors.size()
		moved_total += int(report.get("moved_regions", 0))

	print("[INFO] 100 композиций: пересечений до=", overlap_before, ", после=", overlap_after)
	print("[INFO] Маршрутов=", route_count, ", построено=", routed_count, ", не удалось построить=", failed_routes, ", всё ещё заблокировано=", obstructed_routes)
	print("[INFO] Перемещений регионов (сумма по композициям)=", moved_total)

	if failed_compositions > 0:
		push_error("Layout refiner не обработал композиций: %d" % failed_compositions)
		get_tree().quit(1)
		return
	if overlap_after != 0:
		push_error("После refinement остались пересечения регионов: %d" % overlap_after)
		get_tree().quit(1)
		return
	if failed_routes != 0 or routed_count != route_count:
		push_error("Не все коннекторы получили маршрут: построено %d / %d, ошибок %d." % [routed_count, route_count, failed_routes])
		get_tree().quit(1)
		return
	if obstructed_routes != 0:
		push_error("После refinement остались заблокированные маршруты: %d" % obstructed_routes)
		get_tree().quit(1)
		return

	print("=== SPATIAL COMPOSITION LAYOUT REFINER TEST PASSED ===")
	get_tree().quit(0)


func _count_overlaps(model) -> int:
	var ids: Array = model.regions.keys()
	var count := 0
	for i in range(ids.size()):
		var a: PackedVector2Array = _to_points(model.regions[str(ids[i])].get("polygon", []))
		for j in range(i + 1, ids.size()):
			var b: PackedVector2Array = _to_points(model.regions[str(ids[j])].get("polygon", []))
			if _polygons_intersect(a, b):
				count += 1
	return count


func _polygons_intersect(a: PackedVector2Array, b: PackedVector2Array) -> bool:
	for i in range(a.size()):
		for j in range(b.size()):
			if Geometry2D.segment_intersects_segment(a[i], a[(i + 1) % a.size()], b[j], b[(j + 1) % b.size()]) != null:
				return true
	return Geometry2D.is_point_in_polygon(a[0], b) or Geometry2D.is_point_in_polygon(b[0], a)


func _to_points(values: Array) -> PackedVector2Array:
	var result := PackedVector2Array()
	for value in values:
		result.append(Vector2(float(value[0]), float(value[1])))
	return result


func _count_obstructed_connectors(model) -> int:
	var count := 0
	for connector_value: Variant in model.connectors.values():
		var connector: Dictionary = connector_value
		var from_port: Dictionary = model.ports.get(str(connector.get("from_port_id", "")), {})
		var to_port: Dictionary = model.ports.get(str(connector.get("to_port_id", "")), {})
		if from_port.is_empty() or to_port.is_empty():
			count += 1
			continue
		var ignored := [str(from_port.get("region_id", "")), str(to_port.get("region_id", ""))]
		var path: Array = connector.get("path", [])
		var blocked := false
		for region_id_value: Variant in model.regions.keys():
			var region_id := str(region_id_value)
			if ignored.has(region_id):
				continue
			var polygon: PackedVector2Array = _to_points(model.regions[region_id].get("polygon", []))
			for segment_index in range(path.size() - 1):
				var a := Vector2(float(path[segment_index][0]), float(path[segment_index][1]))
				var b := Vector2(float(path[segment_index + 1][0]), float(path[segment_index + 1][1]))
				if Geometry2D.is_point_in_polygon((a + b) * 0.5, polygon):
					blocked = true
					break
				for edge_index in range(polygon.size()):
					if Geometry2D.segment_intersects_segment(a, b, polygon[edge_index], polygon[(edge_index + 1) % polygon.size()]) != null:
						blocked = true
						break
				if blocked:
					break
			if blocked:
				break
		if blocked:
			count += 1
	return count
