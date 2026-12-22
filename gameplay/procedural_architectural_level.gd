
extends "res://gameplay/architectural_blockout_builder.gd"
class_name ProceduralArchitecturalLevel

const LevelModelScript = preload(
	"res://abstract_level/model/level_model.gd"
)
const SpatialDemand = preload(
	"res://abstract_level/generation/level_design_spatial_demand.gd"
)
const SpatialComposer = preload(
	"res://abstract_level/generation/level_design_spatial_composer.gd"
)

@export_group("Procedural Generation")
@export var start_space_id := ""
@export var start_location_id := ""
@export var generate_on_ready := true


func _ready() -> void:
    if generate_on_ready:
        generate_level()


func generate_level() -> bool:
    print("")
    print("========================================")
    print(" UNIFIED LEVEL PACKAGE GENERATION")
    print("========================================")

    # 1. Load complete Level Package.
    if not FileAccess.file_exists(design_path):
        push_error("[PACKAGE] File not found: " + design_path)
        return false

    var parsed: Variant = JSON.parse_string(
        FileAccess.get_file_as_string(design_path)
    )

    if typeof(parsed) != TYPE_DICTIONARY:
        push_error("[PACKAGE] Invalid JSON root.")
        return false

    var package = LevelModelScript.from_dictionary(parsed)

    if _has_errors(package.source_issues):
        _print_issues(package.source_issues, "PACKAGE")
        return false

    print(
		"[1] Level Package: id=%s | locations=%d | entities=%d"
        % [
            package.level_id,
            package.locations.size(),
            package.entities.size()
        ]
    )

    # 2. Require LevelDesign for architectural generation.
    if package.level_design == null:
        push_error(
			"[PACKAGE] Missing 'level_design' layer. "
            + "Quest Locations are not physical rooms. "
            + "Add a LevelDesign layer to this package."
        )
        return false

    var design: LevelDesignModel = package.level_design

    var design_issues: Array = package.validate_level_design()

    if _has_errors(design_issues):
        _print_issues(design_issues, "LEVEL DESIGN")
        return false

    print(
		"[2] LevelDesignModel: spaces=%d transitions=%d"
        % [
            design.spaces.size(),
            design.transitions.size()
        ]
    )

    # 3. Resolve physical starting space.
    var resolved_start := _resolve_start_space(
        design,
        package.start_location_id
    )

    if resolved_start.is_empty():
        push_error(
			"[PACKAGE] Cannot resolve start LevelSpace for Quest Location '%s'."
            % package.start_location_id
        )
        return false

    print("[3] Start space: " + resolved_start)

    # 4. Build spatial requirements.
    var demand: Dictionary = SpatialDemand.build(
        design,
        {"start_space_id": resolved_start}
    )

    if _has_errors(demand.get("source_issues", [])):
        _print_issues(
            demand.get("source_issues", []),
			"SPATIAL DEMAND"
        )
        return false

    print(
		"[4] Spatial Demand: spaces=%d transitions=%d"
        % [
            demand.get("spaces", {}).size(),
            demand.get("transitions", {}).size()
        ]
    )

    # 5. Compose physical layout.
    var composition: Dictionary = SpatialComposer.compose(
        design,
        demand,
        {"start_space_id": resolved_start}
    )

    if not bool(composition.get("success", false)):
        _print_issues(
            composition.get("issues", []),
			"SPATIAL COMPOSER"
        )
        return false

    var layout: Dictionary = composition.layout

    print(
		"[5] Architectural Layout: spaces=%d transitions=%d vertical=%d floors=%d"
        % [
            layout.get("spaces", []).size(),
            layout.get("transitions", []).size(),
            layout.get("vertical_transitions", []).size(),
            int(composition.get("floor_count", 1))
        ]
    )

    # 6. Build geometry using the complete LevelModel.
    print("[6] Calling ArchitecturalBlockoutBuilder...")

    var success := build_architecture(
        package,
        design,
        layout
    )

    if not success:
        _print_issues(
            architecture_issues,
			"ARCHITECTURAL BUILDER"
        )
        push_error("[PIPELINE] Architectural synthesis failed.")
        return false

    print("")
    print("========================================")
    print(" GENERATION COMPLETE")
    print("========================================")

    print(
		"Package: %s | Spaces: %d | Floors: %d | Horizontal: %d | Vertical: %d"
        % [
            package.level_id,
            layout.get("spaces", []).size(),
            int(composition.get("floor_count", 1)),
            layout.get("transitions", []).size(),
            layout.get("vertical_transitions", []).size()
        ]
    )

    return true


func _resolve_start_space(
    design: LevelDesignModel,
    quest_start_location_id: String
) -> String:

    # Explicit physical override.
    if not start_space_id.is_empty():
        if design.spaces.has(start_space_id):
            return start_space_id

        push_warning(
			"[PACKAGE] start_space_id '%s' does not exist."
            % start_space_id
        )

    var location_id := quest_start_location_id

    if not start_location_id.is_empty():
        location_id = start_location_id

    if location_id.is_empty():
        return ""

    var matching_ids: Array[String] = []

    for space_id: String in design.spaces:
        var space: Dictionary = design.spaces[space_id]

        if str(space.get("quest_location_id", "")) == location_id:
            matching_ids.append(space_id)

    if matching_ids.is_empty():
        return ""

    matching_ids.sort()

    # Prefer explicitly marked start space.
    for space_id: String in matching_ids:
        if bool(design.spaces[space_id].get("is_start", false)):
            return space_id

    # Deterministic fallback.
    return matching_ids[0]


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
				"[%s][%s][%s] %s"
                % [
                    source,
                    str(issue.get("severity", "INFO")),
                    str(issue.get("code", "")),
                    str(issue.get("message", ""))
                ]
            )
        else:
            print("[%s] %s" % [source, str(issue_value)])
