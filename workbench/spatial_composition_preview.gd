extends VBoxContainer

const GeneratorScript = preload("res://abstract_level/generation/backbone_topology_generator.gd")
const ConverterScript = preload("res://abstract_level/generation/backbone_topology_to_spatial_composition.gd")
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
		parent.set_tab_title(get_index(), "Пространство")
	_generate()


func _generate() -> void:
	var seed_value := int(_seed_spin.value)
	var branch_count := int(_branch_spin.value)
	var topology: Dictionary = GeneratorScript.generate(seed_value, branch_count)
	var composition: SpatialCompositionModel = ConverterScript.convert(topology)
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
	if valid:
		_issues_label.text = "Топология преобразована. Геометрия регионов схематическая; физическая проходимость пока не проверяется."
	else:
		var messages: Array[String] = []
		for issue_value: Variant in issues:
			if typeof(issue_value) == TYPE_DICTIONARY:
				messages.append("%s: %s" % [str(issue_value.get("code", "ERROR")), str(issue_value.get("message", ""))])
		_issues_label.text = "\n".join(messages)
