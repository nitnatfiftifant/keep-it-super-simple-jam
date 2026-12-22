extends VBoxContainer

const GeneratorScript = preload(
	"res://abstract_level/generation/backbone_topology_generator.gd"
)

@onready var _seed_spin: SpinBox = %SeedSpinBox
@onready var _branch_spin: SpinBox = %BranchCountSpinBox
@onready var _stats_label: Label = %StatsLabel
@onready var _status_label: Label = %TopologyStatus
@onready var _graph_view: Control = %GraphView


func _ready() -> void:
	%GenerateButton.pressed.connect(_generate)

	var parent := get_parent()
	if parent is TabContainer:
		parent.set_tab_title(get_index(), "Топология")

	_generate()


func _generate() -> void:
	var seed_value := int(_seed_spin.value)
	var branch_count := int(_branch_spin.value)

	var topology: Dictionary = GeneratorScript.generate(
		seed_value,
		branch_count
	)

	_graph_view.set_topology(topology)

	var evaluation: Dictionary = topology.get(
		"evaluation",
		{}
	)

	var valid := bool(evaluation.get("valid", false))

	_status_label.text = (
		"СТРУКТУРА VALID"
		if valid
		else "СТРУКТУРА INVALID"
	)

	_status_label.modulate = (
		Color("#82D6A4")
		if valid
		else Color("#F08080")
	)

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
		var issues: Array = evaluation.get("issues", [])
		for issue: Variant in issues:
			push_warning("Topology: " + str(issue))
