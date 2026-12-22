extends Node

const DemandBuilder = preload(
	"res://abstract_level/generation/level_design_spatial_demand.gd"
)
const LevelDesignModelScript = preload(
	"res://abstract_level/model/level_design_model.gd"
)

func _ready() -> void:
	var path := "res://tests/fixtures/multilevel_level_design.json"
	var data: Dictionary = JSON.parse_string(
		FileAccess.get_file_as_string(path)
	)

	var design = LevelDesignModelScript.from_dictionary(data)

	var demand := DemandBuilder.build(
		design,
		{"start_space_id": "atrium_ground"}
	)

	var report := DemandBuilder.analyze(demand, {
		"start_space_id": "atrium_ground",
		"floor_area_budget_m2": 500.0,
		"available_floor_count": 2
	})

	print("=== SPATIAL DEMAND ===")
	print("Spaces: ", demand.spaces.size())
	print("Transitions: ", demand.transitions.size())
	print("Vertical transitions: ", report.vertical_transition_count)
	print("Minimum area: ", report.estimated_minimum_total_area_m2)
	print("Preferred area: ", report.estimated_preferred_total_area_m2)
	print("Required floors: ", report.estimated_required_floor_count)
	print("Status: ", report.status)

	for issue in demand.source_issues:
		print(issue)

	for error in report.errors:
		push_error(str(error))

	for warning in report.warnings:
		push_warning(str(warning))
