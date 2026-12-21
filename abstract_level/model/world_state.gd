extends RefCounted
class_name WorldState

var current_location: String = ""
var visited_locations: Dictionary = {}
var known_entities: Dictionary = {}
var inventory: Dictionary = {}
var resources: Dictionary = {}
var flags: Dictionary = {}
var completed_tasks: Dictionary = {}
var completed_actions: Dictionary = {}
var opened_gates: Dictionary = {}
var resolved_threats: Dictionary = {}
var choices: Dictionary = {}
var entity_states: Dictionary = {}
var triggered_events: Dictionary = {}
var event_log: Array = []

static func create_for_level(model: LevelModel) -> WorldState:
	var state := WorldState.new()
	if model.is_spatialized():
		state.enter_location(model.start_location_id, model)
	return state

func has_item(item_id: String, amount: int = 1) -> bool:
	return int(inventory.get(item_id, 0)) >= amount

func add_item(item_id: String, amount: int = 1) -> void:
	if item_id.is_empty() or amount <= 0:
		return
	inventory[item_id] = int(inventory.get(item_id, 0)) + amount

func remove_item(item_id: String, amount: int = 1) -> bool:
	if item_id.is_empty() or amount <= 0 or not has_item(item_id, amount):
		return false
	var remaining := int(inventory.get(item_id, 0)) - amount
	if remaining <= 0:
		inventory.erase(item_id)
	else:
		inventory[item_id] = remaining
	return true

func add_resource(resource_id: String, amount: float) -> void:
	if resource_id.is_empty() or amount <= 0.0:
		return
	resources[resource_id] = float(resources.get(resource_id, 0.0)) + amount

func remove_resource(resource_id: String, amount: float) -> bool:
	if resource_id.is_empty() or amount <= 0.0 or float(resources.get(resource_id, 0.0)) < amount:
		return false
	resources[resource_id] = float(resources.get(resource_id, 0.0)) - amount
	return true

func reveal_entity(entity_id: String) -> void:
	known_entities[entity_id] = true

func is_entity_revealed(entity_id: String) -> bool:
	return bool(known_entities.get(entity_id, false))

func is_gate_open(gate_id: String) -> bool:
	return bool(opened_gates.get(gate_id, false))

func enter_location(location_id: String, model: LevelModel) -> void:
	current_location = location_id
	visited_locations[location_id] = true
	var location: Dictionary = model.get_location(location_id)
	for entity_id: String in location.get("reveals", []):
		reveal_entity(entity_id)
	event_log.append({"type": "ENTER_LOCATION", "location_id": location_id})

func get_active_leads(model: LevelModel) -> Array:
	var result: Array = []
	for entity_id: String in known_entities.keys():
		var entity: Dictionary = model.get_entity(entity_id)
		if entity.is_empty():
			continue
		var entity_type := str(entity.get("type", ""))
		var is_lead := bool(entity.get("is_lead", entity_type in ["gate", "puzzle", "task", "objective"]))
		if not is_lead:
			continue
		if entity_type == "gate" and is_gate_open(entity_id):
			continue
		if completed_tasks.has(entity_id) and bool(completed_tasks[entity_id]):
			continue
		if entity_type == "threat" and resolved_threats.has(entity_id):
			continue
		result.append(entity)
	return result

func to_dictionary() -> Dictionary:
	return {
		"current_location": current_location,
		"visited_locations": visited_locations.duplicate(true),
		"known_entities": known_entities.duplicate(true),
		"inventory": inventory.duplicate(true),
		"resources": resources.duplicate(true),
		"flags": flags.duplicate(true),
		"completed_tasks": completed_tasks.duplicate(true),
		"completed_actions": completed_actions.duplicate(true),
		"opened_gates": opened_gates.duplicate(true),
		"resolved_threats": resolved_threats.duplicate(true),
		"choices": choices.duplicate(true),
		"entity_states": entity_states.duplicate(true),
		"triggered_events": triggered_events.duplicate(true),
		"event_log": event_log.duplicate(true)
	}

func restore(snapshot: Dictionary) -> void:
	current_location = str(snapshot.get("current_location", ""))
	visited_locations = snapshot.get("visited_locations", {}).duplicate(true)
	known_entities = snapshot.get("known_entities", {}).duplicate(true)
	inventory = snapshot.get("inventory", {}).duplicate(true)
	resources = snapshot.get("resources", {}).duplicate(true)
	flags = snapshot.get("flags", {}).duplicate(true)
	completed_tasks = snapshot.get("completed_tasks", {}).duplicate(true)
	completed_actions = snapshot.get("completed_actions", {}).duplicate(true)
	opened_gates = snapshot.get("opened_gates", {}).duplicate(true)
	resolved_threats = snapshot.get("resolved_threats", {}).duplicate(true)
	choices = snapshot.get("choices", {}).duplicate(true)
	entity_states = snapshot.get("entity_states", {}).duplicate(true)
	triggered_events = snapshot.get("triggered_events", {}).duplicate(true)
	event_log = snapshot.get("event_log", []).duplicate(true)
