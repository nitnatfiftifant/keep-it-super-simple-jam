extends RefCounted
class_name LevelDesignValidator

const VALID_STRENGTHS := ["hard", "soft", "contextual"]
const VALID_DIRECTIONALITIES := ["bidirectional", "one_way"]

static func validate(quest_model: Variant, design: Variant) -> Array:
	var issues: Array = []
	if design == null:
		return issues
	if quest_model == null:
		_add(issues, "ERROR", "QUEST_MODEL_MISSING", "Для проверки LevelDesignModel требуется QuestModel.")
		return issues
	if not (design is LevelDesignModel):
		_add(issues, "ERROR", "LEVEL_DESIGN_MODEL_INVALID", "Передан объект, не являющийся LevelDesignModel.")
		return issues

	issues.append_array(design.source_issues.duplicate(true))	
	if design.places.is_empty():
		_add(issues, "ERROR", "LEVEL_DESIGN_PLACES_EMPTY", "LevelDesignModel должен содержать хотя бы один Place.")
	if design.spaces.is_empty():
		_add(issues, "ERROR", "LEVEL_DESIGN_SPACES_EMPTY", "LevelDesignModel должен содержать хотя бы один LevelSpace.")
	if design.level_id.is_empty():
		_add(issues, "ERROR", "LEVEL_DESIGN_LEVEL_ID_MISSING", "В LevelDesignModel не заполнен level_id.")
	elif design.level_id != quest_model.level_id:
		_add(issues, "ERROR", "LEVEL_DESIGN_LEVEL_ID_MISMATCH", "LevelDesignModel '%s' не соответствует QuestModel '%s'." % [design.level_id, quest_model.level_id])

	_validate_global_ids(design, issues)
	_validate_places(design, issues)
	_validate_subplaces(design, issues)
	_validate_spaces(quest_model, design, issues)
	_validate_transitions(quest_model, design, issues)
	_validate_routes(design, issues)
	_validate_sequences(quest_model, design, issues)
	_validate_landmarks(design, issues)
	_validate_anchors(design, issues)
	_validate_event_placements(quest_model, design, issues)
	_validate_constraints(quest_model, design, issues)
	return issues

static func _validate_global_ids(design: LevelDesignModel, issues: Array) -> void:
	var seen: Dictionary = {}
	var collections: Array = [
		design.places,
		design.subplaces,
		design.spaces,
		design.transitions,
		design.routes,
		design.sequences,
		design.landmarks,
		design.anchors,
		design.event_placements,
		design.constraints
	]
	for collection: Dictionary in collections:
		for entry_id: String in collection:
			if seen.has(entry_id):
				_add(issues, "ERROR", "LEVEL_DESIGN_GLOBAL_ID_DUPLICATE", "ID '%s' используется более чем в одной коллекции LevelDesignModel." % entry_id)
			else:
				seen[entry_id] = true

static func _validate_places(design: LevelDesignModel, issues: Array) -> void:
	for place_id: String in design.places:
		var place: Dictionary = design.places[place_id]
		if str(place.get("name", "")).strip_edges().is_empty():
			_add(issues, "ERROR", "PLACE_NAME_MISSING", "У Place %s отсутствует name." % place_id)
		var parent_id := str(place.get("parent_id", ""))
		if not parent_id.is_empty() and not design.places.has(parent_id):
			_add(issues, "ERROR", "PLACE_PARENT_MISSING", "Place %s ссылается на отсутствующий parent_id %s." % [place_id, parent_id])
		elif parent_id == place_id:
			_add(issues, "ERROR", "PLACE_SELF_PARENT", "Place %s не может быть собственным родителем." % place_id)
		if not _is_array_field(place, "function_tags"):
			_add(issues, "ERROR", "PLACE_FUNCTION_TAGS_INVALID", "function_tags у Place %s должен быть массивом." % place_id)

static func _validate_subplaces(design: LevelDesignModel, issues: Array) -> void:
	for subplace_id: String in design.subplaces:
		var subplace: Dictionary = design.subplaces[subplace_id]
		var place_id := str(subplace.get("place_id", ""))
		if not design.places.has(place_id):
			_add(issues, "ERROR", "SUBPLACE_PLACE_MISSING", "Subplace %s ссылается на отсутствующий Place %s." % [subplace_id, place_id])
		if str(subplace.get("role", "")).strip_edges().is_empty():
			_add(issues, "ERROR", "SUBPLACE_ROLE_MISSING", "У Subplace %s отсутствует role." % subplace_id)
		if not _is_array_field(subplace, "affordances"):
			_add(issues, "ERROR", "SUBPLACE_AFFORDANCES_INVALID", "affordances у Subplace %s должен быть массивом." % subplace_id)

static func _validate_spaces(quest_model: Variant, design: LevelDesignModel, issues: Array) -> void:
	for space_id: String in design.spaces:
		var space: Dictionary = design.spaces[space_id]
		if str(space.get("name", "")).strip_edges().is_empty():
			_add(issues, "ERROR", "SPACE_NAME_MISSING", "У LevelSpace %s отсутствует name." % space_id)
		if str(space.get("spatial_role", "")).strip_edges().is_empty():
			_add(issues, "ERROR", "SPACE_ROLE_MISSING", "У LevelSpace %s отсутствует spatial_role." % space_id)
		var quest_location_id := str(space.get("quest_location_id", ""))
		if not quest_location_id.is_empty() and not quest_model.locations.has(quest_location_id):
			_add(issues, "ERROR", "SPACE_QUEST_LOCATION_MISSING", "LevelSpace %s ссылается на отсутствующую Quest Location %s." % [space_id, quest_location_id])
		var place_ids: Variant = space.get("place_ids", [])
		if typeof(place_ids) != TYPE_ARRAY:
			_add(issues, "ERROR", "SPACE_PLACE_IDS_INVALID", "place_ids у LevelSpace %s должен быть массивом." % space_id)
		else:
			for place_value: Variant in place_ids:
				var place_id := str(place_value)
				if not design.places.has(place_id):
					_add(issues, "ERROR", "SPACE_PLACE_MISSING", "LevelSpace %s ссылается на отсутствующий Place %s." % [space_id, place_id])
		var subplace_ids: Variant = space.get("subplace_ids", [])
		if typeof(subplace_ids) != TYPE_ARRAY:
			_add(issues, "ERROR", "SPACE_SUBPLACE_IDS_INVALID", "subplace_ids у LevelSpace %s должен быть массивом." % space_id)
		else:
			for subplace_value: Variant in subplace_ids:
				var subplace_id := str(subplace_value)
				if not design.subplaces.has(subplace_id):
					_add(issues, "ERROR", "SPACE_SUBPLACE_MISSING", "LevelSpace %s ссылается на отсутствующий Subplace %s." % [space_id, subplace_id])
					continue
				var subplace: Dictionary = design.subplaces[subplace_id]
				if typeof(place_ids) == TYPE_ARRAY and not place_ids.has(str(subplace.get("place_id", ""))):
					_add(issues, "ERROR", "SPACE_SUBPLACE_PLACE_MISMATCH", "Subplace %s не принадлежит ни одному Place, назначенному LevelSpace %s." % [subplace_id, space_id])
		if not _is_array_field(space, "affordances"):
			_add(issues, "ERROR", "SPACE_AFFORDANCES_INVALID", "affordances у LevelSpace %s должен быть массивом." % space_id)
		var properties: Variant = space.get("target_properties", {})
		if typeof(properties) != TYPE_DICTIONARY:
			_add(issues, "ERROR", "SPACE_TARGET_PROPERTIES_INVALID", "target_properties у LevelSpace %s должен быть словарём." % space_id)

static func _validate_transitions(quest_model: Variant, design: LevelDesignModel, issues: Array) -> void:
	for transition_id: String in design.transitions:
		var transition: Dictionary = design.transitions[transition_id]
		var from_id := str(transition.get("from_space_id", ""))
		var to_id := str(transition.get("to_space_id", ""))
		if not design.spaces.has(from_id):
			_add(issues, "ERROR", "TRANSITION_FROM_SPACE_MISSING", "Transition %s ссылается на отсутствующий from_space_id %s." % [transition_id, from_id])
		if not design.spaces.has(to_id):
			_add(issues, "ERROR", "TRANSITION_TO_SPACE_MISSING", "Transition %s ссылается на отсутствующий to_space_id %s." % [transition_id, to_id])
		if from_id == to_id and not from_id.is_empty():
			_add(issues, "ERROR", "TRANSITION_SELF_LINK", "Transition %s не может соединять LevelSpace с самим собой." % transition_id)
		if str(transition.get("kind", "")).strip_edges().is_empty():
			_add(issues, "ERROR", "TRANSITION_KIND_MISSING", "У Transition %s отсутствует kind." % transition_id)
		var directionality := str(transition.get("directionality", "bidirectional"))
		if not VALID_DIRECTIONALITIES.has(directionality):
			_add(issues, "ERROR", "TRANSITION_DIRECTIONALITY_INVALID", "Transition %s имеет неизвестную directionality '%s'." % [transition_id, directionality])
		if not _is_array_field(transition, "route_roles"):
			_add(issues, "ERROR", "TRANSITION_ROUTE_ROLES_INVALID", "route_roles у Transition %s должен быть массивом." % transition_id)
		var gate_id := str(transition.get("gate_id", ""))
		if not gate_id.is_empty():
			if not quest_model.entities.has(gate_id):
				_add(issues, "ERROR", "TRANSITION_GATE_MISSING", "Transition %s ссылается на отсутствующую сущность gate %s." % [transition_id, gate_id])
			elif str(quest_model.get_entity(gate_id).get("type", "")) != "gate":
				_add(issues, "ERROR", "TRANSITION_GATE_TYPE_INVALID", "Сущность %s в Transition %s не имеет type=gate." % [gate_id, transition_id])
		if not design.spaces.has(from_id) or not design.spaces.has(to_id):
			continue
		var from_space: Dictionary = design.spaces[from_id]
		var to_space: Dictionary = design.spaces[to_id]
		var from_location := str(from_space.get("quest_location_id", ""))
		var to_location := str(to_space.get("quest_location_id", ""))
		var raw_quest_connection: Variant = transition.get("quest_connection", null)
		if raw_quest_connection != null:
			if typeof(raw_quest_connection) != TYPE_DICTIONARY:
				_add(issues, "ERROR", "TRANSITION_QUEST_CONNECTION_INVALID", "quest_connection у Transition %s должен быть объектом." % transition_id)
			else:
				var quest_connection: Dictionary = raw_quest_connection
				var quest_from := str(quest_connection.get("from_location_id", ""))
				var quest_to := str(quest_connection.get("to_location_id", ""))
				if quest_from != from_location or quest_to != to_location:
					_add(issues, "ERROR", "TRANSITION_QUEST_CONNECTION_ENDPOINT_MISMATCH", "quest_connection у Transition %s не совпадает с Quest Location его LevelSpaces." % transition_id)
				elif quest_model.get_connection(quest_from, quest_to).is_empty():
					_add(issues, "ERROR", "TRANSITION_QUEST_CONNECTION_MISSING", "В QuestModel отсутствует связь %s → %s для Transition %s." % [quest_from, quest_to, transition_id])
				else:
					var source_connection: Dictionary = quest_model.get_connection(quest_from, quest_to)
					var source_gate := str(source_connection.get("gate_id", ""))
					if source_gate != gate_id:
						_add(issues, "ERROR", "TRANSITION_GATE_MISMATCH", "Gate Transition %s ('%s') не совпадает с gate_id QuestModel ('%s')." % [transition_id, gate_id, source_gate])
					if directionality == "bidirectional" and quest_model.get_connection(quest_to, quest_from).is_empty():
						_add(issues, "ERROR", "TRANSITION_REVERSE_QUEST_CONNECTION_MISSING", "Двусторонний Transition %s не имеет обратной связи в QuestModel." % transition_id)
		elif not from_location.is_empty() and not to_location.is_empty() and from_location != to_location:
			_add(issues, "ERROR", "TRANSITION_QUEST_CONNECTION_UNMAPPED", "Transition %s пересекает Quest Locations, но не задаёт quest_connection." % transition_id)

static func _validate_routes(design: LevelDesignModel, issues: Array) -> void:
	for route_id: String in design.routes:
		var route: Dictionary = design.routes[route_id]
		if str(route.get("role", "")).strip_edges().is_empty():
			_add(issues, "ERROR", "ROUTE_ROLE_MISSING", "У Route %s отсутствует role." % route_id)
		var spaces: Variant = route.get("space_ids", [])
		var transitions: Variant = route.get("transition_ids", [])
		if typeof(spaces) != TYPE_ARRAY or spaces.is_empty():
			_add(issues, "ERROR", "ROUTE_SPACES_INVALID", "Route %s должен содержать непустой space_ids." % route_id)
			continue
		if typeof(transitions) != TYPE_ARRAY:
			_add(issues, "ERROR", "ROUTE_TRANSITIONS_INVALID", "transition_ids у Route %s должен быть массивом." % route_id)
			continue
		if transitions.size() != spaces.size() - 1:
			_add(issues, "ERROR", "ROUTE_STEP_COUNT_MISMATCH", "Route %s: количество transitions должно быть на один меньше количества spaces." % route_id)
		for space_value: Variant in spaces:
			if not design.spaces.has(str(space_value)):
				_add(issues, "ERROR", "ROUTE_SPACE_MISSING", "Route %s ссылается на отсутствующий LevelSpace %s." % [route_id, str(space_value)])
		for index in range(transitions.size()):
			var transition_id := str(transitions[index])
			if not design.transitions.has(transition_id):
				_add(issues, "ERROR", "ROUTE_TRANSITION_MISSING", "Route %s ссылается на отсутствующий Transition %s." % [route_id, transition_id])
				continue
			if index + 1 >= spaces.size():
				continue
			var from_id := str(spaces[index])
			var to_id := str(spaces[index + 1])
			if not _transition_connects(design.transitions[transition_id], from_id, to_id):
				_add(issues, "ERROR", "ROUTE_TRANSITION_ENDPOINT_MISMATCH", "Transition %s не соединяет последовательные LevelSpaces %s → %s в Route %s." % [transition_id, from_id, to_id, route_id])

static func _validate_sequences(quest_model: Variant, design: LevelDesignModel, issues: Array) -> void:
	for sequence_id: String in design.sequences:
		var sequence: Dictionary = design.sequences[sequence_id]
		if str(sequence.get("pattern", "")).strip_edges().is_empty():
			_add(issues, "ERROR", "SEQUENCE_PATTERN_MISSING", "У Sequence %s отсутствует pattern." % sequence_id)
		var space_ids: Variant = sequence.get("space_ids", [])
		if typeof(space_ids) != TYPE_ARRAY or space_ids.is_empty():
			_add(issues, "ERROR", "SEQUENCE_SPACES_INVALID", "Sequence %s должна содержать непустой space_ids." % sequence_id)
		else:
			for space_value: Variant in space_ids:
				if not design.spaces.has(str(space_value)):
					_add(issues, "ERROR", "SEQUENCE_SPACE_MISSING", "Sequence %s ссылается на отсутствующий LevelSpace %s." % [sequence_id, str(space_value)])
		var beat_ids: Variant = sequence.get("beat_ids", [])
		if typeof(beat_ids) != TYPE_ARRAY:
			_add(issues, "ERROR", "SEQUENCE_BEAT_IDS_INVALID", "beat_ids у Sequence %s должен быть массивом." % sequence_id)
		else:
			var known_beats: Dictionary = {}
			for beat: Variant in quest_model.beats:
				if typeof(beat) == TYPE_DICTIONARY:
					known_beats[str(beat.get("id", ""))] = true
			for beat_value: Variant in beat_ids:
				if not known_beats.has(str(beat_value)):
					_add(issues, "ERROR", "SEQUENCE_BEAT_MISSING", "Sequence %s ссылается на отсутствующий Beat %s." % [sequence_id, str(beat_value)])

static func _validate_landmarks(design: LevelDesignModel, issues: Array) -> void:
	for landmark_id: String in design.landmarks:
		var landmark: Dictionary = design.landmarks[landmark_id]
		var space_id := str(landmark.get("space_id", ""))
		if not design.spaces.has(space_id):
			_add(issues, "ERROR", "LANDMARK_SPACE_MISSING", "Landmark %s ссылается на отсутствующий LevelSpace %s." % [landmark_id, space_id])
		if str(landmark.get("kind", "")).strip_edges().is_empty():
			_add(issues, "ERROR", "LANDMARK_KIND_MISSING", "У Landmark %s отсутствует kind." % landmark_id)
		var visible_from: Variant = landmark.get("visible_from_space_ids", [])
		if typeof(visible_from) != TYPE_ARRAY:
			_add(issues, "ERROR", "LANDMARK_VISIBILITY_INVALID", "visible_from_space_ids у Landmark %s должен быть массивом." % landmark_id)
		else:
			for target_value: Variant in visible_from:
				if not design.spaces.has(str(target_value)):
					_add(issues, "ERROR", "LANDMARK_VISIBLE_FROM_SPACE_MISSING", "Landmark %s ссылается на отсутствующий обзорный LevelSpace %s." % [landmark_id, str(target_value)])

static func _validate_anchors(design: LevelDesignModel, issues: Array) -> void:
	for anchor_id: String in design.anchors:
		var anchor: Dictionary = design.anchors[anchor_id]
		var subplace_id := str(anchor.get("subplace_id", ""))
		if not design.subplaces.has(subplace_id):
			_add(issues, "ERROR", "ANCHOR_SUBPLACE_MISSING", "Anchor %s ссылается на отсутствующий Subplace %s." % [anchor_id, subplace_id])
		if str(anchor.get("kind", "")).strip_edges().is_empty():
			_add(issues, "ERROR", "ANCHOR_KIND_MISSING", "У Anchor %s отсутствует kind." % anchor_id)
		if not _is_array_field(anchor, "accepted_entity_types"):
			_add(issues, "ERROR", "ANCHOR_ENTITY_TYPES_INVALID", "accepted_entity_types у Anchor %s должен быть массивом." % anchor_id)
		var requirements: Variant = anchor.get("requirements", {})
		if typeof(requirements) != TYPE_DICTIONARY:
			_add(issues, "ERROR", "ANCHOR_REQUIREMENTS_INVALID", "requirements у Anchor %s должен быть словарём." % anchor_id)

static func _validate_event_placements(quest_model: Variant, design: LevelDesignModel, issues: Array) -> void:
	for placement_id: String in design.event_placements:
		var placement: Dictionary = design.event_placements[placement_id]
		var action_id := str(placement.get("action_id", ""))
		var entity_id := str(placement.get("entity_id", ""))
		var space_id := str(placement.get("space_id", ""))
		if action_id.is_empty() and entity_id.is_empty():
			_add(issues, "ERROR", "EVENT_PLACEMENT_TARGET_MISSING", "EventPlacement %s должен ссылаться на action_id и/или entity_id." % placement_id)
		if not action_id.is_empty() and not quest_model.actions.has(action_id):
			_add(issues, "ERROR", "EVENT_PLACEMENT_ACTION_MISSING", "EventPlacement %s ссылается на отсутствующее действие %s." % [placement_id, action_id])
		if not entity_id.is_empty() and not quest_model.entities.has(entity_id):
			_add(issues, "ERROR", "EVENT_PLACEMENT_ENTITY_MISSING", "EventPlacement %s ссылается на отсутствующую сущность %s." % [placement_id, entity_id])
		if not design.spaces.has(space_id):
			_add(issues, "ERROR", "EVENT_PLACEMENT_SPACE_MISSING", "EventPlacement %s ссылается на отсутствующий LevelSpace %s." % [placement_id, space_id])
			continue
		var space: Dictionary = design.spaces[space_id]
		var space_location := str(space.get("quest_location_id", ""))
		if not action_id.is_empty() and quest_model.actions.has(action_id):
			var action: Dictionary = quest_model.get_action(action_id)
			var action_location := str(action.get("location_id", ""))
			if not space_location.is_empty() and not action_location.is_empty() and space_location != action_location:
				_add(issues, "ERROR", "EVENT_PLACEMENT_ACTION_LOCATION_MISMATCH", "Действие %s относится к Quest Location %s, но размещено в LevelSpace %s (%s)." % [action_id, action_location, space_id, space_location])
			if not entity_id.is_empty():
				var target_id := str(action.get("target_id", ""))
				if not target_id.is_empty() and target_id != entity_id:
					_add(issues, "ERROR", "EVENT_PLACEMENT_ACTION_ENTITY_MISMATCH", "Действие %s обращается к %s, но EventPlacement указывает %s." % [action_id, target_id, entity_id])
		if not entity_id.is_empty() and quest_model.entities.has(entity_id):
			var entity: Dictionary = quest_model.get_entity(entity_id)
			var entity_location := str(entity.get("location_id", ""))
			if not space_location.is_empty() and not entity_location.is_empty() and space_location != entity_location:
				_add(issues, "ERROR", "EVENT_PLACEMENT_ENTITY_LOCATION_MISMATCH", "Сущность %s относится к Quest Location %s, но размещена в LevelSpace %s (%s)." % [entity_id, entity_location, space_id, space_location])
		var subplace_id := str(placement.get("subplace_id", ""))
		if not subplace_id.is_empty():
			if not design.subplaces.has(subplace_id):
				_add(issues, "ERROR", "EVENT_PLACEMENT_SUBPLACE_MISSING", "EventPlacement %s ссылается на отсутствующий Subplace %s." % [placement_id, subplace_id])
			else:
				var assigned_subplaces: Variant = space.get("subplace_ids", [])
				if typeof(assigned_subplaces) != TYPE_ARRAY or not assigned_subplaces.has(subplace_id):
					_add(issues, "ERROR", "EVENT_PLACEMENT_SUBPLACE_NOT_IN_SPACE", "Subplace %s не назначен LevelSpace %s." % [subplace_id, space_id])
		var anchor_id := str(placement.get("anchor_id", ""))
		if not anchor_id.is_empty():
			if not design.anchors.has(anchor_id):
				_add(issues, "ERROR", "EVENT_PLACEMENT_ANCHOR_MISSING", "EventPlacement %s ссылается на отсутствующий Anchor %s." % [placement_id, anchor_id])
			else:
				var anchor: Dictionary = design.anchors[anchor_id]
				if not subplace_id.is_empty() and str(anchor.get("subplace_id", "")) != subplace_id:
					_add(issues, "ERROR", "EVENT_PLACEMENT_ANCHOR_SUBPLACE_MISMATCH", "Anchor %s не принадлежит Subplace %s." % [anchor_id, subplace_id])
				if not entity_id.is_empty() and quest_model.entities.has(entity_id):
					var entity_type := str(quest_model.get_entity(entity_id).get("type", ""))
					var accepted_types: Variant = anchor.get("accepted_entity_types", [])
					if typeof(accepted_types) == TYPE_ARRAY and not accepted_types.is_empty() and not accepted_types.has(entity_type):
						_add(issues, "ERROR", "EVENT_PLACEMENT_ANCHOR_TYPE_MISMATCH", "Anchor %s не принимает сущности типа %s (объект %s)." % [anchor_id, entity_type, entity_id])

static func _validate_constraints(quest_model: Variant, design: LevelDesignModel, issues: Array) -> void:
	var known_ids: Dictionary = {}
	for collection: Dictionary in [design.places, design.subplaces, design.spaces, design.transitions, design.routes, design.sequences, design.landmarks, design.anchors, design.event_placements, design.constraints]:
		for entry_id: String in collection:
			known_ids[entry_id] = true
	for location_id: String in quest_model.locations:
		known_ids[location_id] = true
	for entity_id: String in quest_model.entities:
		known_ids[entity_id] = true
	for action_id: String in quest_model.actions:
		known_ids[action_id] = true
	for beat: Variant in quest_model.beats:
		if typeof(beat) == TYPE_DICTIONARY:
			known_ids[str(beat.get("id", ""))] = true
	for constraint_id: String in design.constraints:
		var constraint: Dictionary = design.constraints[constraint_id]
		if str(constraint.get("rule_id", "")).strip_edges().is_empty():
			_add(issues, "ERROR", "DESIGN_CONSTRAINT_RULE_MISSING", "У DesignConstraint %s отсутствует rule_id." % constraint_id)
		var strength := str(constraint.get("strength", "soft"))
		if not VALID_STRENGTHS.has(strength):
			_add(issues, "ERROR", "DESIGN_CONSTRAINT_STRENGTH_INVALID", "DesignConstraint %s имеет неизвестную strength '%s'." % [constraint_id, strength])
		var targets: Variant = constraint.get("target_ids", [])
		if typeof(targets) != TYPE_ARRAY:
			_add(issues, "ERROR", "DESIGN_CONSTRAINT_TARGETS_INVALID", "target_ids у DesignConstraint %s должен быть массивом." % constraint_id)
		else:
			for target_value: Variant in targets:
				if not known_ids.has(str(target_value)):
					_add(issues, "ERROR", "DESIGN_CONSTRAINT_TARGET_MISSING", "DesignConstraint %s ссылается на неизвестный target %s." % [constraint_id, str(target_value)])
		var parameters: Variant = constraint.get("parameters", {})
		if typeof(parameters) != TYPE_DICTIONARY:
			_add(issues, "ERROR", "DESIGN_CONSTRAINT_PARAMETERS_INVALID", "parameters у DesignConstraint %s должен быть словарём." % constraint_id)

static func _transition_connects(transition: Dictionary, from_space_id: String, to_space_id: String) -> bool:
	var from_id := str(transition.get("from_space_id", ""))
	var to_id := str(transition.get("to_space_id", ""))
	if from_id == from_space_id and to_id == to_space_id:
		return true
	return str(transition.get("directionality", "bidirectional")) == "bidirectional" and from_id == to_space_id and to_id == from_space_id

static func _is_array_field(source: Dictionary, field_name: String) -> bool:
	return typeof(source.get(field_name, [])) == TYPE_ARRAY

static func _add(issues: Array, severity: String, code: String, message: String) -> void:
	issues.append({"severity": severity, "code": code, "message": message, "entity_ids": []})
