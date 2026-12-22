extends VBoxContainer

signal topology_generated(topology: Dictionary)

const GeneratorScript = preload("res://abstract_level/generation/backbone_topology_generator.gd")
const SpatialPreviewScene = preload("res://workbench/spatial_composition_preview.tscn")

@onready var _seed_spin: SpinBox = %SeedSpinBox
@onready var _branch_spin: SpinBox = %BranchCountSpinBox
@onready var _stats_label: Label = %StatsLabel
@onready var _status_label: Label = %TopologyStatus
@onready var _graph_view: Control = %GraphView

var _current_topology: Dictionary = {}


func _ready() -> void:
	%GenerateButton.pressed.connect(_generate)
	var parent := get_parent()
	if parent is TabContainer:
		parent.set_tab_title(get_index(), "Топология")
		if parent.get_node_or_null("SpatialCompositionPreview") == null:
			var spatial_preview := SpatialPreviewScene.instantiate()
			spatial_preview.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			spatial_preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
			parent.call_deferred("add_child", spatial_preview)
	_generate()


func get_current_topology() -> Dictionary:
	return _current_topology.duplicate(true)


func _generate() -> void:
	var seed_value := int(_seed_spin.value)
	var branch_count := int(_branch_spin.value)
	_current_topology = GeneratorScript.generate(seed_value, branch_count)
	_graph_view.set_topology(_current_topology)
	var evaluation: Dictionary = _current_topology.get("evaluation", {})
	var valid := bool(evaluation.get("valid", false))
	_status_label.text = "СТРУКТУРА VALID" if valid else "СТРУКТУРА INVALID"
	_status_label.modulate = Color("#82D6A4") if valid else Color("#F08080")
	_stats_label.text = (
		"Seed: %d    Узлы: %d    Рёбра: %d    "
		+ "Ветви: %d    Cycle rank: %d    Мосты: %d"
	) % [
		seed_value,
		int(evaluation.get("node_count", 0)),
		int(evaluation.get("edge_count", 0)),
		int(evaluation.get("branch_count", 0)),
		int(evaluation.get("cycle_rank", 0)),
		int(evaluation.get("bridge_count", 0))
	]
	if not valid:
		for issue: Variant in evaluation.get("issues", []):
			push_warning("Topology: " + str(issue))
	topology_generated.emit(_current_topology.duplicate(true))
