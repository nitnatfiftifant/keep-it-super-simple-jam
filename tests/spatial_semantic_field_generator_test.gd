extends Node

const GeneratorScript = preload("res://abstract_level/generation/backbone_topology_generator.gd")
const ConverterScript = preload("res://abstract_level/generation/backbone_topology_to_spatial_composition.gd")
const SemanticFieldScript = preload("res://abstract_level/generation/spatial_semantic_field_generator.gd")
const RefinerScript = preload("res://gameplay/spatial_composition_layout_refiner.gd")
const ValidatorScript = preload("res://gameplay/spatial_composition_validator.gd")


func _ready() -> void:
	_run_tests()


func _run_tests() -> void:
	var topology: Dictionary = GeneratorScript.generate(71239, 5)
	var balanced: SpatialCompositionModel = ConverterScript.convert(topology)
	var tense: SpatialCompositionModel = ConverterScript.convert(topology)
	var open: SpatialCompositionModel = ConverterScript.convert(topology)

	var balanced_report: Dictionary = SemanticFieldScript.apply(balanced, topology, "balanced")
	var tense_report: Dictionary = SemanticFieldScript.apply(tense, topology, "high_tension")
	var open_report: Dictionary = SemanticFieldScript.apply(open, topology, "open_exploration")

	if not _check_fields(balanced):
		return
	if float(tense_report.average_tension) <= float(open_report.average_tension):
		_fail("Профиль high_tension не создаёт более высокого среднего напряжения, чем open_exploration.")
		return
	if float(open_report.average_openness) <= float(tense_report.average_openness):
		_fail("Профиль open_exploration не создаёт более высокую среднюю открытость.")
		return

	var balanced_area := _total_area(balanced)
	var tense_area := _total_area(tense)
	var open_area := _total_area(open)
	if open_area <= tense_area * 1.08:
		_fail("Профили не дают заметно разную геометрию: tense=%.2f open=%.2f." % [tense_area, open_area])
		return
	if float(tense_report.get("average_connector_width", 0.0)) >= float(open_report.get("average_connector_width", 0.0)):
		_fail("Высокое напряжение не сужает связи относительно открытого профиля.")
		return
	print("[УСПЕХ] Семантические поля создают разные значения tension/openness.")
	print("[INFO] Средняя ширина связей: high_tension=%.2f, open_exploration=%.2f" % [float(tense_report.average_connector_width), float(open_report.average_connector_width)])
	print("[INFO] Площадь регионов: high_tension=%.2f, balanced=%.2f, open_exploration=%.2f" % [tense_area, balanced_area, open_area])

	var area_before_refine := _total_area(open)
	var width_before_refine := _average_connector_width(open)
	var refinement: Dictionary = RefinerScript.refine(open, topology)
	var area_after_refine := _total_area(open)
	var width_after_refine := _average_connector_width(open)
	if absf(area_after_refine - area_before_refine) > maxf(0.5, area_before_refine * 0.015):
		_fail("LayoutRefiner изменил размеры, заданные openness: до=%.2f после=%.2f." % [area_before_refine, area_after_refine])
		return
	if absf(width_after_refine - width_before_refine) > 0.001:
		_fail("LayoutRefiner изменил семантическую ширину связей: до=%.3f после=%.3f." % [width_before_refine, width_after_refine])
		return
	if int(refinement.get("failed_routes", -1)) != 0:
		_fail("После применения semantic fields LayoutRefiner не построил все маршруты.")
		return
	var issues: Array = ValidatorScript.validate(open, true)
	if not issues.is_empty():
		_fail("Композиция после semantic fields не прошла валидацию: %s" % _format_issues(issues))
		return
	print("[УСПЕХ] LayoutRefiner сохраняет размеры регионов, заданные openness.")
	print("[УСПЕХ] Композиция после полей и refinement проходит структурную валидацию.")
	print("=== SPATIAL SEMANTIC FIELD GENERATOR TEST PASSED ===")
	get_tree().quit(0)


func _check_fields(model: SpatialCompositionModel) -> bool:
	for field_id in ["backbone_progress", "optional_branch", "tension", "openness", "connector_tension"]:
		if not model.fields.has(field_id):
			_fail("Отсутствует поле %s." % field_id)
			return false
		var values: Dictionary = model.fields[field_id].get("values", {})
		var expected_size := model.connectors.size() if field_id == "connector_tension" else model.regions.size()
		if values.size() != expected_size:
			_fail("Поле %s содержит %d значений, ожидалось %d." % [field_id, values.size(), expected_size])
			return false
	for region_id: String in model.regions:
		var region: Dictionary = model.regions[region_id]
		if float(region.get("geometry_scale", 0.0)) <= 0.0:
			_fail("Для региона %s не задан geometry_scale." % region_id)
			return false
	return true


func _total_area(model: SpatialCompositionModel) -> float:
	var total := 0.0
	for region_id: String in model.regions:
		var polygon: Array = model.regions[region_id].get("polygon", [])
		var area := 0.0
		for index in range(polygon.size()):
			var a: Array = polygon[index]
			var b: Array = polygon[(index + 1) % polygon.size()]
			area += float(a[0]) * float(b[1]) - float(b[0]) * float(a[1])
		total += absf(area) * 0.5
	return total


func _average_connector_width(model: SpatialCompositionModel) -> float:
	if model.connectors.is_empty():
		return 0.0
	var total := 0.0
	for connector_id: String in model.connectors:
		total += float(model.connectors[connector_id].get("width", 0.0))
	return total / float(model.connectors.size())


func _format_issues(issues: Array) -> String:
	var messages: Array[String] = []
	for issue_value: Variant in issues:
		if typeof(issue_value) == TYPE_DICTIONARY:
			messages.append("%s: %s" % [str(issue_value.get("code", "ERROR")), str(issue_value.get("message", ""))])
	return " | ".join(messages)


func _fail(message: String) -> void:
	push_error(message)
	print("=== SPATIAL SEMANTIC FIELD GENERATOR TEST FAILED ===")
	get_tree().quit(1)
