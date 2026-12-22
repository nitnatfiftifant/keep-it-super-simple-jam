extends VBoxContainer

const ConverterScript = preload("res://abstract_level/generation/backbone_topology_to_spatial_composition.gd")
const SemanticFieldScript = preload("res://abstract_level/generation/spatial_semantic_field_generator.gd")
const RefinerScript = preload("res://gameplay/spatial_composition_layout_refiner.gd")
const AnalyzerScript = preload("res://gameplay/spatial_composition_analyzer.gd")
const ValidatorScript = preload("res://gameplay/spatial_composition_validator.gd")

@onready var _profile_option: OptionButton = %ProfileOption
@onready var _field_option: OptionButton = %FieldOption
@onready var _source_label: Label = %TopologySourceLabel
@onready var _status_label: Label = %CompositionStatus
@onready var _stats_label: Label = %StatsLabel
@onready var _canvas: Control = %CompositionCanvas
@onready var _issues_label: RichTextLabel = %IssuesLabel

var _source_topology: Dictionary = {}
var _last_profile_id := "balanced"


func _ready() -> void:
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
	_profile_option.select(0)
	_field_option.select(0)
	_profile_option.item_selected.connect(_on_profile_selected)
	_field_option.item_selected.connect(_on_field_selected)
	var parent := get_parent()
	if parent is TabContainer:
		# A dynamically inserted TabContainer child can enter _ready() before
		# TabContainer has synchronized its internal TabBar. Wait one frame
		# before assigning the title; otherwise get_index() may be 5 while
		# the TabBar still reports only five tabs (valid indices 0..4).
		await get_tree().process_frame
		if is_instance_valid(parent) and get_parent() == parent:
			var tab_index := get_index()
			if tab_index >= 0 and tab_index < parent.get_tab_count():
				parent.set_tab_title(tab_index, "Пространство")
	var topology_preview := parent.get_node_or_null("TopologyPreview") if parent != null else null
	if topology_preview != null:
		if topology_preview.has_signal("topology_generated"):
			topology_preview.topology_generated.connect(_on_topology_generated)
		if topology_preview.has_method("get_current_topology"):
			_on_topology_generated(topology_preview.get_current_topology())
	if _source_topology.is_empty():
		_status_label.text = "ОЖИДАНИЕ ТОПОЛОГИИ"
		_issues_label.text = "Сначала сгенерируйте топологию на вкладке «Топология». Пространственная композиция строится из неё, а не независимо."


func _on_topology_generated(topology: Dictionary) -> void:
	_source_topology = topology.duplicate(true)
	_build_composition()


func _on_profile_selected(index: int) -> void:
	_last_profile_id = str(_profile_option.get_item_metadata(index))
	_build_composition()


func _on_field_selected(index: int) -> void:
	_canvas.call("set_field_mode", str(_field_option.get_item_metadata(index)))


func _build_composition() -> void:
	if _source_topology.is_empty():
		return
	var topology := _source_topology.duplicate(true)
	var seed_value := int(topology.get("seed", 0))
	var branch_count := int(topology.get("branches", []).size())
	var composition: SpatialCompositionModel = ConverterScript.convert(topology)
	var field_report: Dictionary = SemanticFieldScript.apply(composition, topology, _last_profile_id)
	var before_report: Dictionary = AnalyzerScript.analyze(composition)
	var refinement_report: Dictionary = RefinerScript.refine(composition, topology)
	var after_report: Dictionary = AnalyzerScript.analyze(composition)
	var issues: Array = ValidatorScript.validate(composition, true)
	_canvas.call("set_composition", composition)
	_canvas.call("set_field_mode", str(_field_option.get_item_metadata(_field_option.selected)))
	_source_label.text = "Источник: Seed %d · ветвей %d · узлов %d · рёбер %d" % [
		seed_value, branch_count, composition.regions.size(), composition.connectors.size()
	]
	var errors := 0
	for issue_value: Variant in issues:
		if typeof(issue_value) == TYPE_DICTIONARY and str(issue_value.get("severity", "ERROR")) == "ERROR":
			errors += 1
	var valid := errors == 0
	_status_label.text = "КОМПОЗИЦИЯ VALID" if valid else "КОМПОЗИЦИЯ INVALID · %d" % errors
	_status_label.modulate = Color("#82D6A4") if valid else Color("#F08080")
	_stats_label.text = "Профиль: %s    Tension: %.2f    Openness: %.2f    Средняя ширина связи: %.2f" % [
		_last_profile_id,
		float(field_report.get("average_tension", 0.0)),
		float(field_report.get("average_openness", 0.0)),
		float(field_report.get("average_connector_width", 0.0))
	]
	var overlap_before := int(before_report.get("overlap_count", -1))
	var overlap_after := int(after_report.get("overlap_count", -1))
	var obstructed_after := int(after_report.get("obstructed_connector_count", -1))
	var failed_routes := int(refinement_report.get("failed_routes", -1))
	var routed_routes := int(refinement_report.get("routed_connectors", -1))
	var expected_routes := composition.connectors.size()
	var diagnostics_ok := overlap_after == 0 and obstructed_after == 0 and failed_routes == 0 and routed_routes == expected_routes
	var summary := "Профиль: %s. Пересечения %d → %d; заблокированные связи %d; маршруты %d/%d; смещено регионов %d." % [
		_last_profile_id, overlap_before, overlap_after, obstructed_after, routed_routes, expected_routes, int(refinement_report.get("moved_regions", 0))
	]
	if valid and diagnostics_ok:
		_issues_label.text = summary + " Поля применены к геометрии и ширине связей; проверки пройдены."
	elif not valid:
		var messages: Array[String] = [summary]
		for issue_value: Variant in issues:
			if typeof(issue_value) == TYPE_DICTIONARY:
				messages.append("%s: %s" % [str(issue_value.get("code", "ERROR")), str(issue_value.get("message", ""))])
		_issues_label.text = "\n".join(messages)
	else:
		_issues_label.text = summary + " ВНИМАНИЕ: пространственная диагностика обнаружила проблемы."
