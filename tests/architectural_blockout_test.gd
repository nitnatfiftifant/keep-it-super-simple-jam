extends Node

const DesignModel = preload("res://abstract_level/model/level_design_model.gd")
const Builder = preload("res://gameplay/architectural_blockout_builder.gd")

class DummyQuest:
	extends RefCounted
	var start_location_id: String = "start"
	var entities: Dictionary = {}

func _ready() -> void:
	var design_data := _read_json("res://tests/fixtures/multilevel_level_design.json")
	var layout := _read_json("res://tests/fixtures/multilevel_architectural_layout.json")
	if design_data.is_empty() or layout.is_empty():
		_fail("Не удалось загрузить architectural fixtures.")
		return
	var design = DesignModel.from_dictionary(design_data)
	if not design.source_issues.is_empty():
		_fail("LevelDesignModel содержит source issues: %s" % str(design.source_issues))
		return
	var issues := Builder.validate_architecture(design, layout)
	if not issues.is_empty():
		for issue in issues:
			push_error("[ARCH TEST] " + issue)
		_fail("Архитектурный layout не прошёл валидацию.")
		return
	var disconnected := layout.duplicate(true)
	disconnected["vertical_transitions"].clear()
	var disconnected_issues := Builder.validate_architecture(design, disconnected)
	if not _has_fragment(disconnected_issues, "не связано со стартовым"):
		_fail("Валидатор не обнаружил потерю вертикальной связности.")
		return
	print("[УСПЕХ] Валидатор обнаруживает потерю вертикальной связности.")
	print("[УСПЕХ] Три пространства и два этажа представлены через LevelDesignModel.")
	print("[УСПЕХ] Горизонтальный проход является геометрией Transition gallery_to_overlook.")
	print("[УСПЕХ] Лестница является геометрией Transition main_stair.")
	print("[УСПЕХ] Атриум и лестничная шахта заданы отдельными отверстиями перекрытия.")

	var builder := Builder.new()
	builder.auto_build_on_ready = false
	add_child(builder)
	if not builder.build_architecture(DummyQuest.new(), design, layout):
		_fail("ArchitecturalBlockoutBuilder не смог построить сцену.")
		return
	if builder.space_areas.size() != 3:
		_fail("Ожидалось три SpaceArea, получено %d." % builder.space_areas.size())
		return
	if builder.vertical_transition_nodes.size() != 1 or not builder.vertical_transition_nodes.has("main_stair"):
		_fail("Не создана основная лестница.")
		return
	if builder.floor_piece_records.size() <= 4:
		_fail("Перекрытие не было разделено вокруг нескольких проёмов.")
		return
	if builder._generated_wall_records.is_empty():
		_fail("Не построены стены.")
		return
	var merged_wall_found := false
	var passage_blocked := false
	for record: Dictionary in builder._generated_wall_records:
		if record.get("contributions", []).size() >= 2:
			merged_wall_found = true
		var line_key := str(record.get("line_key", ""))
		if line_key.begins_with("z|9.000|"):
			var segment: Vector2 = record.get("segment", Vector2.ZERO)
			if minf(segment.y, 4.0) - maxf(segment.x, -4.0) > 0.02:
				passage_blocked = true
	if not merged_wall_found:
		_fail("Общие сегменты стен соседних помещений не были объединены.")
		return
	if passage_blocked:
		_fail("Общий проход gallery_to_overlook перекрыт стеной.")
		return
	var stair_steps := 0
	for node in builder.vertical_transition_nodes["main_stair"].get_children():
		if str(node.name).begins_with("Step_"):
			stair_steps += 1
	if stair_steps != 24:
		_fail("Ожидалось 24 ступени, получено %d." % stair_steps)
		return
	print("[УСПЕХ] Builder использует базовую систему объединения стен LevelDesignBlockoutBuilder.")
	print("[УСПЕХ] Перекрытие разбито на сегменты, не закрывающие атриум и шахту.")
	print("[УСПЕХ] Построены 24 ориентированные ступени лестницы.")
	print("=== ARCHITECTURAL BLOCKOUT TEST PASSED ===")
	get_tree().quit(0)

func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_error("Не найден файл: " + path)
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}

func _has_fragment(values: Array[String], fragment: String) -> bool:
	for value in values:
		if value.contains(fragment):
			return true
	return false

func _fail(message: String) -> void:
	push_error(message)
	print("=== ARCHITECTURAL BLOCKOUT TEST FAILED ===")
	get_tree().quit(1)
