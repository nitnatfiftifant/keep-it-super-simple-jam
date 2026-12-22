extends VBoxContainer

const GeneratorScript = preload("res://abstract_level/generation/backbone_topology_generator.gd")
const ConverterScript = preload("res://abstract_level/generation/backbone_topology_to_spatial_composition.gd")
const SemanticFieldScript = preload("res://abstract_level/generation/spatial_semantic_field_generator.gd")
const RefinerScript = preload("res://gameplay/spatial_composition_layout_refiner.gd")
const AnalyzerScript = preload("res://gameplay/spatial_composition_analyzer.gd")
const ValidatorScript = preload("res://gameplay/spatial_composition_validator.gd")

@onready var _seed_spin: SpinBox = %SeedSpinBox
@onready var _branch_spin: SpinBox = %BranchCountSpinBox
@onready var _profile_option: OptionButton = %ProfileOption
@onready var _field_option: OptionButton = %FieldOption
@onready var _status_label: Label = %CompositionStatus
@onready var _stats_label: Label = %StatsLabel
@onready var _canvas: Control = %CompositionCanvas
@onready var _issues_label: Label = %IssuesLabel


func _ready() -> void:
	%GenerateButton.pressed.connect(_generate)
	_profile_option.add_item("Сбалансированный", 0)
	_profile_option.set_item_metadata(0, "balanced")
	_profile_option.add_item("Высокое напряжение", 1)
	_profile_option.set_item_metadata(1, "high_tension")
	_profile_option.add_item("Открытое исследование", 2)
	_profile_option.set_item_metadata(2, "open_exploration")
	_field_option.add_item("Роли", 0)
	_field_option.set_item_metadata(0, "role")
	_field_option.add_item("Напряжение", 1)
	_field_option.set_item_metadata(1, "tension")
	_field_option.add_item("Открытость", 2)
	_field_option.set_item_metadata(2, "openness")
	_profile_option.item_selected.connect(_on_profile_selected)
	_field_option.item_selected.connect(_on_field_selected)
	var parent := get_parent()
	if parent is TabContainer:
		parent.call_deferred("set_tab_title", get_index(), "Пространство")
	_generate()


func _on_profile_selected(_index: int) -> void:
	_generate()


func _on_field_selected(index: int) -> void:
	_canvas.call("set_field_mode", str(_field_option.get_item_metadata(index)))


func _generate() -> void:
	var seed_value := int(_seed_spin.value)
	var branch_count := int(_branch_spin.value)
	var profile_id := str(_profile_option.get_item_metadata(_profile_option.selected))
	var topology: Dictionary = GeneratorScript.generate(seed_value, branch_count)
	var composition: SpatialCompositionModel = ConverterScript.convert(topology)
	var field_report: Dictionary = SemanticFieldScript.apply(composition, topology, profile_id)

	var before_report: Dictionary = AnalyzerScript.analyze(composition)
	var refinement_report: Dictionary = RefinerScript.refine(composition, topology)
	var after_report: Dictionary = AnalyzerScript.analyze(composition)
	var issues: Array = ValidatorScript.validate(composition, true)
	_canvas.call("set_composition", composition)
	_canvas.call("set_field_mode", str(_field_option.get_item_metadata(_field_option.selected)))

	var errors := 0
	for issue_value: Variant in issues:
		if typeof(issue_value) == TYPE_DICTIONARY and str(issue_value.get("severity", "ERROR")) == "ERROR":
			errors += 1
	var valid := errors == 0
	_status_label.text = "КОМПОЗИЦИЯ VALID" if valid else "КОМПОЗИЦИЯ INVALID · %d" % errors
	_status_label.modulate = Color("#82D6A4") if valid else Color("#F08080")
	_stats_label.text = "Seed: %d    Регионы: %d    Связи: %d    Напряжение: %.2f    Открытость: %.2f" % [
		seed_value,
		composition.regions.size(),
		composition.connectors.size(),
		float(field_report.get("average_tension", 0.0)),
		float(field_report.get("average_openness", 0.0))
	]

	var overlap_before := int(before_report.get("overlap_count", -1))
	var overlap_after := int(after_report.get("overlap_count", -1))
	var obstructed_after := int(after_report.get("obstructed_connector_count", -1))
	var failed_routes := int(refinement_report.get("failed_routes", -1))
	var routed_routes := int(refinement_report.get("routed_connectors", -1))
	var expected_routes := composition.connectors.size()
	var diagnostics_ok := overlap_after == 0 and obstructed_after == 0 and failed_routes == 0 and routed_routes == expected_routes
	var summary := "Профиль: %s. Пересечения %d → %d; заблокированные связи %d; маршруты %d/%d; смещено регионов %d." % [
		profile_id,
		overlap_before,
		overlap_after,
		obstructed_after,
		routed_routes,
		expected_routes,
		int(refinement_report.get("moved_regions", 0))
	]
	if valid and diagnostics_ok:
		_issues_label.text = summary + " Поля применены, структурная и геометрическая проверки пройдены."
	elif not valid:
		var messages: Array[String] = [summary]
		for issue_value: Variant in issues:
			if typeof(issue_value) == TYPE_DICTIONARY:
				messages.append("%s: %s" % [str(issue_value.get("code", "ERROR")), str(issue_value.get("message", ""))])
		_issues_label.text = "\n".join(messages)
	else:
		_issues_label.text = summary + " ВНИМАНИЕ: пространственная диагностика обнаружила проблемы."
