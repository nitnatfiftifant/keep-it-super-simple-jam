
extends "res://gameplay/spatial_composition_blockout_builder.gd"
class_name ProceduralSpatialBlockout

const TopologyGenerator = preload(
	"res://abstract_level/generation/backbone_topology_generator.gd"
)
const TopologyConverter = preload(
	"res://abstract_level/generation/backbone_topology_to_spatial_composition.gd"
)
const SemanticFieldGenerator = preload(
	"res://abstract_level/generation/spatial_semantic_field_generator.gd"
)
const LayoutRefiner = preload(
	"res://gameplay/spatial_composition_layout_refiner.gd"
)
const CompositionValidator = preload(
	"res://gameplay/spatial_composition_validator.gd"
)
const CompositionAnalyzer = preload(
	"res://gameplay/spatial_composition_analyzer.gd"
)

@export var generation_seed: int = 20261222
@export_range(2, 6) var branch_count: int = 4
@export_enum("balanced", "high_tension", "open_exploration")
var semantic_profile: String = "balanced"

@export var generate_on_ready := true
@export var create_camera := true

var generated_model: SpatialCompositionModel
var generation_report: Dictionary = {}


func _ready() -> void:
	if generate_on_ready:
		generate_level()


func generate_level() -> bool:
	clear_generated()
	_remove_generated_view()

	print("\n========== PROCEDURAL LEVEL GENERATION ==========")
	print("[1] Seed: ", generation_seed)

	# 1. Abstract topology.
	var topology: Dictionary = TopologyGenerator.generate(
		generation_seed,
		branch_count
	)

	var topology_report: Dictionary = TopologyGenerator.evaluate(topology)

	if not bool(topology_report.get("valid", false)):
		push_error("[PIPELINE] Invalid topology: %s" % str(topology_report.get("issues", [])))
		return false

	print(
		"[1] Topology: nodes=%d edges=%d cycles=%d"
		% [
			int(topology_report.get("node_count", 0)),
			int(topology_report.get("edge_count", 0)),
			int(topology_report.get("cycle_rank", 0))
		]
	)

	# 2. Topology -> spatial composition.
	generated_model = TopologyConverter.convert(topology)

	if generated_model == null or generated_model.regions.is_empty():
		push_error("[PIPELINE] Topology conversion produced no regions.")
		return false

	print(
		"[2] Spatial composition: regions=%d connectors=%d"
		% [
			generated_model.regions.size(),
			generated_model.connectors.size()
		]
	)

	# 3. Semantic fields affect actual geometry and corridor widths.
	var semantic_report: Dictionary = SemanticFieldGenerator.apply(
		generated_model,
		topology,
		semantic_profile
	)

	print(
		"[3] Semantic profile=%s tension=%.2f openness=%.2f"
		% [
			str(semantic_report.get("profile_id", semantic_profile)),
			float(semantic_report.get("average_tension", 0.0)),
			float(semantic_report.get("average_openness", 0.0))
		]
	)

	# 4. Resolve overlaps and route connectors.
	var refine_report: Dictionary = LayoutRefiner.refine(
		generated_model,
		topology
	)

	print(
		"[4] Layout: moved=%d overlaps=%d routed=%d failed=%d"
		% [
			int(refine_report.get("moved_regions", 0)),
			int(refine_report.get("remaining_overlaps", -1)),
			int(refine_report.get("routed_connectors", 0)),
			int(refine_report.get("failed_routes", 0))
		]
	)

	if int(refine_report.get("failed_routes", 0)) > 0:
		push_error("[PIPELINE] Some connectors could not be routed.")
		return false

	# 5. Structural validation.
	var issues: Array = CompositionValidator.validate(
		generated_model,
		true
	)

	var errors: Array = []
	for issue_value: Variant in issues:
		var issue: Dictionary = issue_value
		if str(issue.get("severity", "ERROR")) == "ERROR":
			errors.append(issue)

	if not errors.is_empty():
		for issue in errors:
			push_error(
				"[VALIDATION] %s: %s"
				% [
					str(issue.get("code", "UNKNOWN")),
					str(issue.get("message", ""))
				]
			)
		return false

	print("[5] Spatial composition validation passed.")

	# 6. Diagnostics. Warnings are reported, not silently discarded.
	var analysis: Dictionary = CompositionAnalyzer.analyze(generated_model)

	print(
		"[6] Analysis: overlaps=%d obstructed_connectors=%d"
		% [
			int(analysis.get("overlap_count", 0)),
			int(analysis.get("obstructed_connector_count", 0))
		]
	)

	# 7. Physical realization.
	var built := build_from_model(generated_model)

	if not built:
		push_error("[PIPELINE] 3D blockout construction failed.")
		return false

	if create_camera:
		_create_view(generated_model)

	generation_report = {
		"seed": generation_seed,
		"topology": topology_report,
		"semantic": semantic_report,
		"refinement": refine_report,
		"analysis": analysis,
		"validation_issues": issues,
		"success": true
	}

	print("========== GENERATION COMPLETE ==========\n")
	return true


func _remove_generated_view() -> void:
	for node_name in ["GeneratedCamera", "GeneratedLight", "GeneratedEnvironment"]:
		var node := get_node_or_null(node_name)
		if node != null:
			node.queue_free()



func _create_view(model: SpatialCompositionModel) -> void:
	var bounds := Rect2()
	var has_bounds := false

	for region_value: Variant in model.regions.values():
		var region: Dictionary = region_value
		var polygon := _read_polygon(region.get("polygon", []))

		for point in polygon:
			if not has_bounds:
				bounds = Rect2(point, Vector2.ZERO)
				has_bounds = true
			else:
				bounds = bounds.expand(point)

	if not has_bounds:
		push_error("[VIEW] No geometry bounds.")
		return

	var center_2d := bounds.get_center()
	var span := maxf(bounds.size.x, bounds.size.y)
	var distance := maxf(span * 1.25, 20.0)

	var camera := Camera3D.new()
	camera.name = "GeneratedCamera"
	camera.fov = 55.0
	add_child(camera)

	var camera_position := Vector3(
		center_2d.x + distance * 0.55,
		distance * 0.9,
		center_2d.y + distance * 0.75
	)
	var target := Vector3(center_2d.x, 0.0, center_2d.y)

	camera.look_at_from_position(
		camera_position,
		target,
		Vector3.UP
	)
	camera.current = true

	var light := DirectionalLight3D.new()
	light.name = "GeneratedLight"
	light.rotation_degrees = Vector3(-55.0, -30.0, 0.0)
	light.light_energy = 1.2
	add_child(light)

	var environment_node := WorldEnvironment.new()
	environment_node.name = "GeneratedEnvironment"

	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.055, 0.065, 0.075)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.55, 0.58, 0.62)
	env.ambient_light_energy = 0.7

	environment_node.environment = env
	add_child(environment_node)
