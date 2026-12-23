extends "res://gameplay/polygonal_architectural_blockout_builder.gd"
class_name ProceduralArchitecturalLevel

const LevelModelScript = preload(
    "res://abstract_level/model/level_model.gd"
)
const SpatialDemand = preload(
    "res://abstract_level/generation/level_design_spatial_demand.gd"
)
const SpatialProfileResolver = preload(
    "res://abstract_level/generation/level_design_spatial_profile_resolver.gd"
)
const SpatialComposerV4 = preload(
    "res://abstract_level/generation/level_design_spatial_composer_v4.gd"
)
const QuestBootstrapAdapter = preload(
    "res://abstract_level/generation/quest_location_bootstrap_adapter.gd"
)
const RoomComposer = preload(
    "res://abstract_level/generation/level_design_room_composer.gd"
)
const CeilingBuilder = preload(
    "res://gameplay/polygonal_architectural_ceiling_builder.gd"
)

@export_group("Procedural Generation")
@export var start_space_id := ""
@export var start_location_id := ""
@export var generate_on_ready := true
@export var allow_quest_location_bootstrap := true

@export_group("Spatial Composition")
@export_range(1, 16, 1) var spatial_candidate_count := 4
@export var spatial_layout_seed := 0
@export_group("Actor Spatial Profile")

@export_range(0.1, 1.5, 0.01)
var actor_capsule_radius_m := 0.32

@export_range(0.5, 4.0, 0.01)
var actor_height_m := 1.8

@export_range(0.1, 2.0, 0.01)
var actor_turning_radius_m := 0.48

@export_range(0.0, 0.5, 0.01)
var actor_side_clearance_m := 0.10

@export_range(0.0, 0.5, 0.01)
var actor_overhead_clearance_m := 0.15

@export_range(0.0, 0.8, 0.01)
var actor_step_height_m := 0.30

@export_range(1.0, 89.0, 0.5)
var actor_max_slope_degrees := 38.0

@export var level_spatial_profile: Dictionary = {}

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

	# 2. Use authored LevelDesign when available.
	var bootstrap_used := false

	if package.level_design == null and package.level_id == "re2r_rpd":
		package.set_level_design_from_dictionary(
			_build_rpd_level_design()
		)
		print("[RPD] Authored spatial structure injected.")

	if package.level_design == null:
		if not allow_quest_location_bootstrap:
			push_error(
				"[PACKAGE] Missing 'level_design' layer and bootstrap fallback is disabled."
			)
			return false

		var bootstrap: Dictionary = QuestBootstrapAdapter.build(package)

		if not bool(bootstrap.get("success", false)):
			_print_issues(
				bootstrap.get("issues", []),
				"QUEST BOOTSTRAP"
			)
			push_error(
				"[PACKAGE] Cannot derive provisional LevelDesignModel from QuestModel."
			)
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

	# 3. Validate LevelDesign.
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

	demand = SpatialProfileResolver.apply(
		design,
		demand,
		{
			"actor_profile": {
				"capsule_radius_m": actor_capsule_radius_m,
				"height_m": actor_height_m,
				"turning_radius_m": actor_turning_radius_m,
				"side_clearance_m": actor_side_clearance_m,
				"overhead_clearance_m": actor_overhead_clearance_m,
				"step_height_m": actor_step_height_m,
				"max_slope_degrees": actor_max_slope_degrees
			},
			"level_profile": level_spatial_profile
		}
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

	# 6. Generate and rank spatial layouts.
	var composition: Dictionary = SpatialComposerV4.compose_candidates(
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
		print(
			"[COMPOSER V3] Diagnostics: %s" %
			str(composition.get("diagnostics", {}))
		)
		return false

	var layout: Dictionary = composition.layout
	var composer_diagnostics: Dictionary = composition.get(
		"diagnostics",
		{}
	)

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

	# 7. Build room-local compositions.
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

	# 8. Build architectural shell.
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

	# 9. Build ceilings only after successful architectural synthesis.
	# Use a uniquely named method to avoid confusion with other build() methods.
	var ceiling_stats: Dictionary = CeilingBuilder.build(self, design, layout)

	# 10. Build room-internal geometry.
	var room_geometry_stats: Dictionary = RoomComposer.build_geometry(
		self,
		layout.get("room_compositions", [])
	)

	print(
		"[CEILING SYNTHESIS] rooms=%d connectors=%d openings=%d" % [
			int(ceiling_stats.get("room_panels", 0)),
			int(ceiling_stats.get("connector_panels", 0)),
			int(ceiling_stats.get("cutouts", 0))
		]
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

	for space_id: String in matching_ids:
		if bool(design.spaces[space_id].get("is_start", false)):
			return space_id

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


func _build_rpd_level_design() -> Dictionary:
	var place_id := "rpd_building"

	var spaces := [
		_rpd_space("main_hall_ground", "Главный холл · нижний уровень",
			"main_hall", "main_hall", 110, 145, 190, 10, 9, 5.5, 2.0, true),

		_rpd_space("main_hall_gallery", "Галерея главного холла",
			"gallery", "main_hall", 30, 48, 75, 6, 5, 3.2, 3.0),

		_rpd_space("west_office", "Западный офис",
			"office", "west_office", 25, 42, 65, 5, 5),

		_rpd_space("east_office", "Восточный офис",
			"office", "east_office", 25, 42, 65, 5, 5),

		_rpd_space("stairwell_lower", "Лестничный узел · нижняя площадка",
			"stairwell", "stairwell", 18, 28, 42, 4, 4),

		_rpd_space("stairwell_upper", "Лестничный узел · верхняя площадка",
			"stairwell", "stairwell", 18, 28, 42, 4, 4),

		_rpd_space("third_floor", "Коридор третьего этажа",
			"corridor", "third_floor", 18, 36, 55, 3, 6),

		_rpd_space("storage_room", "Западная кладовая",
			"storage", "storage_room", 25, 38, 58, 5, 5),

		_rpd_space("library_main", "Библиотека",
			"library", "library", 56, 90, 125, 8, 7, 4.0),

		_rpd_space("east_corridor", "Восточный коридор",
			"corridor", "east_corridor", 15, 28, 42, 3, 5),

		_rpd_space("medallion_room", "Комната медальонов",
			"objective", "medallion_room", 25, 45, 70, 5, 5),

		_rpd_space("darkroom", "Тёмная комната",
			"support_room", "darkroom", 22.5, 36, 55, 4.5, 5),

		_rpd_space("underground", "Вход в подземный комплекс",
			"objective", "underground", 36, 62, 95, 6, 6)
	]

	var transitions := [
		_rpd_transition(
			"hall_to_west_office",
			"main_hall_ground", "west_office",
			"main_hall", "west_office"
		),

		_rpd_transition(
			"hall_to_east_office",
			"main_hall_ground", "east_office",
			"main_hall", "east_office"
		),

		_rpd_transition(
			"hall_to_stairwell",
			"main_hall_ground", "stairwell_lower",
			"main_hall", "stairwell"
		),

		_rpd_transition(
			"hall_to_library",
			"main_hall_gallery", "library_main",
			"main_hall", "library"
		),

		_rpd_transition(
			"hall_gallery_stairs",
			"main_hall_ground", "main_hall_gallery",
			"", "", "", true
		),

		_rpd_transition(
			"stairwell_vertical_stairs",
			"stairwell_lower", "stairwell_upper",
			"", "", "", true
		),

		_rpd_transition(
			"stairwell_to_third_floor",
			"stairwell_upper", "third_floor",
			"stairwell", "third_floor"
		),

		_rpd_transition(
			"third_floor_to_storage",
			"third_floor", "storage_room",
			"third_floor", "storage_room"
		),

		_rpd_transition(
			"storage_to_library_gate",
			"storage_room", "library_main",
			"storage_room", "library",
			"spade_door"
		),

		_rpd_transition(
			"east_office_to_corridor",
			"east_office", "east_corridor",
			"east_office", "east_corridor"
		),

		_rpd_transition(
			"corridor_to_medallion_room",
			"east_corridor", "medallion_room",
			"east_corridor", "medallion_room"
		),

		_rpd_transition(
			"west_office_to_darkroom",
			"west_office", "darkroom",
			"west_office", "darkroom"
		),

		_rpd_transition(
			"hall_to_underground_gate",
			"main_hall_ground", "underground",
			"main_hall", "underground",
			"goddess_gate"
		)
	]

	return {
		"schema_version": 1,
		"level_id": "re2r_rpd",
		"display_name": "RPD · Authored Spatial Structure",
		"places": [{
			"id": place_id,
			"name": "Raccoon Police Department",
			"function_tags": [
				"public_building",
				"police_station",
				"multi_level"
			]
		}],
		"subplaces": [],
		"spaces": spaces,
		"transitions": transitions,
		"routes": [],
		"sequences": [],
		"landmarks": [],
		"anchors": [],
		"event_placements": [],
		"constraints": []
	}


func _rpd_space(
	id: String,
	space_name: String,
	role: String,
	quest_location: String,
	min_area: float,
	target_area: float,
	max_area: float,
	min_width: float,
	min_depth: float,
	clear_height: float = 3.0,
	max_aspect: float = 2.5,
	is_start: bool = false
) -> Dictionary:
	var properties := {
		"spatial_demand": {
			"min_area_m2": min_area,
			"target_area_m2": target_area,
			"max_area_m2": max_area,
			"min_width_m": min_width,
			"min_depth_m": min_depth,
			"clear_height_m": clear_height,
			"max_aspect_ratio": max_aspect,
			"capacity": 8,
			"min_entry_count": 1,
			"preferred_entry_count": 2
		}
	}

	var result := {
		"id": id,
		"name": space_name,
		"spatial_role": role,
		"quest_location_id": quest_location,
		"place_ids": ["rpd_building"],
		"subplace_ids": [],
		"affordances": [],
		"target_properties": properties
	}

	if is_start:
		result["is_start"] = true

	return result


func _rpd_transition(
	id: String,
	from_space: String,
	to_space: String,
	from_location: String = "",
	to_location: String = "",
	gate_id: String = "",
	is_vertical: bool = false
) -> Dictionary:
	var result := {
		"id": id,
		"from_space_id": from_space,
		"to_space_id": to_space,
		"kind": "stair" if is_vertical else "corridor",
		"directionality": "bidirectional",
		"route_roles": [],
		"spatial_demand": {
			"geometry_mode": "connector",
			"min_width_m": 1.2 if is_vertical else 1.8,
			"preferred_width_m": 1.8 if is_vertical else 2.4,
			"min_clear_height_m": 2.2 if is_vertical else 2.4,
			"vertical": is_vertical,
			"min_vertical_rise_m": 2.4 if is_vertical else 0.0,
			"preferred_vertical_rise_m": 3.6 if is_vertical else 0.0,
			"min_connector_length_m": 2.0,
			"preferred_connector_length_m": 3.0
		}
	}

	if not from_location.is_empty() and not to_location.is_empty():
		result["quest_connection"] = {
			"from_location_id": from_location,
			"to_location_id": to_location
		}

	if not gate_id.is_empty():
		result["gate_id"] = gate_id

	return result
