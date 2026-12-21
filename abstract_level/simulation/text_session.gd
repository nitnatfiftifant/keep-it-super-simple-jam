extends RefCounted
class_name TextSession

var model: LevelModel
var state: WorldState

func _init(level_model: LevelModel) -> void:
	model = level_model
	state = WorldState.create_for_level(model)

func execute_command(line: String) -> Dictionary:
	var tokens := line.strip_edges().split(" ", false)
	if tokens.is_empty():
		return _result(false, "Enter a command. Type help for available commands.")

	match str(tokens[0]).to_lower():
		"help":
			return _result(true, "Commands: look, inspect <id>, move <location>, take <item>, use <item> on <target>, solve <puzzle> <option>, act <action_id>, leads, inventory, state.")
		"look":
			return _look()
		"inspect":
			if tokens.size() < 2:
				return _result(false, "Usage: inspect <entity_id>")
			return _inspect(str(tokens[1]))
		"move":
			if tokens.size() < 2:
				return _result(false, "Usage: move <location_id>")
			return _move(str(tokens[1]))
		"take":
			if tokens.size() < 2:
				return _result(false, "Usage: take <item_id>")
			return _execute_matching_action("take", str(tokens[1]), "", "")
		"use":
			if tokens.size() < 4 or str(tokens[2]).to_lower() != "on":
				return _result(false, "Usage: use <item_id> on <target_id>")
			return _execute_matching_action("use", str(tokens[3]), str(tokens[1]), "")
		"solve":
			if tokens.size() < 3:
				return _result(false, "Usage: solve <puzzle_id> <option>")
			return _execute_matching_action("solve", str(tokens[1]), "", str(tokens[2]))
		"act":
			if tokens.size() < 2:
				return _result(false, "Usage: act <action_id>")
			return _execute_action(str(tokens[1]), {})
		"leads":
			return _leads()
		"inventory":
			return _result(true, "Inventory: %s | Resources: %s" % [str(state.inventory), str(state.resources)])
		"state":
			return _result(true, "Location: %s | Flags: %s | Known: %s | Open gates: %s | Completed tasks: %s" % [state.current_location, str(state.flags), str(state.known_entities.keys()), str(state.opened_gates.keys()), str(state.completed_tasks.keys())])
		_:
			return _result(false, "Unknown command. Type help.")

func _look() -> Dictionary:
	if not model.is_spatialized():
		var available: Array[String] = []
		for entity: Dictionary in model.entities.values():
			if bool(entity.get("globally_inspectable", false)) and not state.is_entity_revealed(str(entity.get("id", ""))):
				available.append("%s (%s)" % [str(entity.get("name", entity.get("id", "?"))), str(entity.get("id", "?"))])
		return _result(true, "Mission-only model. Known: %s | Inspectable: %s" % [str(state.known_entities.keys()), str(available)])
	var location: Dictionary = model.get_location(state.current_location)
	var visible_names: Array[String] = []
	var unexamined_names: Array[String] = []
	for entity: Dictionary in model.get_entities_at(state.current_location):
		var entity_id := str(entity.get("id", ""))
		var entity_name := "%s (%s)" % [str(entity.get("name", entity_id)), entity_id]
		if state.is_entity_revealed(entity_id):
			visible_names.append(entity_name)
		elif bool(entity.get("visible", true)):
			unexamined_names.append(entity_name)
	var exits: Array[String] = []
	for raw_connection: Variant in location.get("connections", []):
		var connection: Dictionary = {}
		if typeof(raw_connection) == TYPE_STRING:
			connection = {"to": str(raw_connection)}
		elif typeof(raw_connection) == TYPE_DICTIONARY:
			connection = raw_connection
		var destination := str(connection.get("to", ""))
		var gate_id := str(connection.get("gate_id", ""))
		if not gate_id.is_empty() and not state.is_gate_open(gate_id):
			exits.append("%s (locked by %s)" % [destination, gate_id])
		else:
			exits.append(destination)
	return _result(true, "%s | Known: %s | Noticeable: %s | Exits: %s" % [str(location.get("name", state.current_location)), str(visible_names), str(unexamined_names), str(exits)])

func _inspect(entity_id: String) -> Dictionary:
	var entity := model.get_entity(entity_id)
	if entity.is_empty():
		return _result(false, "Unknown entity: %s." % entity_id)
	var entity_location := str(entity.get("location_id", ""))
	var globally_inspectable := bool(entity.get("globally_inspectable", false))
	if entity_location.is_empty() and not globally_inspectable:
		return _result(false, "There is no discovery source for %s in the current context." % entity_id)
	if not entity_location.is_empty() and model.is_spatialized() and entity_location != state.current_location:
		return _result(false, "You cannot inspect %s from the current location." % entity_id)
	if not bool(entity.get("visible", true)) and not globally_inspectable:
		return _result(false, "%s is not currently noticeable." % entity_id)
	state.reveal_entity(entity_id)
	for revealed_id: String in entity.get("reveals", []):
		state.reveal_entity(revealed_id)
	state.event_log.append({"type": "ENTITY_INSPECTED", "entity_id": entity_id})
	return _result(true, "Discovered: %s." % str(entity.get("name", entity_id)))

func _move(target_location: String) -> Dictionary:
	if not model.is_spatialized():
		return _result(false, "This mission-only model has no spatial layer.")
	var connection := model.get_connection(state.current_location, target_location)
	if connection.is_empty():
		return _result(false, "No abstract connection from %s to %s." % [state.current_location, target_location])
	var gate_id := str(connection.get("gate_id", ""))
	if not gate_id.is_empty() and not state.is_gate_open(gate_id):
		return _result(false, "Connection is blocked by %s." % gate_id)
	state.enter_location(target_location, model)
	return _result(true, "Moved to %s." % str(model.get_location(target_location).get("name", target_location)))

func _execute_matching_action(verb: String, target_id: String, item_id: String, option: String) -> Dictionary:
	var found_match := false
	var last_failure := "No %s action is defined for target %s." % [verb, target_id]
	for action: Dictionary in model.actions.values():
		if str(action.get("verb", "")) != verb:
			continue
		if str(action.get("target_id", "")) != target_id:
			continue
		if verb == "use" and str(action.get("item_id", "")) != item_id:
			continue
		found_match = true
		var context: Dictionary = {}
		if not option.is_empty():
			context["option"] = option
		var result := _execute_action(str(action.get("id", "")), context)
		if bool(result.get("ok", false)):
			return result
		last_failure = str(result.get("message", last_failure))
	if found_match:
		return _result(false, last_failure)
	return _result(false, "No %s action is defined for target %s." % [verb, target_id])

func _execute_action(action_id: String, context: Dictionary) -> Dictionary:
	var result := ActionExecutor.execute(action_id, model, state, context)
	return _result(bool(result.get("ok", false)), str(result.get("message", "Action failed.")))

func _leads() -> Dictionary:
	var descriptions: Array[String] = []
	for entity: Dictionary in state.get_active_leads(model):
		descriptions.append(str(entity.get("name", entity.get("id", "Unknown lead"))))
	if descriptions.is_empty():
		return _result(true, "No active leads.")
	return _result(true, "Active leads (%d): %s" % [descriptions.size(), ", ".join(PackedStringArray(descriptions))])

func _result(ok: bool, message: String) -> Dictionary:
	return {"ok": ok, "message": message}
