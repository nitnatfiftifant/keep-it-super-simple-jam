extends RefCounted
class_name LevelDesignSpatialComposerV3

## Multi-candidate graph embedding wrapper for Spatial Composer v2.
##
## V3 explores multiple valid embedding roots instead of accepting the first
## deterministic traversal. The mission start remains unchanged: each candidate
## is re-rooted only for geometric search, then player_spawn is restored to the
## actual start LevelSpace.
##
## This first V3 step deliberately preserves the v2 geometry contract. It does
## not yet rotate individual rooms or invent corridors absent from LevelDesign.

const ComposerV2 = preload(
    "res://abstract_level/generation/level_design_spatial_composer.gd"
)


static func compose_candidates(
    design: LevelDesignModel,
    demand: Dictionary,
    options: Dictionary = {}
) -> Dictionary:
    var actual_start := str(
        options.get("start_space_id", demand.get("start_space_id", ""))
    )

    var result := {
        "success": false,
        "layout": {},
        "issues": [],
        "floor_count": 0,
        "diagnostics": {
            "candidate_count_requested": int(options.get("candidate_count", 8)),
            "candidate_count_tested": 0,
            "candidate_count_valid": 0,
            "selected_embedding_root": "",
            "selected_candidate_index": -1,
            "candidate_summaries": []
        }
    }

    if design == null:
        result.issues.append("LevelDesignModel отсутствует.")
        return result

    if not design.spaces.has(actual_start):
        result.issues.append("Стартовое LevelSpace не найдено: %s." % actual_start)
        return result

    var candidate_limit := clampi(
        int(options.get("candidate_count", 8)),
        1,
        mini(24, design.spaces.size())
    )
    var seed := int(options.get("seed", 0))
    var rng := RandomNumberGenerator.new()
    rng.seed = seed

    var roots: Array[String] = []
    for raw_id: Variant in design.spaces.keys():
        roots.append(str(raw_id))
    roots.sort()
    _seeded_shuffle(roots, rng)

    var candidates: Array[Dictionary] = []
    var signatures: Dictionary = {}
    var first_failure: Dictionary = {}

    for root_index in range(mini(candidate_limit, roots.size())):
        var root_id := roots[root_index]
        var candidate_options: Dictionary = options.duplicate(true)
        candidate_options["start_space_id"] = root_id
        candidate_options["max_layout_attempts"] = int(
            options.get("max_layout_attempts", 12000)
        )

        var candidate: Dictionary = ComposerV2.compose(
            design,
            demand,
            candidate_options
        )

        result.diagnostics.candidate_count_tested += 1

        if not bool(candidate.get("success", false)):
            if first_failure.is_empty():
                first_failure = candidate
            result.diagnostics.candidate_summaries.append({
                "embedding_root": root_id,
                "success": false,
                "issues": candidate.get("issues", []).duplicate(true),
                "search_attempts": candidate.get("diagnostics", {}).get("search_attempts", 0)
            })
            continue

        var layout: Dictionary = candidate.layout.duplicate(true)
        _restore_mission_start(layout, actual_start)
        layout["embedding_root_id"] = root_id

        var signature := _layout_signature(layout)
        if signatures.has(signature):
            result.diagnostics.candidate_summaries.append({
                "embedding_root": root_id,
                "success": true,
                "duplicate": true,
                "score": _score_layout(layout)
            })
            continue

        signatures[signature] = true
        var score := _score_layout(layout)
        candidates.append({
            "layout": layout,
            "floor_count": int(candidate.get("floor_count", 1)),
            "score": score,
            "embedding_root": root_id,
            "source_diagnostics": candidate.get("diagnostics", {}).duplicate(true)
        })

        result.diagnostics.candidate_summaries.append({
            "embedding_root": root_id,
            "success": true,
            "duplicate": false,
            "score": score,
            "footprint_area": _footprint_area(layout)
        })

    result.diagnostics.candidate_count_valid = candidates.size()

    if candidates.is_empty():
        if not first_failure.is_empty():
            result.issues = first_failure.get("issues", []).duplicate(true)
            result.diagnostics["last_failed_diagnostics"] = first_failure.get("diagnostics", {}).duplicate(true)
        else:
            result.issues.append("Не удалось построить ни одного кандидата Spatial Layout.")
        return result

    candidates.sort_custom(
        func(a: Dictionary, b: Dictionary) -> bool:
            return float(a.score) < float(b.score)
    )

    # Keep selection among the best few layouts. This prevents a poor, very
    # spread-out candidate from winning merely because it was generated last,
    # while allowing the seed to select visibly different near-best embeddings.
    var selection_pool := mini(
        candidates.size(),
        maxi(1, int(options.get("selection_pool_size", 4)))
    )
    var selected_index := posmod(seed, selection_pool)
    var selected: Dictionary = candidates[selected_index]

    result.success = true
    result.layout = selected.layout
    result.floor_count = int(selected.floor_count)
    result.diagnostics.selected_embedding_root = str(selected.embedding_root)
    result.diagnostics.selected_candidate_index = selected_index
    result.diagnostics["selected_score"] = float(selected.score)
    result.diagnostics["selection_pool_size"] = selection_pool
    result.diagnostics["distinct_layouts"] = candidates.size()
    result.diagnostics["source_diagnostics"] = selected.source_diagnostics
    return result


static func _restore_mission_start(layout: Dictionary, actual_start: String) -> void:
    layout["start_space_id"] = actual_start

    for raw_space: Variant in layout.get("spaces", []):
        if typeof(raw_space) != TYPE_DICTIONARY:
            continue
        var entry: Dictionary = raw_space
        if str(entry.get("space_id", "")) != actual_start:
            continue

        var center: Array = entry.get("center", [])
        if center.size() == 3:
            layout["player_spawn"] = [
                float(center[0]),
                float(center[1]) + 0.1,
                float(center[2])
            ]
        return


static func _score_layout(layout: Dictionary) -> float:
    var bounds := _layout_bounds(layout)
    var width := maxf(0.1, bounds.size.x)
    var depth := maxf(0.1, bounds.size.y)
    var area := width * depth
    var perimeter := 2.0 * (width + depth)

    var connector_length := 0.0
    for raw_connector: Variant in layout.get("connectors", []):
        if typeof(raw_connector) != TYPE_DICTIONARY:
            continue
        var connector: Dictionary = raw_connector
        var a: Array = connector.get("start", [])
        var b: Array = connector.get("end", [])
        if a.size() == 3 and b.size() == 3:
            connector_length += Vector2(
                float(b[0]) - float(a[0]),
                float(b[2]) - float(a[2])
            ).length()

    # Primary objective: compact footprint. Secondary objectives: avoid long
    # circulation links and excessive perimeter. Hard validity is handled by v2.
    return area + connector_length * 2.0 + perimeter * 0.15


static func _footprint_area(layout: Dictionary) -> float:
    var bounds := _layout_bounds(layout)
    return bounds.size.x * bounds.size.y


static func _layout_bounds(layout: Dictionary) -> Rect2:
    var min_x := INF
    var min_z := INF
    var max_x := -INF
    var max_z := -INF

    for raw_space: Variant in layout.get("spaces", []):
        if typeof(raw_space) != TYPE_DICTIONARY:
            continue
        var entry: Dictionary = raw_space
        var center: Array = entry.get("center", [])
        var size: Array = entry.get("size", [])
        if center.size() != 3 or size.size() != 2:
            continue

        var half_x := float(size[0]) * 0.5
        var half_z := float(size[1]) * 0.5
        min_x = minf(min_x, float(center[0]) - half_x)
        max_x = maxf(max_x, float(center[0]) + half_x)
        min_z = minf(min_z, float(center[2]) - half_z)
        max_z = maxf(max_z, float(center[2]) + half_z)

    if not is_finite(min_x):
        return Rect2()
    return Rect2(Vector2(min_x, min_z), Vector2(max_x - min_x, max_z - min_z))


static func _layout_signature(layout: Dictionary) -> String:
    var entries: Array[String] = []
    for raw_space: Variant in layout.get("spaces", []):
        if typeof(raw_space) != TYPE_DICTIONARY:
            continue
        var entry: Dictionary = raw_space
        var center: Array = entry.get("center", [])
        var size: Array = entry.get("size", [])
        if center.size() != 3 or size.size() != 2:
            continue
        entries.append("%s:%.2f,%.2f,%.2f:%.2f,%.2f" % [
            str(entry.get("space_id", "")),
            float(center[0]), float(center[1]), float(center[2]),
            float(size[0]), float(size[1])
        ])
    entries.sort()
    return ";".join(entries)


static func _seeded_shuffle(values: Array, rng: RandomNumberGenerator) -> void:
    for i in range(values.size() - 1, 0, -1):
        var j := rng.randi_range(0, i)
        var temp: Variant = values[i]
        values[i] = values[j]
        values[j] = temp
