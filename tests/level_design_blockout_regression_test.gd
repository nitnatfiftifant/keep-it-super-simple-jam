extends Node

const LevelModelScript = preload("res://abstract_level/model/level_model.gd")
const LevelValidatorScript = preload("res://abstract_level/validation/level_validator.gd")
const LayoutValidatorScript = preload("res://gameplay/level_design_layout_validator.gd")
const BlockoutBuilderScript = preload("res://gameplay/level_design_blockout_builder.gd")

func _ready() -> void:
	var quest_data := _read_json("res://tests/fixtures/sample_clinic.json")
	var design_data := _read_json("res://tests/fixtures/sample_clinic_level_design.json")
	var layout_data := _read_json("res://tests/fixtures/sample_clinic_level_design_layout.json")
	if quest_data.is_empty() or design_data.is_empty() or layout_data.is_empty():
		_fail("Не удалось загрузить fixtures.")
		return

	var package_data: Dictionary = quest_data.duplicate(true)
	package_data["level_design"] = design_data
	var model = LevelModelScript.from_dictionary(package_data)
	if model.level_design == null:
		_fail("LevelModel не загрузил LevelDesignModel.")
		return
	var quest_report: Dictionary = LevelValidatorScript.validate(model, 50000)
	if not bool(quest_report.get("valid", false)):
		_fail("QuestValidator не подтвердил исходную квестовую модель.")
		return
	print("[УСПЕХ] QuestModel проходит прежний LevelValidator.")

	var design_issues: Array = model.validate_level_design()
	if _has_errors(design_issues):
		_print_issues("DESIGN", design_issues)
		_fail("LevelDesignModel не проходит валидацию.")
		return
	print("[УСПЕХ] LevelDesignModel сохраняет независимую структуру пространств и переходов.")

	var layout_issues: Array = LayoutValidatorScript.validate(model.level_design, layout_data, str(model.start_location_id))
	if _has_errors(layout_issues):
		_print_issues("LAYOUT", layout_issues)
		_fail("Spatial Layout не проходит валидацию.")
		return
	print("[УСПЕХ] Все LevelSpaces имеют физические позиции, а порты переходов совпадают.")

	if model.level_design.spaces.size() != 8 or model.locations.size() != 4:
		_fail("Fixture должен описывать восемь LevelSpaces для четырёх Quest Locations.")
		return
	var records_a: Dictionary = model.level_design.spaces["space_records_approach"]
	var records_b: Dictionary = model.level_design.spaces["space_records_storage"]
	if str(records_a.get("quest_location_id", "")) != str(records_b.get("quest_location_id", "")):
		_fail("Несколько LevelSpaces не привязаны к одной Quest Location.")
		return
	print("[УСПЕХ] Одна Quest Location реализуется несколькими физическими LevelSpaces.")

	var broken_layout: Dictionary = layout_data.duplicate(true)
	var transition_layouts: Array = broken_layout["transitions"]
	transition_layouts.erase(transition_layouts[0])
	broken_layout["transitions"] = transition_layouts
	var broken_issues: Array = LayoutValidatorScript.validate(model.level_design, broken_layout, str(model.start_location_id))
	if not _has_issue(broken_issues, "LAYOUT_TRANSITION_MISSING"):
		_fail("Layout Validator не обнаружил отсутствующую геометрию Transition.")
		return
	if not _has_issue(broken_issues, "LAYOUT_SPACE_UNREACHABLE"):
		_fail("Layout Validator не обнаружил физически отрезанную пространственную ветку.")
		return
	print("[УСПЕХ] Валидатор обнаруживает отсутствующий переход и физически отрезанную ветку.")

	var overlap_layout: Dictionary = layout_data.duplicate(true)
	var space_layouts: Array = overlap_layout["spaces"]
	for index in range(space_layouts.size()):
		if str(space_layouts[index].get("space_id", "")) == "space_records_approach":
			space_layouts[index]["center"] = [0.0, 0.0, 0.0]
			break
	overlap_layout["spaces"] = space_layouts
	var overlap_issues: Array = LayoutValidatorScript.validate(model.level_design, overlap_layout, str(model.start_location_id))
	if not _has_issue(overlap_issues, "LAYOUT_SPACES_OVERLAP"):
		_fail("Layout Validator не обнаружил пересечение LevelSpaces.")
		return
	print("[УСПЕХ] Валидатор обнаруживает пересечение пространств.")

	var builder := BlockoutBuilderScript.new()
	add_child(builder)
	if not builder.build(model, model.level_design, layout_data):
		_fail("Blockout Builder не смог собрать физическую сцену.")
		return
	if builder.space_areas.size() != model.level_design.spaces.size():
		_fail("Blockout Builder создал неверное количество Space Areas.")
		return
	if builder.entity_areas.size() != model.level_design.event_placements.size():
		_fail("Blockout Builder создал неверное количество интерактивных областей.")
		return
	if not builder.gate_bodies.has("archive_gate"):
		_fail("Физическое тело двери архива не создано.")
		return
	print("[УСПЕХ] Blockout Builder создаёт пространства, интерактивные anchors и физическую дверь.")

	print("=== LEVEL DESIGN BLOCKOUT REGRESSION TEST PASSED ===")
	get_tree().quit(0)

func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_error("Не найден fixture: " + path)
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}

func _has_errors(issues: Array) -> bool:
	for issue: Dictionary in issues:
		if str(issue.get("severity", "ERROR")) == "ERROR":
			return true
	return false

func _has_issue(issues: Array, code: String) -> bool:
	for issue: Dictionary in issues:
		if str(issue.get("code", "")) == code:
			return true
	return false

func _print_issues(label: String, issues: Array) -> void:
	for issue: Dictionary in issues:
		print("[%s] %s: %s" % [label, str(issue.get("code", "UNKNOWN")), str(issue.get("message", ""))])

func _fail(message: String) -> void:
	push_error(message)
	print("=== LEVEL DESIGN BLOCKOUT REGRESSION TEST FAILED ===")
	get_tree().quit(1)
