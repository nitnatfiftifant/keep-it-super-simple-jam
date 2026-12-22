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
	print("[УСПЕХ] Семантические поля создают разные значения tension/openness.")
	print("[INFO] Площадь регионов: high_tension=%.2f, balanced=%.2f, open_exploration=%.2f" % [tense_area, balanced_area, open_area])

	var area_before_refine := _total_area(open)
	var refinement: Dictionary = RefinerScript.refine(open, topology)
	var area_after_refine := _total_area(open)
	if absf(area_after_refine - area_before_refine) > maxf(0.5, area_before_refine * 0.015):
		_fail("LayoutRefiner изменил размеры, заданные openness: до=%.2f после=%.2f." % [area_before_refine, area_after_refine])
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
	for field_id in ["backbone_progress", "optional_branch", "tension", "openness"]:
		if not model.fields.has(field_id):
			_fail("Отсутствует поле %s." % field_id)
			return false
		var values: Dictionary = model.fields[field_id].get("values", {})
		if values.size() != model.regions.size():
			_fail("Поле %s содержит %d значений для %d регионов." % [field_id, values.size(), model.regions.size()])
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
