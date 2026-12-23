extends Node

const LevelModelScript = preload("res://abstract_level/model/level_model.gd")
const LevelDesignModelScript = preload("res://abstract_level/model/level_design_model.gd")
const SpatialDemand = preload("res://abstract_level/generation/level_design_spatial_demand.gd")
const SpatialProfileResolver = preload("res://abstract_level/generation/level_design_spatial_profile_resolver.gd")
const SpatialComposer = preload("res://abstract_level/generation/level_design_spatial_composer_v4.gd")
const QuestBootstrapAdapter = preload("res://abstract_level/generation/quest_location_bootstrap_adapter.gd")
const ProceduralGeneratorScript = preload("res://gameplay/procedural_architectural_level.gd")
const PolygonalBuilderScript = preload("res://gameplay/polygonal_architectural_blockout_builder.gd")
const RoomComposer = preload("res://abstract_level/generation/level_design_room_composer.gd")

const SCENARIOS := [
	"res://tests/fixtures/re2r_rpd.json",
	"res://tests/fixtures/sample_clinic.json",
	"res://tests/fixtures/optional_branch_sample.json",
	"res://tests/fixtures/mission_only_sample.json",
	"res://tests/fixtures/re9_grace_care_center.json",
	"res://tests/fixtures/re9_grace_basement.json",
	"res://tests/fixtures/alien_isolation_san_cristobal.json",
	"res://tests/fixtures/silent_hill_3_church_tarot.json",
	"res://tests/fixtures/system_shock_2_engineering.json",
	"res://tests/fixtures/prey_break_out.json",
	"res://tests/fixtures/re1_remake_mansion.json",
	"res://tests/fixtures/re3_nemesis_clock_hospital.json",
	"res://tests/fixtures/dino_crisis_facility.json",
	"res://tests/fixtures/parasite_eve_2_route.json",
	"res://tests/fixtures/parasite_eve_day1.json",
	"res://tests/fixtures/skyrim_forsworn_conspiracy.json",
	"res://tests/fixtures/sample_clinic_level_design.json",
	"res://tests/fixtures/loopback_facility_level_design.json",
	"res://tests/fixtures/spatial_composition_demo_level_design.json",
	"res://tests/fixtures/multilevel_level_design.json"
]

const ACTOR_PROFILE := {
	"capsule_radius_m": 0.32,
	"height_m": 1.8,
	"turning_radius_m": 0.48,
	"side_clearance_m": 0.10,
	"overhead_clearance_m": 0.15,
	"step_height_m": 0.30,
	"max_slope_degrees": 38.0
}


func _ready() -> void:
	_run_matrix()


func _run_matrix() -> void:
	print("")
	print("========================================")
	print(" CONTINUOUS SPATIAL COMPOSER REGRESSION ")
	print("========================================")

	var continuous_pass := 0
	var legacy_pass := 0
	var failed := 0
	var skipped := 0

	# Полные диагностики сохраняются отдельно от консольного вывода.
	var failure_reports: Array[Dictionary] = []

	for scenario_path: String in SCENARIOS:
		var scenario := _load_scenario(scenario_path)

		if not bool(scenario.get("valid", false)):
			failed += 1
			print(
				"[SPATIAL TEST][FAIL] %s: %s" % [
					scenario_path.get_file(),
					str(scenario.get("reason", "Не удалось загрузить сценарий."))
				]
			)
			continue

		if bool(scenario.get("skip", false)):
			skipped += 1
			print(
				"[SPATIAL TEST][SKIP] %s: %s" % [
					scenario_path.get_file(),
					str(scenario.get("reason", "Нет LevelDesignModel."))
				]
			)
			continue

		var design: LevelDesignModel = scenario.design
		var start_space_id := _resolve_start_space(
			design,
			str(scenario.get("start_location_id", ""))
		)

		if start_space_id.is_empty():
			failed += 1
			print(
				"[SPATIAL TEST][FAIL] %s: Не найден стартовый LevelSpace." %
				scenario_path.get_file()
			)
			continue

		var demand := SpatialDemand.build(
			design,
			{"start_space_id": start_space_id}
		)

		demand = SpatialProfileResolver.apply(
			design,
			demand,
			{"actor_profile": ACTOR_PROFILE}
		)

		if _has_errors(demand.get("source_issues", [])):
			failed += 1
			print(
				"[SPATIAL TEST][FAIL] %s: Ошибки Spatial Demand: %s" % [
					scenario_path.get_file(),
					_issue_summary(demand.get("source_issues", []))
				]
			)
			continue

		var result: Dictionary = SpatialComposer.compose_candidates(
			design,
			demand,
			{
				"start_space_id": start_space_id,
				"candidate_count": 8,
				"seed": absi(scenario_path.hash()),
				"selection_pool_size": 4
			}
		)

		if not bool(result.get("success", false)):
			failed += 1

			var result_issues: Array = result.get("issues", [])
			var result_diagnostics: Dictionary = result.get(
				"diagnostics",
				{}
			)

			# Сохраняем полную диагностику, не сокращая её.
			failure_reports.append({
				"scenario": scenario_path,
				"issues": result_issues.duplicate(true),
				"diagnostics": result_diagnostics.duplicate(true)
			})

			# В Output выводим только агрегированную сводку.
			print(
				"[SPATIAL TEST][FAIL] %s: %s | %s" % [
					scenario_path.get_file(),
					_issue_summary(result_issues),
					_format_failure_console_summary(result_diagnostics)
				]
			)
			continue

		var layout: Dictionary = result.layout

		var invariant_issues := _validate_layout_contract(
			design,
			demand,
			layout
		)

		if not invariant_issues.is_empty():
			failed += 1
			print(
				"[SPATIAL TEST][FAIL] %s: %s" % [
					scenario_path.get_file(),
					_issue_summary(invariant_issues)
				]
			)
			continue

		var room_composition: Dictionary = RoomComposer.compose(
			design,
			demand,
			layout,
			{"variant_index": 0}
		)

		if not bool(room_composition.get("success", false)):
			failed += 1
			print(
				"[SPATIAL TEST][FAIL] %s: Room Composition: %s" % [
					scenario_path.get_file(),
					_issue_summary(room_composition.get("issues", []))
				]
			)
			continue

		layout = room_composition.layout

		var geometry_issues: Array = (
			PolygonalBuilderScript.validate_polygonal_architecture(
				design,
				layout
			)
		)

		if not geometry_issues.is_empty():
			failed += 1
			print(
				"[SPATIAL TEST][FAIL] %s: Geometry: %s" % [
					scenario_path.get_file(),
					_issue_summary(geometry_issues)
				]
			)
			continue

		var used_legacy := bool(
			result.get("diagnostics", {}).get("legacy_fallback", false)
		)

		if used_legacy:
			legacy_pass += 1
		else:
			continuous_pass += 1

		var status := "LEGACY PASS" if used_legacy else "PASS"

		print(
			"[SPATIAL TEST][%s] %s | spaces=%d transitions=%d floors=%d embedding=%s retries=%d candidates=%d distinct=%d" % [
				status,
				scenario_path.get_file(),
				design.spaces.size(),
				design.transitions.size(),
				int(result.get("floor_count", 1)),
				str(layout.get("embedding_method", "unknown")),
				int(result.get("diagnostics", {}).get("macro_layout_retry_count", 0)),
				int(result.get("diagnostics", {}).get("candidate_count_tested", 0)),
				int(result.get("diagnostics", {}).get("distinct_layouts", 0))
			]
		)

	var shared_wall_result := _run_shared_wall_regression()

	if bool(shared_wall_result.get("success", false)):
		continuous_pass += 1
		print(
			"[SPATIAL TEST][PASS] synthetic_shared_wall | %s" %
			str(shared_wall_result.get("message", "shared-wall ports coincide"))
		)
	else:
		failed += 1
		print(
			"[SPATIAL TEST][FAIL] synthetic_shared_wall: %s" %
			str(shared_wall_result.get("message", "unknown failure"))
		)

	print(
		"[SPATIAL TEST] COMPLETE | continuous_pass=%d legacy_pass=%d failed=%d skipped=%d total=%d" % [
			continuous_pass,
			legacy_pass,
			failed,
			skipped,
			SCENARIOS.size() + 1
		]
	)

	# Полный отчёт создаётся только при наличии отказов Composer.
	if not failure_reports.is_empty():
		var report_path = _write_diagnostics_report(
			failure_reports,
			{
				"continuous_pass": continuous_pass,
				"legacy_pass": legacy_pass,
				"failed": failed,
				"skipped": skipped,
				"total": SCENARIOS.size() + 1
			}
		)

		if not report_path.is_empty():
			print("[SPATIAL TEST] FULL DIAGNOSTICS: %s" % report_path)

	# Legacy-only success не считается успешным тестом continuous solver.
	get_tree().quit(1 if failed > 0 or legacy_pass > 0 else 0)


func _run_shared_wall_regression() -> Dictionary:
	var design_data := {
		"schema_version": 1,
		"level_id": "synthetic_shared_wall_regression",
		"display_name": "Shared wall regression",
		"spaces": [
			{
				"id": "start_room",
				"name": "Start room",
				"spatial_role": "room",
				"is_start": true,
				"place_ids": [],
				"subplace_ids": [],
				"affordances": [],
				"target_properties": {"spatial_demand": {
					"min_area_m2": 25.0, "target_area_m2": 36.0, "max_area_m2": 50.0,
					"min_width_m": 5.0, "min_depth_m": 5.0, "clear_height_m": 3.0,
					"max_aspect_ratio": 2.5, "capacity": 4, "min_entry_count": 1, "preferred_entry_count": 1
				}}
			},
			{
				"id": "next_room",
				"name": "Next room",
				"spatial_role": "room",
				"place_ids": [],
				"subplace_ids": [],
				"affordances": [],
				"target_properties": {"spatial_demand": {
					"min_area_m2": 25.0, "target_area_m2": 36.0, "max_area_m2": 50.0,
					"min_width_m": 5.0, "min_depth_m": 5.0, "clear_height_m": 3.0,
					"max_aspect_ratio": 2.5, "capacity": 4, "min_entry_count": 1, "preferred_entry_count": 1
				}}
			}
		],
		"transitions": [
			{
				"id": "shared_door",
				"from_space_id": "start_room",
				"to_space_id": "next_room",
				"kind": "door",
				"directionality": "bidirectional",
				"spatial_demand": {"geometry_mode": "shared_wall", "min_width_m": 1.0, "preferred_width_m": 1.2, "min_clear_height_m": 2.2}
			}
		]
	}
	var design: LevelDesignModel = LevelDesignModelScript.from_dictionary(design_data)
	if _has_errors(design.source_issues):
		return {"success": false, "message": _issue_summary(design.source_issues)}
	var demand := SpatialDemand.build(design, {"start_space_id": "start_room"})
	demand = SpatialProfileResolver.apply(design, demand, {"actor_profile": ACTOR_PROFILE})
	if _has_errors(demand.get("source_issues", [])):
		return {"success": false, "message": _issue_summary(demand.get("source_issues", []))}
	var result: Dictionary = SpatialComposer.compose_candidates(
		design, demand, {"start_space_id": "start_room", "candidate_count": 4, "seed": 7919}
	)
	if not bool(result.get("success", false)):
		return {"success": false, "message": _issue_summary(result.get("issues", []))}
	var layout: Dictionary = result.layout
	var room_composition: Dictionary = RoomComposer.compose(design, demand, layout, {"variant_index": 0})
	if not bool(room_composition.get("success", false)):
		return {"success": false, "message": "Room Composition: %s" % _issue_summary(room_composition.get("issues", []))}
	var geometry_issues: Array = PolygonalBuilderScript.validate_polygonal_architecture(design, room_composition.layout)
	if not geometry_issues.is_empty():
		return {"success": false, "message": _issue_summary(geometry_issues)}
	return {"success": true, "message": "shared-wall ports coincide within physical validation tolerance"}


func _load_scenario(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"valid": false, "reason": "Fixture не найден: %s" % path}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(parsed) != TYPE_DICTIONARY:
		return {"valid": false, "reason": "Некорректный JSON."}
	var data: Dictionary = parsed
	if data.has("spaces") and data.has("transitions"):
		var direct_start_id := str(data.get("start_location_id", ""))
		if direct_start_id.is_empty():
			if path.get_file() == "sample_clinic_level_design.json":
				direct_start_id = "reception"
			else:
				direct_start_id = "start"
		return {
			"valid": true,
			"design": LevelDesignModelScript.from_dictionary(data),
			"start_location_id": direct_start_id
		}
	var package: LevelModel = LevelModelScript.from_dictionary(data)
	if _has_errors(package.source_issues):
		return {"valid": false, "reason": "Package parse: %s" % _issue_summary(package.source_issues)}
	if package.level_design != null:
		return {
			"valid": true,
			"design": package.level_design,
			"start_location_id": package.start_location_id
		}
	if package.level_id == "re2r_rpd":
		var generator = ProceduralGeneratorScript.new()
		var rpd_design: LevelDesignModel = LevelDesignModelScript.from_dictionary(generator._build_rpd_level_design())
		return {
			"valid": true,
			"design": rpd_design,
			"start_location_id": package.start_location_id
		}
	if package.locations.is_empty():
		return {"valid": true, "skip": true, "reason": "Mission-only package: нет Quest Locations для пространственной генерации."}
	var bootstrap: Dictionary = QuestBootstrapAdapter.build(package)
	if not bool(bootstrap.get("success", false)):
		return {"valid": false, "reason": "Quest bootstrap: %s" % _issue_summary(bootstrap.get("issues", []))}
	return {
		"valid": true,
		"design": bootstrap.design,
		"start_location_id": package.start_location_id
	}


func _resolve_start_space(design: LevelDesignModel, location_id: String) -> String:
	var ids: Array = design.spaces.keys()
	ids.sort()
	var location_matches: Array[String] = []
	var marked_start := ""
	for sid_value: Variant in ids:
		var sid := str(sid_value)
		var space: Dictionary = design.spaces[sid]
		if bool(space.get("is_start", false)) and marked_start.is_empty():
			marked_start = sid
		if not location_id.is_empty() and str(space.get("quest_location_id", "")) == location_id:
			location_matches.append(sid)
	if not location_matches.is_empty():
		for sid: String in location_matches:
			if bool(design.spaces[sid].get("is_start", false)):
				return sid
		var preferred_space := location_matches[0]
		var preferred_score := -INF
		for sid: String in location_matches:
			var candidate := sid.to_lower()
			var score := 0.0
			if candidate.contains("start"): score += 100.0
			if candidate.contains("entrance"): score += 80.0
			if candidate.contains("entry"): score += 70.0
			if candidate.contains("lobby"): score += 60.0
			if candidate.contains("hub"): score += 50.0
			if candidate.contains("ground"): score += 40.0
			if candidate.contains("threshold"): score -= 20.0
			if score > preferred_score:
				preferred_score = score
				preferred_space = sid
		return preferred_space
	if not marked_start.is_empty():
		return marked_start
	return str(ids[0]) if not ids.is_empty() else ""


func _validate_layout_contract(design: LevelDesignModel, demand: Dictionary, layout: Dictionary) -> Array[String]:
	var issues: Array[String] = []
	var seen_spaces: Dictionary = {}
	for entry: Dictionary in layout.get("spaces", []):
		var sid := str(entry.get("space_id", ""))
		if sid.is_empty() or seen_spaces.has(sid):
			issues.append("Пустой или повторяющийся space_id: %s." % sid)
			continue
		seen_spaces[sid] = true
		var center: Array = entry.get("center", [])
		var size: Array = entry.get("size", [])
		var boundary: Array = entry.get("boundary", [])
		if center.size() != 3 or size.size() != 2 or boundary.size() < 4:
			issues.append("Некорректная геометрия пространства %s." % sid)
	for sid: String in design.spaces:
		if not seen_spaces.has(sid):
			issues.append("Пропущено пространство %s." % sid)
	if seen_spaces.size() != design.spaces.size():
		issues.append("Количество сгенерированных пространств не совпадает с LevelDesignModel.")
	var seen_transitions: Dictionary = {}
	for field_name in ["transitions", "vertical_transitions"]:
		for entry: Dictionary in layout.get(field_name, []):
			var tid := str(entry.get("transition_id", ""))
			if tid.is_empty() or seen_transitions.has(tid):
				issues.append("Пустой или повторяющийся transition_id: %s." % tid)
			else:
				seen_transitions[tid] = true
	for tid: String in design.transitions:
		if not seen_transitions.has(tid):
			issues.append("Переход %s отсутствует в Layout." % tid)
	if seen_transitions.size() != design.transitions.size():
		issues.append("Количество переходов Layout не совпадает с LevelDesignModel.")
	var connectors_by_transition: Dictionary = {}
	for connector: Dictionary in layout.get("connectors", []):
		var tid := str(connector.get("transition_id", ""))
		connectors_by_transition[tid] = true
		if connector.get("start", []).size() != 3 or connector.get("end", []).size() != 3:
			issues.append("Некорректные концы соединителя %s." % tid)
		if connector.get("centerline", []).size() < 2 or connector.get("footprint", []).size() < 4:
			issues.append("Для соединителя %s не построен проходимый контур." % tid)
	for tid: String in design.transitions:
		var transition_demand: Dictionary = demand.get("transitions", {}).get(tid, {})
		if not bool(transition_demand.get("vertical", false)) and str(transition_demand.get("geometry_mode", "connector")) == "connector" and not connectors_by_transition.has(tid):
			issues.append("Для Transition %s отсутствует Connector." % tid)
	return issues


func _has_errors(issues: Array) -> bool:
	for issue_value: Variant in issues:
		if typeof(issue_value) == TYPE_DICTIONARY and str(issue_value.get("severity", "")).to_upper() == "ERROR":
			return true
	return false


func _issue_summary(issues: Array) -> String:
	var parts := PackedStringArray()
	for issue_value: Variant in issues:
		if typeof(issue_value) == TYPE_DICTIONARY:
			parts.append(str(issue_value.get("message", issue_value.get("code", "Unknown issue"))))
		else:
			parts.append(str(issue_value))
	return "; ".join(parts)


func _format_failure_console_summary(diagnostics: Dictionary) -> String:
	var candidate_failures: Array = diagnostics.get(
		"continuous_failure_summary",
		[]
	)

	var transition_counts: Dictionary = {}

	var max_depth := 0
	var max_nodes := 0
	var max_transitions := 0

	for candidate_failure_value: Variant in candidate_failures:
		if typeof(candidate_failure_value) != TYPE_DICTIONARY:
			continue

		var candidate_failure: Dictionary = candidate_failure_value

		var solver_diagnostics: Dictionary = candidate_failure.get(
			"solver_diagnostics",
			{}
		)

		var portal_search: Dictionary = solver_diagnostics.get(
			"portal_search",
			{}
		)

		if portal_search.is_empty():
			continue

		max_depth = maxi(
			max_depth,
			int(portal_search.get("max_depth", 0))
		)

		max_nodes = maxi(
			max_nodes,
			int(portal_search.get("nodes", 0))
		)

		var candidate_counts: Dictionary = portal_search.get(
			"candidate_counts",
			{}
		)

		max_transitions = maxi(
			max_transitions,
			candidate_counts.size()
		)

		var dead_end := str(
			portal_search.get("dead_end_transition", "")
		)

		if not dead_end.is_empty():
			transition_counts[dead_end] = (
				int(transition_counts.get(dead_end, 0)) + 1
			)

	var dominant_transition := ""
	var dominant_count := 0

	for transition_value: Variant in transition_counts.keys():
		var transition_id := str(transition_value)
		var count := int(transition_counts[transition_id])

		if count > dominant_count:
			dominant_transition = transition_id
			dominant_count = count

	var tested := int(diagnostics.get("candidate_count_tested", 0))

	var dominant_text := "none"

	if not dominant_transition.is_empty():
		dominant_text = "%s (%d/%d)" % [
			dominant_transition,
			dominant_count,
			candidate_failures.size()
		]

	return (
		"candidates=%d portal_depth=%d/%d max_nodes=%d dead_end=%s"
		% [
			tested,
			max_depth,
			max_transitions,
			max_nodes,
			dominant_text
		]
	)


func _write_diagnostics_report(
	failure_reports: Array[Dictionary],
	summary: Dictionary
) -> String:
	var directory_path := ProjectSettings.globalize_path(
		"user://diagnostics"
	)

	var directory_error := DirAccess.make_dir_recursive_absolute(
		directory_path
	)

	if directory_error != OK:
		push_warning(
			"Не удалось создать каталог diagnostics: %s" %
			error_string(directory_error)
		)
		return ""

	var timestamp := (
		Time.get_datetime_string_from_system()
		.replace(":", "-")
	)

	var file_name := (
		"continuous_spatial_composer_%s_%d.json" %
		[timestamp, Time.get_ticks_msec()]
	)

	var user_path := "user://diagnostics/" + file_name

	var report := {
		"schema_version": 1,
		"generated_at": Time.get_datetime_string_from_system(),
		"summary": summary.duplicate(true),
		"failure_count": failure_reports.size(),
		"failures": failure_reports.duplicate(true)
	}

	var file := FileAccess.open(user_path, FileAccess.WRITE)

	if file == null:
		push_warning(
			"Не удалось записать диагностику: %s" %
			error_string(FileAccess.get_open_error())
		)
		return ""

	file.store_string(JSON.stringify(report, "\t"))
	file.flush()
	file.close()

	return user_path
