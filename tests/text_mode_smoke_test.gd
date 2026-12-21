extends SceneTree

const FIXTURE_PATH := "res://tests/fixtures/sample_clinic.json"

var _level: Dictionary = {}
var _passed: int = 0
var _failed: int = 0

func _initialize() -> void:
	_run_suite()

func _run_suite() -> void:
	print("=== ABSTRACT LEVEL: TEXT-MODE SMOKE TESTS ===")
	if not _load_fixture():
		quit(1)
		return

	_run_test("Unique entity IDs", _test_unique_entity_ids())
	_run_test("All relation references resolve", _test_relation_references())
	_run_test("No geometry fields in abstract entities", _test_no_geometry_fields())
	_run_test("Lock is revealed before its key is available", _test_reveal_before_key())
	_run_test("Key cannot be taken without knowing its lock", _test_key_requires_knowledge())
	_run_test("Archive gate requires both key and restored power", _test_and_gate())
	_run_test("Independent branches work in either order", _test_both_branch_orders())

	print("--- RESULT: %d passed, %d failed ---" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)

func _load_fixture() -> bool:
	if not FileAccess.file_exists(FIXTURE_PATH):
		push_error("Fixture not found: " + FIXTURE_PATH)
		return false
	var source := FileAccess.get_file_as_string(FIXTURE_PATH)
	var parsed: Variant = JSON.parse_string(source)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("Fixture root must be a JSON object.")
		return false
	_level = parsed
	return true

func _run_test(test_name: String, passed: bool) -> void:
	if passed:
		_passed += 1
		print("[PASS] " + test_name)
	else:
		_failed += 1
		printerr("[FAIL] " + test_name)

func _test_unique_entity_ids() -> bool:
	var seen: Dictionary = {}
	for entity: Dictionary in _level.get("entities", []):
		var entity_id: String = str(entity.get("id", ""))
		if entity_id.is_empty() or seen.has(entity_id):
			return false
		seen[entity_id] = true
	return true

func _test_relation_references() -> bool:
	var valid_ids: Dictionary = {}
	for entity: Dictionary in _level.get("entities", []):
		valid_ids[str(entity.get("id", ""))] = true
	for flag_id: String in _level.get("state_flags", []):
		valid_ids[flag_id] = true
	for relation: Dictionary in _level.get("relations", []):
		if not valid_ids.has(str(relation.get("source", ""))):
			return false
		if not valid_ids.has(str(relation.get("target", ""))):
			return false
	return true

func _test_no_geometry_fields() -> bool:
	var forbidden := ["x", "y", "z", "position", "rotation", "width", "height", "depth", "mesh", "navmesh"]
	for entity: Dictionary in _level.get("entities", []):
		for key: String in forbidden:
			if entity.has(key):
				return false
	return true

func _test_reveal_before_key() -> bool:
	var reception := _find_entity("reception")
	var staff_card := _find_entity("staff_card")
	if reception.is_empty() or staff_card.is_empty():
		return false
	var reveals: Array = reception.get("reveals", [])
	var knowledge_prerequisite: Array = staff_card.get("knowledge_prerequisite", [])
	return reveals.has("archive_gate") and knowledge_prerequisite.has("archive_gate")

func _test_key_requires_knowledge() -> bool:
	var state := _new_state(false)
	state["current_location"] = "records_office"
	if _take_item(state, "staff_card"):
		return false
	state["known_entities"].append("archive_gate")
	return _take_item(state, "staff_card")

func _test_and_gate() -> bool:
	var state := _new_state(true)
	if _open_gate(state, "archive_gate"):
		return false
	state["inventory"].append("staff_card")
	if _open_gate(state, "archive_gate"):
		return false
	state["flags"].append("power_restored")
	return _open_gate(state, "archive_gate")

func _test_both_branch_orders() -> bool:
	return _run_route(["records_office", "generator_room"]) and _run_route(["generator_room", "records_office"])

func _run_route(branch_order: Array) -> bool:
	var state := _new_state(true)
	for branch_id: String in branch_order:
		if not _move_to(state, branch_id):
			return false
		if branch_id == "records_office":
			if not _take_item(state, "staff_card"):
				return false
		elif branch_id == "generator_room":
			if not _take_item(state, "fuse"):
				return false
			if not _activate_power_panel(state):
				return false
		if not _move_to(state, "reception"):
			return false
	if not _open_gate(state, "archive_gate"):
		return false
	if not _move_to(state, "archive"):
		return false
	return state["current_location"] == "archive"

func _new_state(reveal_start: bool) -> Dictionary:
	var known: Array = []
	if reveal_start:
		var start_entity := _find_entity(str(_level.get("start_location_id", "")))
		for revealed_id: String in start_entity.get("reveals", []):
			known.append(revealed_id)
	return {
		"current_location": str(_level.get("start_location_id", "")),
		"visited_locations": [str(_level.get("start_location_id", ""))],
		"known_entities": known,
		"inventory": [],
		"flags": [],
		"opened_gates": []
	}

func _move_to(state: Dictionary, target_location: String) -> bool:
	var current: String = str(state.get("current_location", ""))
	var location_data: Dictionary = _level.get("locations", {}).get(current, {})
	var connections: Array = location_data.get("connections", [])
	if connections.has(target_location):
		_enter_location(state, target_location)
		return true
	for entity: Dictionary in _level.get("entities", []):
		if entity.get("type", "") != "gate":
			continue
		var gate_id: String = str(entity.get("id", ""))
		var from_id: String = str(entity.get("from", ""))
		var to_id: String = str(entity.get("to", ""))
		if state["opened_gates"].has(gate_id):
			if (from_id == current and to_id == target_location) or (to_id == current and from_id == target_location):
				_enter_location(state, target_location)
				return true
	return false

func _enter_location(state: Dictionary, target_location: String) -> void:
	state["current_location"] = target_location
	if not state["visited_locations"].has(target_location):
		state["visited_locations"].append(target_location)
	var location_entity := _find_entity(target_location)
	for revealed_id: String in location_entity.get("reveals", []):
		if not state["known_entities"].has(revealed_id):
			state["known_entities"].append(revealed_id)

func _take_item(state: Dictionary, item_id: String) -> bool:
	var item := _find_entity(item_id)
	if item.is_empty():
		return false
	if str(item.get("location_id", "")) != str(state.get("current_location", "")):
		return false
	for required_knowledge: String in item.get("knowledge_prerequisite", []):
		if not state["known_entities"].has(required_knowledge):
			return false
	if state["inventory"].has(item_id):
		return false
	state["inventory"].append(item_id)
	return true

func _activate_power_panel(state: Dictionary) -> bool:
	if str(state.get("current_location", "")) != "generator_room":
		return false
	if not state["inventory"].has("fuse"):
		return false
	state["inventory"].erase("fuse")
	if not state["flags"].has("power_restored"):
		state["flags"].append("power_restored")
	return true

func _open_gate(state: Dictionary, gate_id: String) -> bool:
	if not state["known_entities"].has(gate_id):
		return false
	if state["opened_gates"].has(gate_id):
		return true
	var condition: Dictionary = _level.get("conditions", {}).get("archive_gate_open", {})
	if not _evaluate_condition(condition, state):
		return false
	state["opened_gates"].append(gate_id)
	return true

func _evaluate_condition(condition: Dictionary, state: Dictionary) -> bool:
	match str(condition.get("op", "")):
		"ALL":
			for child: Dictionary in condition.get("children", []):
				if not _evaluate_condition(child, state):
					return false
			return true
		"ANY":
			for child: Dictionary in condition.get("children", []):
				if _evaluate_condition(child, state):
					return true
			return false
		"HAS_ITEM":
			return state["inventory"].has(str(condition.get("item_id", "")))
		"FLAG":
			var flag_id := str(condition.get("flag_id", ""))
			var expected: bool = bool(condition.get("equals", true))
			return state["flags"].has(flag_id) == expected
	return false

func _find_entity(entity_id: String) -> Dictionary:
	for entity: Dictionary in _level.get("entities", []):
		if str(entity.get("id", "")) == entity_id:
			return entity
	return {}
