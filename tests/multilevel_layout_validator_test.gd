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
	print("[УСПЕХ] Два этажа и четыре пространства корректно описаны.")
	print("[УСПЕХ] Вертикальные переходы связывают разные этажи явными сущностями.")
	print("[УСПЕХ] Точки начала и конца лестниц лежат внутри соответствующих пространств.")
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
