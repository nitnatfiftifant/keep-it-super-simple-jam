extends "res://gameplay/architectural_blockout_builder.gd"
class_name ProceduralArchitecturalLevel

const LevelModelScript = preload(
    "res://abstract_level/model/level_model.gd"
)
const SpatialDemand = preload(
    "res://abstract_level/generation/level_design_spatial_demand.gd"
)
const SpatialComposerV3 = preload(
    "res://abstract_level/generation/level_design_spatial_composer_v3.gd"
)
const QuestBootstrapAdapter = preload(
    "res://abstract_level/generation/quest_location_bootstrap_adapter.gd"
)
const RoomComposer = preload(
    "res://abstract_level/generation/level_design_room_composer.gd"
)

@export_group("Procedural Generation")
@export var start_space_id := ""
@export var start_location_id := ""
@export var generate_on_ready := true
@export var allow_quest_location_bootstrap := true

@export_group("Spatial Composition")
@export_range(1, 16, 1) var spatial_candidate_count := 8
@export var spatial_layout_seed := 0

@export_group("Room Composition")
@export var enable_room_composition := true
@export_range(0, 2, 1) var room_composition_variant := 0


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

    var package: LevelModel = LevelModelScript.from_dictionary(parsed)

    if _has_errors(package.source_issues):
        _print_issues(package.source_issues, "PACKAGE")
        return false

    print(
        "[1] Level Package: id=%s | locations=%d | entities=%d" % [
            package.level_id,
            package.locations.size(),
            package.entities.size()
        ]
    )

    # 2. Use authored LevelDesign when available. Otherwise create a clearly
    # marked provisional macro-space graph from Quest Locations.
    var bootstrap_used := false

    if package.level_design == null:
        if not allow_quest_location_bootstrap:
            push_error(
                "[PACKAGE] Missing 'level_design' layer and bootstrap fallback is disabled."
            )
            return false

        var bootstrap: Dictionary = QuestBootstrapAdapter.build(package)

        if not bool(bootstrap.get("success", false)):
            _print_issues(bootstrap.get("issues", []), "QUEST BOOTSTRAP")
            push_error("[PACKAGE] Cannot derive provisional LevelDesignModel from QuestModel.")
            return false

        package.level_design = bootstrap.design
        bootstrap_used = true

        print(
            "[BOOTSTRAP] Created provisional macro-spaces=%d transitions=%d. This is a topology preview, not an authored room plan." % [
                bootstrap.design.spaces.size(),
                bootstrap.design.transitions.size()
            ]
        )

    var design: LevelDesignModel = package.level_design

    # 3. Validate LevelDesign independently of Quest/Survival loading.
    var design_issues: Array = package.validate_level_design()

    if _has_errors(design_issues):
        _print_issues(design_issues, "LEVEL DESIGN")
        return false

    _print_issues(design_issues, "LEVEL DESIGN")

    print(
        "[2] LevelDesignModel: spaces=%d transitions=%d" % [
            design.spaces.size(),
            design.transitions.size()
        ]
    )

    # 4. Resolve physical starting space.
    var resolved_start := _resolve_start_space(
        design,
        package.start_location_id
    )

    if resolved_start.is_empty():
        push_error(
            "[PACKAGE] Cannot resolve start LevelSpace for Quest Location '%s'." % package.start_location_id
        )
        return false

    print("[3] Start space: " + resolved_start)

    # 5. Build spatial requirements.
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

    _print_issues(
        demand.get("source_issues", []),
        "SPATIAL DEMAND"
    )

    print(
        "[4] Spatial Demand: spaces=%d transitions=%d" % [
            demand.get("spaces", {}).size(),
            demand.get("transitions", {}).size()
        ]
    )

    # 6. Generate and rank several graph embeddings. The mission start is
    # restored by V3 after each temporary embedding root has been evaluated.
    var composition: Dictionary = SpatialComposerV3.compose_candidates(
        design,
        demand,
        {
            "start_space_id": resolved_start,
            "candidate_count": spatial_candidate_count,
            "seed": spatial_layout_seed,
            "selection_pool_size": 4
        }
    )

    if not bool(composition.get("success", false)):
        _print_issues(
            composition.get("issues", []),
            "SPATIAL COMPOSER V3"
        )
        print("[COMPOSER V3] Diagnostics: %s" % str(composition.get("diagnostics", {})))
        return false

    var layout: Dictionary = composition.layout
    var composer_diagnostics: Dictionary = composition.get("diagnostics", {})

    print(
        "[5] Spatial Composer V3: tested=%d valid=%d distinct=%d selected_root=%s seed=%d score=%.2f" % [
            int(composer_diagnostics.get("candidate_count_tested", 0)),
            int(composer_diagnostics.get("candidate_count_valid", 0)),
            int(composer_diagnostics.get("distinct_layouts", 0)),
            str(composer_diagnostics.get("selected_embedding_root", "")),
            spatial_layout_seed,
            float(composer_diagnostics.get("selected_score", 0.0))
        ]
    )

    print(
        "[5.1] Architectural Layout: spaces=%d transitions=%d connectors=%d vertical=%d floors=%d" % [
            layout.get("spaces", []).size(),
            layout.get("transitions", []).size(),
            layout.get("connectors", []).size(),
            layout.get("vertical_transitions", []).size(),
            int(composition.get("floor_count", 1))
        ]
    )

    # 7. Build room-local compositions without changing the LevelSpace graph.
    var room_composition_diagnostics: Dictionary = {
        "room_count": 0,
        "zone_count": 0,
        "partition_count": 0,
        "partition_segment_count": 0,
        "fixture_count": 0,
        "unpartitioned_room_count": 0,
        "variant_index": room_composition_variant
    }

    if enable_room_composition:
        var room_composition: Dictionary = RoomComposer.compose(
            design,
            demand,
            layout,
            {"variant_index": room_composition_variant}
        )

        if not bool(room_composition.get("success", false)):
            _print_issues(
                room_composition.get("issues", []),
                "ROOM COMPOSITION"
            )
            return false

        layout = room_composition.layout
        room_composition_diagnostics = room_composition.diagnostics
    else:
        layout["room_compositions"] = []

    print(
        "[ROOM COMPOSITION] variant=%d | rooms=%d zones=%d partitions=%d partition_segments=%d fixtures=%d unpartitioned=%d" % [
            int(room_composition_diagnostics.get("variant_index", room_composition_variant)),
            int(room_composition_diagnostics.get("room_count", 0)),
            int(room_composition_diagnostics.get("zone_count", 0)),
            int(room_composition_diagnostics.get("partition_count", 0)),
            int(room_composition_diagnostics.get("partition_segment_count", 0)),
            int(room_composition_diagnostics.get("fixture_count", 0)),
            int(room_composition_diagnostics.get("unpartitioned_room_count", 0))
        ]
    )

    # 8. Build the architectural shell, then append room-internal geometry.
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

    var room_geometry_stats: Dictionary = RoomComposer.build_geometry(
        self,
        layout.get("room_compositions", [])
    )

    print(
        "[ROOM SYNTHESIS] zones=%d partition_segments=%d fixtures=%d" % [
            int(room_geometry_stats.get("zones", 0)),
            int(room_geometry_stats.get("partition_segments", 0)),
            int(room_geometry_stats.get("fixtures", 0))
        ]
    )

    print("")
    print("========================================")
    print(" GENERATION COMPLETE")
    print("========================================")

    print(
        "Package: %s | Spaces: %d | Floors: %d | Horizontal: %d | Connectors: %d | Vertical: %d | RoomPartitions: %d | RoomFixtures: %d | Bootstrap: %s | LayoutSeed: %d | EmbeddingRoot: %s" % [
            package.level_id,
            layout.get("spaces", []).size(),
            int(composition.get("floor_count", 1)),
            layout.get("transitions", []).size(),
            layout.get("connectors", []).size(),
            layout.get("vertical_transitions", []).size(),
            int(room_geometry_stats.get("partition_segments", 0)),
            int(room_geometry_stats.get("fixtures", 0)),
            "yes" if bootstrap_used else "no",
            spatial_layout_seed,
            str(composer_diagnostics.get("selected_embedding_root", ""))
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
            "[PACKAGE] start_space_id '%s' does not exist." % start_space_id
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

    # Prefer explicitly marked start LevelSpace.
    for space_id: String in matching_ids:
        if bool(design.spaces[space_id].get("is_start", false)):
            return space_id

    # Deterministic fallback if one Quest Location owns multiple spaces.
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
            var severity := str(issue.get("severity", "INFO")).to_upper()

            if severity == "WARNING":
                print("[%s][WARNING][%s] %s" % [
                    source,
                    str(issue.get("code", "")),
                    str(issue.get("message", ""))
                ])
            else:
                print("[%s][%s][%s] %s" % [
                    source,
                    severity,
                    str(issue.get("code", "")),
                    str(issue.get("message", ""))
                ])
        else:
            print("[%s] %s" % [source, str(issue_value)])
