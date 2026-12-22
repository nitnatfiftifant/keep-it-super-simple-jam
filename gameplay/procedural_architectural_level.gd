extends "res://gameplay/architectural_blockout_builder.gd"
class_name ProceduralArchitecturalLevel

const SpatialDemand = preload(
	"res://abstract_level/generation/level_design_spatial_demand.gd"
)

const SpatialComposer = preload(
	"res://abstract_level/generation/level_design_spatial_composer.gd"
)

@export_group("Procedural Generation")

@export var start_location_id := "start"
@export var start_space_id := ""
@export var generate_on_ready := true


class RuntimeQuestContext:
    extends RefCounted

    var start_location_id: String = "start"
    var entities: Dictionary = {}


func _ready() -> void:
    if generate_on_ready:
        generate_level()


func generate_level() -> bool:
    print("")
    print("========================================")
    print(" PROCEDURAL ARCHITECTURAL GENERATION")
    print("========================================")

    # 1. Load semantic level design.
    if not FileAccess.file_exists(design_path):
        push_error("[PIPELINE] Design file not found: " + design_path)
        return false

    var parsed: Variant = JSON.parse_string(
        FileAccess.get_file_as_string(design_path)
    )

    if typeof(parsed) != TYPE_DICTIONARY:
        push_error("[PIPELINE] Invalid LevelDesign JSON.")
        return false

    var design: LevelDesignModel = (
        LevelDesignModelScript.from_dictionary(parsed)
    )

    if _has_errors(design.source_issues):
        _print_issues(design.source_issues, "LEVEL DESIGN")
        return false

    print(
		"[1] LevelDesignModel: spaces=%d transitions=%d"
        % [design.spaces.size(), design.transitions.size()]
    )

    # 2. Resolve the starting space.
    var resolved_start := _resolve_start_space(design)

    if resolved_start.is_empty():
        push_error("[PIPELINE] Cannot resolve start space.")
        return false

    print("[2] Start space: " + resolved_start)

    # 3. Convert semantic requirements into Spatial Demand.
    var demand: Dictionary = SpatialDemand.build(
        design,
        {"start_space_id": resolved_start}
    )

    if _has_errors(demand.get("source_issues", [])):
        _print_issues(demand.source_issues, "SPATIAL DEMAND")
        return false

    print(
		"[3] Spatial Demand: spaces=%d transitions=%d"
        % [
            demand.spaces.size(),
            demand.transitions.size()
        ]
    )

    # 4. Compose actual architectural layout.
    var composition: Dictionary = SpatialComposer.compose(
        design,
        demand,
        {"start_space_id": resolved_start}
    )

    if not bool(composition.get("success", false)):
        _print_issues(composition.get("issues", []), "SPATIAL COMPOSER")
        return false

    var layout: Dictionary = composition.layout

    print(
		"[4] Architectural Layout: spaces=%d transitions=%d vertical=%d floors=%d"
        % [
            layout.spaces.size(),
            layout.transitions.size(),
            layout.vertical_transitions.size(),
            int(composition.get("floor_count", 1))
        ]
    )

    # 5. Connect to the existing architectural builder.
    var quest_context := RuntimeQuestContext.new()

    quest_context.start_location_id = str(
        design.spaces[resolved_start].get(
            "quest_location_id",
            start_location_id
        )
    )

    quest_context.entities = {}

    print("[5] Calling ArchitecturalBlockoutBuilder...")

    var success := build_architecture(
        quest_context,
        design,
        layout
    )

    if not success:
        _print_issues(architecture_issues, "ARCHITECTURAL BUILDER")
        push_error("[PIPELINE] Architectural synthesis failed.")
        return false

    print("")
    print("========================================")
    print(" GENERATION COMPLETE")
    print("========================================")
    print(
		"Spaces: %d | Floors: %d | Horizontal transitions: %d | Vertical transitions: %d"
        % [
            layout.spaces.size(),
            int(composition.get("floor_count", 1)),
            layout.transitions.size(),
            layout.vertical_transitions.size()
        ]
    )

    return true


func _resolve_start_space(design: LevelDesignModel) -> String:
    if not start_space_id.is_empty():
        if design.spaces.has(start_space_id):
            return start_space_id

        push_warning(
			"[PIPELINE] Configured start_space_id does not exist."
        )

    # Find a space associated with the requested quest location.
    for space_id: String in design.spaces:
        var space: Dictionary = design.spaces[space_id]

        if str(space.get("quest_location_id", "")) == start_location_id:
            return space_id

    # Deterministic fallback.
    var ids: Array = design.spaces.keys()
    ids.sort()

    if ids.is_empty():
        return ""

    return str(ids[0])


func _has_errors(issues: Array) -> bool:
    for issue_value: Variant in issues:
        if typeof(issue_value) != TYPE_DICTIONARY:
            continue

        var issue: Dictionary = issue_value

        if str(issue.get("severity", "")).to_upper() == "ERROR":
            return true

    return false


func _print_issues(issues: Array, source: String) -> void:
    for issue_value: Variant in issues:
        if typeof(issue_value) == TYPE_DICTIONARY:
            var issue: Dictionary = issue_value

            print(
				"[%s][%s] %s"
                % [
                    source,
                    str(issue.get("severity", "INFO")),
                    str(issue.get("message", issue.get("code", "")))
                ]
            )
        else:
            print("[%s] %s" % [source, str(issue_value)])
