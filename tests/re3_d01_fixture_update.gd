extends Node

const FIXTURE_PATH := "res://tests/fixtures/re3_nemesis_clock_hospital.json"
const REQUIRED_POLICIES := {
	"open_balcony": "guaranteed",
	"open_chronos_gate": "guaranteed",
	"open_sickroom": "guaranteed"
}

func _ready() -> void:
	print("=== RE3 D01 FIXTURE UPDATE ===")
	if not FileAccess.file_exists(FIXTURE_PATH):
		push_error("Не найден fixture: %s" % FIXTURE_PATH)
		get_tree().quit(1)
		return

	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(FIXTURE_PATH))
	if typeof(parsed) != TYPE_DICTIONARY or not parsed.has("quest"):
		push_error("Некорректная структура JSON fixture.")
		get_tree().quit(1)
		return

	var root: Dictionary = parsed
	var quest: Dictionary = root["quest"]
	var actions: Array = quest.get("actions", [])
	var updated: Array[String] = []
	for action_value: Variant in actions:
		if typeof(action_value) != TYPE_DICTIONARY:
			continue
		var action: Dictionary = action_value
		var action_id := str(action.get("id", ""))
		if REQUIRED_POLICIES.has(action_id):
			action["reveal_policy"] = REQUIRED_POLICIES[action_id]
			updated.append(action_id)

	for action_id: String in REQUIRED_POLICIES:
		if not updated.has(action_id):
			push_error("В fixture отсутствует ожидаемое действие: %s" % action_id)
			get_tree().quit(1)
			return

	quest["actions"] = actions
	root["quest"] = quest
	var file := FileAccess.open(FIXTURE_PATH, FileAccess.WRITE)
	if file == null:
		push_error("Не удалось открыть fixture для записи: %s" % FIXTURE_PATH)
		get_tree().quit(1)
		return
	file.store_string(JSON.stringify(root, "\t") + "\n")
	file.close()

	print("[УСПЕХ] Политики D01 обновлены:")
	for action_id: String in REQUIRED_POLICIES:
		print("  %s = guaranteed" % action_id)
	print("Fixture перезаписан. Проверьте изменения в Git diff.")
	get_tree().quit(0)
