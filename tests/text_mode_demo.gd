extends SceneTree

const LevelModelScript = preload("res://abstract_level/model/level_model.gd")
const TextSessionScript = preload("res://abstract_level/simulation/text_session.gd")
const FIXTURE_PATH := "res://tests/fixtures/mission_only_sample.json"

func _initialize() -> void:
	print("=== ABSTRACT LEVEL: MISSION-ONLY TEXT DEMO ===")
	if not FileAccess.file_exists(FIXTURE_PATH):
		printerr("Fixture not found: " + FIXTURE_PATH)
		quit(1)
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(FIXTURE_PATH))
	if typeof(parsed) != TYPE_DICTIONARY:
		printerr("Fixture root must be a JSON object.")
		quit(1)
		return

	var model: LevelModel = LevelModelScript.from_dictionary(parsed)
	var issues: Array = model.validate_structure()
	if not issues.is_empty():
		for issue: Dictionary in issues:
			printerr("[%s] %s: %s" % [issue.get("severity", "?"), issue.get("code", "?"), issue.get("message", "")])
		quit(1)
		return

	var session: TextSession = TextSessionScript.new(model)
	var commands: Array[String] = [
		"look",
		"leads",
		"take staff_card",
		"inspect archive_gate",
		"leads",
		"take staff_card",
		"inspect fuse",
		"take fuse",
		"inspect power_panel",
		"use fuse on power_panel",
		"use staff_card on archive_gate",
		"inspect case_file",
		"take case_file",
		"inventory",
		"state",
		"leads"
	]

	for command_index: int in range(commands.size()):
		var command: String = commands[command_index]
		print("> " + command)
		var result: Dictionary = session.execute_command(command)
		print(str(result.get("message", "")))
		var should_be_blocked := command_index == 2
		if should_be_blocked and bool(result.get("ok", false)):
			printerr("Reveal-before-key policy was not enforced.")
			quit(1)
			return
		if not should_be_blocked and not bool(result.get("ok", false)):
			printerr("Demo stopped after an unexpected command failure.")
			quit(1)
			return

	if not bool(session.state.completed_tasks.get("case_file", false)):
		printerr("Demo ended without completing the objective.")
		quit(1)
		return
	print("RESULT: COMPLETED")
	quit(0)
