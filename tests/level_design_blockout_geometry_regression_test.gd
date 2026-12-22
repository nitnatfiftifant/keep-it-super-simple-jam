extends Node

const LevelModelScript = preload("res://abstract_level/model/level_model.gd")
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
	var builder := BlockoutBuilderScript.new()
	builder.debug_geometry = true
	add_child(builder)
	if not builder.build(model, model.level_design, layout_data):
		_fail("Builder не смог построить тестовую геометрию.")
		return

	var found_records_west := false
	var found_records_east := false
	for child in builder.get_children():
		if not child is StaticBody3D or not str(child.name).begins_with("Wall"):
			continue
		var sources: Array = child.get_meta("wall_sources", [])
		for source: Dictionary in sources:
			if str(source.get("space_id", "")) != "space_records_storage":
				continue
			if is_equal_approx(float(child.position.x), -25.0):
				found_records_west = true
			if is_equal_approx(float(child.position.x), -20.0):
				found_records_east = true
	if not found_records_west or not found_records_east:
		_fail("Стены records_storage не находятся на ожидаемых мировых координатах X=-25 и X=-20. west=%s east=%s" % [found_records_west, found_records_east])
		return
	print("[УСПЕХ] Стены смещённых пространств построены в мировых координатах, а не около мирового нуля.")

	var audit: Dictionary = builder.last_geometry_audit
	if audit.is_empty():
		_fail("Builder не сохранил результат геометрического аудита.")
		return
	if not bool(audit.get("valid", false)):
		for message: String in audit.get("errors", []):
			print("[ОШИБКА АУДИТА] " + message)
		_fail("Геометрический аудит обнаружил %d ошибок." % int(audit.get("error_count", -1)))
		return
	if int(audit.get("gate_count", 0)) != 1:
		_fail("Аудит не проверил физическую дверь archive_gate.")
		return
	if int(audit.get("checked_collisions", 0)) != int(audit.get("wall_segments", -1)):
		_fail("Аудит проверил не все коллизии стен.")
		return
	if int(audit.get("checked_visuals", 0)) != int(audit.get("wall_segments", -1)):
		_fail("Аудит проверил не все визуальные меши стен.")
		return
	if int(audit.get("checked_contributions", 0)) <= 0 or int(audit.get("checked_openings", 0)) <= 0:
		_fail("Аудит не проверил исходные сегменты или проёмы.")
		return
	print("[УСПЕХ] Геометрический аудит проверил все коллизии, меши, исходные сегменты и дверные проёмы.")
	print("=== LEVEL DESIGN BLOCKOUT GEOMETRY REGRESSION TEST PASSED ===")
	get_tree().quit(0)

func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_error("Не найден fixture: " + path)
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}

func _fail(message: String) -> void:
	push_error(message)
	print("=== LEVEL DESIGN BLOCKOUT GEOMETRY REGRESSION TEST FAILED ===")
	get_tree().quit(1)
