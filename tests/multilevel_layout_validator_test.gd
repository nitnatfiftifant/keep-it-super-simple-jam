extends Node

const Validator = preload("res://gameplay/multilevel_layout_validator.gd")

func _ready() -> void:
	var path := "res://tests/fixtures/multilevel_atrium_layout.json"
	if not FileAccess.file_exists(path):
		_fail("Не найден fixture: " + path)
		return
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(data) != TYPE_DICTIONARY:
		_fail("Fixture не является JSON object.")
		return
	var issues := Validator.validate(data)
	if not issues.is_empty():
		for issue in issues:
			push_error("[MULTILEVEL TEST] " + issue)
		_fail("Эталонная многоуровневая композиция не прошла валидацию.")
		return
	var ground_space: Dictionary = {}
	for space: Dictionary in data.get("spaces", []):
		if str(space.get("space_id", "")) == "atrium_ground":
			ground_space = space
	if str(ground_space.get("open_side", "")) == "east":
		_fail("Восточная стена нижнего атриума не должна быть открыта под east_overlook.")
		return
	if data.get("spaces", []).size() != 3:
		_fail("Ожидалось три пространства: нижний атриум, верхняя галерея и восточный overlook.")
		return
	if data.get("floor_openings", []).size() != 2:
		_fail("Верхний этаж должен иметь отдельные проёмы атриума и лестничной шахты.")
		return
	if data.get("vertical_transitions", []).size() != 1:
		_fail("В композиции должна быть одна главная лестница.")
		return
	if data.get("horizontal_transitions", []).size() != 1:
		_fail("Галерея должна иметь один явный горизонтальный проход в восточную зону.")
		return
	print("[УСПЕХ] Два этажа и три функциональных пространства корректно описаны.")
	print("[УСПЕХ] Восточная стена нижнего атриума закрывает пространство под east_overlook.")
	print("[УСПЕХ] Верхняя галерея имеет отдельные проёмы атриума и лестничной шахты.")
	print("[УСПЕХ] Одна главная лестница соединяет этажи через собственную шахту.")
	print("[УСПЕХ] Галерея и восточная зона соединены явным горизонтальным проходом.")
	print("[УСПЕХ] Все пространства связаны явными горизонтальными и вертикальными переходами.")
	var broken: Dictionary = data.duplicate(true)
	broken["vertical_transitions"].clear()
	var broken_issues := Validator.validate(broken)
	if not _contains(broken_issues, "не связано со стартовым"):
		_fail("Валидатор не обнаружил потерю вертикальной связности.")
		return
	print("[УСПЕХ] Валидатор обнаруживает физически изолированный верхний этаж.")
	print("=== MULTILEVEL LAYOUT VALIDATOR TEST PASSED ===")
	get_tree().quit(0)

func _contains(values: Array[String], fragment: String) -> bool:
	for value in values:
		if value.contains(fragment):
			return true
	return false

func _fail(message: String) -> void:
	push_error(message)
	print("=== MULTILEVEL LAYOUT VALIDATOR TEST FAILED ===")
	get_tree().quit(1)
