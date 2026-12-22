extends VBoxContainer

const GeneratorScript = preload("res://abstract_level/generation/backbone_topology_generator.gd")
const ConverterScript = preload("res://abstract_level/generation/backbone_topology_to_spatial_composition.gd")
const RefinerScript = preload("res://gameplay/spatial_composition_layout_refiner.gd")
const AnalyzerScript = preload("res://gameplay/spatial_composition_analyzer.gd")
const ValidatorScript = preload("res://gameplay/spatial_composition_validator.gd")

@onready var _seed_spin: SpinBox = %SeedSpinBox
@onready var _branch_spin: SpinBox = %BranchCountSpinBox
@onready var _status_label: Label = %CompositionStatus
@onready var _stats_label: Label = %StatsLabel
@onready var _canvas: Control = %CompositionCanvas
@onready var _issues_label: Label = %IssuesLabel


func _ready() -> void:
	%GenerateButton.pressed.connect(_generate)
	var parent := get_parent()
	if parent is TabContainer:
		# TabContainer updates its internal tab list after child initialization.
		# Defer the title assignment so the new tab is already registered.
		parent.call_deferred("set_tab_title", get_index(), "Пространство")
	_generate()


func _generate() -> void:
	var seed_value := int(_seed_spin.value)
	var branch_count := int(_branch_spin.value)
	var topology: Dictionary = GeneratorScript.generate(seed_value, branch_count)
	var composition: SpatialCompositionModel = ConverterScript.convert(topology)

	# Keep diagnostics separate from structural validation. The refiner changes
	# only the spatial composition, never the source topology or its semantics.
	var before_report: Dictionary = AnalyzerScript.analyze(composition)
	var refinement_report: Dictionary = RefinerScript.refine(composition, topology)
	var after_report: Dictionary = AnalyzerScript.analyze(composition)
	var issues: Array = ValidatorScript.validate(composition, true)
	_canvas.call("set_composition", composition)

	var errors := 0
	for issue_value: Variant in issues:
		if typeof(issue_value) == TYPE_DICTIONARY and str(issue_value.get("severity", "ERROR")) == "ERROR":
			errors += 1
	var valid := errors == 0
	_status_label.text = "КОМПОЗИЦИЯ VALID" if valid else "КОМПОЗИЦИЯ INVALID · %d" % errors
	_status_label.modulate = Color("#82D6A4") if valid else Color("#F08080")
	_stats_label.text = "Seed: %d    Регионы: %d    Коннекторы: %d    Порты: %d    Ориентиры: %d" % [
		seed_value,
		composition.regions.size(),
		composition.connectors.size(),
		composition.ports.size(),
		composition.landmarks.size()
	]

	var overlap_before := int(before_report.get("overlap_count", -1))
	var overlap_after := int(after_report.get("overlap_count", -1))
	var obstructed_after := int(after_report.get("obstructed_connector_count", -1))
	var failed_routes := int(refinement_report.get("failed_routes", -1))
	var routed_routes := int(refinement_report.get("routed_connectors", -1))
	var expected_routes := composition.connectors.size()
	var diagnostics_ok := (
		overlap_after == 0
		and obstructed_after == 0
		and failed_routes == 0
		and routed_routes == expected_routes
	)

	var summary := "Геометрия: пересечения %d → %d; заблокированные связи %d; маршруты %d/%d; смещено регионов %d." % [
		overlap_before,
		overlap_after,
		obstructed_after,
		routed_routes,
		expected_routes,
		int(refinement_report.get("moved_regions", 0))
	]
	if valid and diagnostics_ok:
		_issues_label.text = summary + " Структурная проверка пройдена."
	elif not valid:
		var messages: Array[String] = [summary]
		for issue_value: Variant in issues:
			if typeof(issue_value) == TYPE_DICTIONARY:
				messages.append("%s: %s" % [str(issue_value.get("code", "ERROR")), str(issue_value.get("message", ""))])
		_issues_label.text = "\n".join(messages)
	else:
		_issues_label.text = summary + " ВНИМАНИЕ: пространственная диагностика обнаружила проблемы."
