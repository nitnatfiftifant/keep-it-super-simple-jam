extends Control

const LevelModelScript = preload("res://abstract_level/model/level_model.gd")
const WorldStateScript = preload("res://abstract_level/model/world_state.gd")
const ConditionEvaluatorScript = preload("res://abstract_level/model/condition_evaluator.gd")
const ActionExecutorScript = preload("res://abstract_level/model/action_executor.gd")
const LevelValidatorScript = preload("res://abstract_level/validation/level_validator.gd")
const ReachabilitySolverScript = preload("res://abstract_level/analysis/reachability_solver.gd")
const TextSessionScript = preload("res://abstract_level/simulation/text_session.gd")

const MISSION_FIXTURE := "res://tests/fixtures/mission_only_sample.json"
const SPATIAL_FIXTURE := "res://tests/fixtures/sample_clinic.json"

var _output: RichTextLabel
var _command_line: LineEdit
var _fixture_picker: OptionButton
var _active_model: LevelModel
var _session: TextSession

func _ready() -> void:
	_build_interface()
	_start_session()
	_append_line("Ready. Run checks or use the text command input below.")

func _build_interface() -> void:
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_top", 14)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_bottom", 14)
	add_child(margin)

	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 10)
	layout.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	layout.size_flags_vertical = Control.SIZE_EXPAND_FILL
	margin.add_child(layout)

	var heading := Label.new()
	heading.text = "Abstract Level Generator | Editor Test Bench"
	heading.add_theme_font_size_override("font_size", 22)
	layout.add_child(heading)

	var description := Label.new()
	description.text = "Abstract gameplay logic only. No geometry, meshes, physics or navigation."
	description.modulate = Color(0.72, 0.76, 0.82)
	layout.add_child(description)

	var toolbar := HBoxContainer.new()
	toolbar.add_theme_constant_override("separation", 8)
	layout.add_child(toolbar)

	var run_tests_button := Button.new()
	run_tests_button.text = "Run core tests"
	run_tests_button.pressed.connect(_run_tests)
	toolbar.add_child(run_tests_button)

	var new_session_button := Button.new()
	new_session_button.text = "New session"
	new_session_button.pressed.connect(_start_session)
	toolbar.add_child(new_session_button)

	var demo_button := Button.new()
	demo_button.text = "Run sample route"
	demo_button.pressed.connect(_run_sample_route)
	toolbar.add_child(demo_button)

	_fixture_picker = OptionButton.new()
	_fixture_picker.add_item("Mission-only fixture", 0)
	_fixture_picker.add_item("Spatialized clinic fixture", 1)
	_fixture_picker.select(0)
	_fixture_picker.item_selected.connect(_on_fixture_selected)
	toolbar.add_child(_fixture_picker)

	var clear_button := Button.new()
	clear_button.text = "Clear output"
	clear_button.pressed.connect(_clear_output)
	toolbar.add_child(clear_button)

	_output = RichTextLabel.new()
	_output.bbcode_enabled = false
	_output.selection_enabled = true
	_output.scroll_following = true
	_output.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_output.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_output.custom_minimum_size = Vector2(0, 420)
	_output.add_theme_font_size_override("normal_font_size", 14)
	layout.add_child(_output)

	var command_row := HBoxContainer.new()
	command_row.add_theme_constant_override("separation", 8)
	layout.add_child(command_row)

	_command_line = LineEdit.new()
	_command_line.placeholder_text = "Command: look, inspect archive_gate, move records_office, take staff_card, use fuse on power_panel, leads, inventory, state"
	_command_line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_command_line.text_submitted.connect(_on_command_submitted)
	command_row.add_child(_command_line)

	var send_button := Button.new()
	send_button.text = "Send"
	send_button.pressed.connect(_send_command)
	command_row.add_child(send_button)

func _on_fixture_selected(_index: int) -> void:
	_start_session()

func _fixture_path() -> String:
	if _fixture_picker != null and _fixture_picker.selected == 1:
		return SPATIAL_FIXTURE
	return MISSION_FIXTURE

func _start_session() -> void:
	var fixture_path := _fixture_path()
	var model := _load_model(fixture_path)
	if model == null:
		_append_line("[ERROR] Could not load fixture: %s" % fixture_path)
		return
	_active_model = model
	_session = TextSessionScript.new(_active_model)
	_append_line("")
	_append_line("=== NEW SESSION: %s ===" % _active_model.level_id)
	_append_result("look", _session.execute_command("look"))

func _on_command_submitted(_text: String) -> void:
	_send_command()

func _send_command() -> void:
	if _session == null:
		_append_line("[ERROR] Start a session first.")
		return
	var command := _command_line.text.strip_edges()
	if command.is_empty():
		return
	_command_line.clear()
	_append_result(command, _session.execute_command(command))

func _run_sample_route() -> void:
	_start_session()
	if _session == null:
		return

	var commands: Array[String]
	if _active_model.is_spatialized():
		commands = [
			"move archive",
			"move records_office",
			"take staff_card",
			"move reception",
			"move generator_room",
			"take fuse",
			"use fuse on power_panel",
			"move reception",
			"use staff_card on archive_gate",
			"move archive",
			"take case_file"
		]
	else:
		commands = [
			"take staff_card",
			"inspect archive_gate",
			"take staff_card",
			"take fuse",
			"use fuse on power_panel",
			"use staff_card on archive_gate",
			"take case_file"
		]

	for command_index in range(commands.size()):
		var command := commands[command_index]
		var result: Dictionary = _session.execute_command(command)
		var expected_block := command_index == 0
		_append_result(command, result)
		if expected_block:
			if bool(result.get("ok", false)):
				_append_line("[FAIL] Expected the first command to be blocked.")
				return
		elif not bool(result.get("ok", false)):
			_append_line("[STOP] Sample route stopped at command: %s" % command)
			return

	if bool(_session.state.completed_tasks.get("case_file", false)):
		_append_line("[GOAL] Sample route completed.")
	else:
		_append_line("[FAIL] Sample route ended without completing the goal.")

func _run_tests() -> void:
	_append_line("")
	_append_line("=== CORE TESTS ===")
	var tests: Array[Dictionary] = [
		{"name": "Mission-only model has no spatial layer", "call": Callable(self, "_test_mission_only")},
		{"name": "Spatialized fixture has a valid abstract map", "call": Callable(self, "_test_spatial_structure")},
		{"name": "Mission-only model passes structural validation", "call": Callable(self, "_test_mission_validation")},
		{"name": "Spatialized model passes structural validation", "call": Callable(self, "_test_spatial_validation")},
		{"name": "Geometry fields are rejected", "call": Callable(self, "_test_geometry_rejected")},
		{"name": "Condition evaluator handles ALL, ANY and NOT", "call": Callable(self, "_test_condition_operators")},
		{"name": "Key acquisition is blocked before lock discovery", "call": Callable(self, "_test_reveal_before_key")},
		{"name": "Independent mission branches work in either order", "call": Callable(self, "_test_branch_orders")},
		{"name": "AND gate requires both the key and restored power", "call": Callable(self, "_test_and_gate")},
		{"name": "Action effects roll back after a failed effect", "call": Callable(self, "_test_atomic_effects")},
		{"name": "Spatial movement respects abstract gate state", "call": Callable(self, "_test_spatial_playthrough")},
		{"name": "Mission-only goal is reachable", "call": Callable(self, "_test_mission_reachability")},
		{"name": "Spatialized goal is reachable", "call": Callable(self, "_test_spatial_reachability")},
		{"name": "Search cap is reported as inconclusive", "call": Callable(self, "_test_search_cap")},
		{"name": "BFS explores declared puzzle solution options", "call": Callable(self, "_test_solver_enumerates_solve_options")}
	]

	var passed := 0
	var failed := 0
	for test: Dictionary in tests:
		var ok := bool(test["call"].call())
		if ok:
			passed += 1
			_append_line("[PASS] %s" % str(test["name"]))
		else:
			failed += 1
			_append_line("[FAIL] %s" % str(test["name"]))
	_append_line("--- RESULT: %d passed, %d failed ---" % [passed, failed])

func _test_mission_only() -> bool:
	var model := _load_model(MISSION_FIXTURE)
	return model != null and not model.is_spatialized() and model.validate_structure().is_empty()

func _test_spatial_structure() -> bool:
	var model := _load_model(SPATIAL_FIXTURE)
	return model != null and model.is_spatialized() and model.locations.size() == 4 and model.start_location_id == "reception"

func _test_mission_validation() -> bool:
	var model := _load_model(MISSION_FIXTURE)
	return model != null and model.validate_structure().is_empty()

func _test_spatial_validation() -> bool:
	var model := _load_model(SPATIAL_FIXTURE)
	return model != null and model.validate_structure().is_empty()

func _test_geometry_rejected() -> bool:
	var invalid_data: Dictionary = {
		"level_id": "invalid_geometry",
		"entities": [{"id": "bad_room", "type": "task", "position": {"x": 1, "y": 2, "z": 3}}]
	}
	var invalid_model: LevelModel = LevelModelScript.from_dictionary(invalid_data)
	for issue: Dictionary in invalid_model.validate_structure():
		if str(issue.get("code", "")) == "GEOMETRY_FIELD_FORBIDDEN":
			return true
	return false

func _test_condition_operators() -> bool:
	var model := _load_model(MISSION_FIXTURE)
	if model == null:
		return false
	var state: WorldState = WorldStateScript.create_for_level(model)
	var all_expr := {"op": "ALL", "children": [
		{"op": "HAS_ITEM", "item_id": "staff_card"},
		{"op": "FLAG", "flag_id": "power_restored", "equals": true}
	]}
	if bool(ConditionEvaluatorScript.evaluate(all_expr, state, model).get("ok", false)):
		return false
	state.add_item("staff_card")
	state.flags["power_restored"] = true
	if not bool(ConditionEvaluatorScript.evaluate(all_expr, state, model).get("ok", false)):
		return false
	var any_expr := {"op": "ANY", "children": [
		{"op": "HAS_ITEM", "item_id": "missing_key"},
		{"op": "FLAG", "flag_id": "power_restored", "equals": true}
	]}
	if not bool(ConditionEvaluatorScript.evaluate(any_expr, state, model).get("ok", false)):
		return false
	var not_expr := {"op": "NOT", "child": {"op": "HAS_ITEM", "item_id": "missing_key"}}
	return bool(ConditionEvaluatorScript.evaluate(not_expr, state, model).get("ok", false))

func _test_reveal_before_key() -> bool:
	var model := _load_model(MISSION_FIXTURE)
	if model == null:
		return false
	var session: TextSession = TextSessionScript.new(model)
	if bool(session.execute_command("take staff_card").get("ok", false)):
		return false
	if not bool(session.execute_command("inspect archive_gate").get("ok", false)):
		return false
	return bool(session.execute_command("take staff_card").get("ok", false)) and session.state.has_item("staff_card")

func _test_branch_orders() -> bool:
	return _run_mission_route(["staff", "power"]) and _run_mission_route(["power", "staff"])

func _run_mission_route(order: Array) -> bool:
	var model := _load_model(MISSION_FIXTURE)
	if model == null:
		return false
	var session: TextSession = TextSessionScript.new(model)
	if not bool(session.execute_command("inspect archive_gate").get("ok", false)):
		return false
	for branch: String in order:
		if branch == "staff":
			if not bool(session.execute_command("take staff_card").get("ok", false)):
				return false
		else:
			if not bool(session.execute_command("take fuse").get("ok", false)):
				return false
			if not bool(session.execute_command("use fuse on power_panel").get("ok", false)):
				return false
	var opened := session.execute_command("use staff_card on archive_gate")
	if not bool(opened.get("ok", false)):
		return false
	var completed := session.execute_command("take case_file")
	return bool(completed.get("ok", false)) and bool(session.state.completed_tasks.get("case_file", false))

func _test_and_gate() -> bool:
	var model := _load_model(MISSION_FIXTURE)
	if model == null:
		return false
	var session: TextSession = TextSessionScript.new(model)
	if not session.execute_command("inspect archive_gate").get("ok", false):
		return false
	if not session.execute_command("take staff_card").get("ok", false):
		return false
	if session.execute_command("use staff_card on archive_gate").get("ok", false):
		return false
	if not session.execute_command("take fuse").get("ok", false):
		return false
	if not session.execute_command("use fuse on power_panel").get("ok", false):
		return false
	return bool(session.execute_command("use staff_card on archive_gate").get("ok", false))

func _test_atomic_effects() -> bool:
	var model_data: Dictionary = {
		"level_id": "atomic_test",
		"state_flags": [],
		"entities": [{"id": "fuse", "type": "item_tool"}],
		"actions": [{
			"id": "atomic_test",
			"verb": "act",
			"prerequisite": {"op": "HAS_ITEM", "item_id": "fuse"},
			"effects": [
				{"op": "REMOVE_ITEM", "item_id": "fuse"},
				{"op": "REMOVE_RESOURCE", "resource_id": "ammo", "amount": 99}
			]
		}]
	}
	var model: LevelModel = LevelModelScript.from_dictionary(model_data)
	var state: WorldState = WorldStateScript.create_for_level(model)
	state.add_item("fuse")
	var result: Dictionary = ActionExecutorScript.execute("atomic_test", model, state)
	return not bool(result.get("ok", false)) and state.has_item("fuse")

func _test_spatial_playthrough() -> bool:
	var model := _load_model(SPATIAL_FIXTURE)
	if model == null:
		return false
	var session: TextSession = TextSessionScript.new(model)
	if session.execute_command("move archive").get("ok", false):
		return false
	var commands: Array[String] = [
		"move records_office", "take staff_card", "move reception",
		"move generator_room", "take fuse", "use fuse on power_panel",
		"move reception", "use staff_card on archive_gate",
		"move archive", "take case_file"
	]
	for command: String in commands:
		if not bool(session.execute_command(command).get("ok", false)):
			return false
	return bool(session.state.completed_tasks.get("case_file", false))

func _test_mission_reachability() -> bool:
	var model := _load_model(MISSION_FIXTURE)
	if model == null:
		return false
	var report: Dictionary = LevelValidatorScript.validate(model)
	return bool(report.get("valid", false)) and str(report.get("reachability", {}).get("status", "")) == "REACHABLE"

func _test_spatial_reachability() -> bool:
	var model := _load_model(SPATIAL_FIXTURE)
	if model == null:
		return false
	return str(ReachabilitySolverScript.solve(model).get("status", "")) == "REACHABLE"

func _test_search_cap() -> bool:
	var model := _load_model(MISSION_FIXTURE)
	if model == null:
		return false
	return str(ReachabilitySolverScript.solve(model, 1).get("status", "")) == "INCONCLUSIVE"

func _test_solver_enumerates_solve_options() -> bool:
	var puzzle_data: Dictionary = {
		"level_id": "puzzle_option_search",
		"entities": [
			{"id": "glyph_panel", "type": "puzzle", "globally_inspectable": true},
			{"id": "archive_gate", "type": "gate"},
			{"id": "case_file", "type": "objective"}
		],
		"goal_entity_ids": ["case_file"],
		"actions": [
			{
				"id": "solve_glyph_panel",
				"verb": "solve",
				"target_id": "glyph_panel",
				"allowed_options": ["wrong", "correct"],
				"prerequisite": {"op": "ENTITY_REVEALED", "entity_id": "glyph_panel"},
				"effects": [{"op": "SET_CHOICE", "choice_id": "glyph_answer"}]
			},
			{
				"id": "open_archive_gate",
				"verb": "act",
				"prerequisite": {"op": "CHOICE", "choice_id": "glyph_answer", "value": "correct"},
				"effects": [{"op": "OPEN_GATE", "gate_id": "archive_gate"}]
			},
			{
				"id": "complete_case_file",
				"verb": "take",
				"target_id": "case_file",
				"prerequisite": {"op": "GATE_OPEN", "gate_id": "archive_gate"},
				"effects": [{"op": "COMPLETE_TASK", "task_id": "case_file"}]
			}
		]
	}
	var model: LevelModel = LevelModelScript.from_dictionary(puzzle_data)
	if not model.validate_structure().is_empty():
		return false
	return str(ReachabilitySolverScript.solve(model).get("status", "")) == "REACHABLE"

func _load_model(path: String) -> LevelModel:
	if not FileAccess.file_exists(path):
		return null
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(parsed) != TYPE_DICTIONARY:
		return null
	return LevelModelScript.from_dictionary(parsed)

func _append_result(command: String, result: Dictionary) -> void:
	var status := "OK" if bool(result.get("ok", false)) else "BLOCKED"
	_append_line("> %s" % command)
	_append_line("[%s] %s" % [status, str(result.get("message", "No message."))])

func _append_line(value: String) -> void:
	_output.append_text(value + "\n")

func _clear_output() -> void:
	_output.clear()
