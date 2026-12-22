extends RefCounted
class_name LevelDesignConsoleReport

const LayoutValidator = preload("res://gameplay/level_design_layout_validator.gd")

static func print_report(quest_model: Variant, design: LevelDesignModel, layout: Dictionary) -> void:
	var lines: Array[String] = []
	var issues: Array = []
	_append(lines, "=".repeat(88))
	_append(lines, "LEVEL DESIGN STRUCTURE REPORT")
	_append(lines, "Level: %s (%s)" % [str(design.display_name), str(design.level_id)])
	_append(lines, "Schema: %d" % design.schema_version)
	_append(lines, "=".repeat(88))

	_append(lines, "\n[PLAYER SPAWN]")
	var spawn: Variant = layout.get("player_spawn", null)
	_append(lines, "  Start space: %s" % str(layout.get("start_space_id", "<missing>")))
	_append(lines, "  Quest location: %s" % str(quest_model.start_location_id))
	_append(lines, "  Position: %s" % _format_vector(spawn))

	_append(lines, "\n[PLACES / SUBPLACES / LEVEL SPACES]")
	var place_ids: Array = design.places.keys()
	place_ids.sort()
	for place_id: String in place_ids:
		var place: Dictionary = design.places[place_id]
		_append(lines, "PLACE %s | %s" % [place_id, str(place.get("name", ""))])
		var subplace_ids: Array[String] = []
		for subplace_id: String in design.subplaces:
			if str(design.subplaces[subplace_id].get("place_id", "")) == place_id:
				subplace_ids.append(subplace_id)
		subplace_ids.sort()
		for subplace_id: String in subplace_ids:
			var subplace: Dictionary = design.subplaces[subplace_id]
			_append(lines, "  SUBPLACE %s | role=%s" % [subplace_id, str(subplace.get("role", ""))])
			var linked_spaces: Array[String] = []
			for space_id: String in design.spaces:
				var space: Dictionary = design.spaces[space_id]
				if subplace_id in space.get("subplace_ids", []):
					linked_spaces.append(space_id)
			linked_spaces.sort()
			for space_id: String in linked_spaces:
				_append(lines, "    SPACE %s" % space_id)
				_append_space_details(lines, design, layout, space_id, "      ")

	_append(lines, "\n[ALL LEVEL SPACES]")
	var space_ids: Array = design.spaces.keys()
	space_ids.sort()
	for space_id: String in space_ids:
		var space: Dictionary = design.spaces[space_id]
		var geometry := _find_layout_space(layout, space_id)
		_append(lines, "  %s | %s" % [space_id, str(space.get("name", ""))])
		_append(lines, "    Quest location: %s" % str(space.get("quest_location_id", "")))
		_append(lines, "    Place IDs: %s" % _join_values(space.get("place_ids", [])))
		_append(lines, "    Subplace IDs: %s" % _join_values(space.get("subplace_ids", [])))
		_append(lines, "    Spatial role: %s" % str(space.get("spatial_role", "")))
		_append(lines, "    Affordances: %s" % _join_values(space.get("affordances", [])))
		_append(lines, "    Center: %s | Size X/Z: %s" % [_format_vector(geometry.get("center", null)), _format_vector(geometry.get("size", null))])
		_append(lines, "    Target properties: %s" % _format_dictionary(space.get("target_properties", {})))

	_append(lines, "\n[TRANSITIONS]")
	var transition_ids: Array = design.transitions.keys()
	transition_ids.sort()
	for transition_id: String in transition_ids:
		var transition: Dictionary = design.transitions[transition_id]
		var physical := _find_layout_transition(layout, transition_id)
		_append(lines, "  %s | %s" % [transition_id, str(transition.get("kind", "transition"))])
		_append(lines, "    From: %s -> To: %s" % [str(transition.get("from_space_id", "")), str(transition.get("to_space_id", ""))])
		_append(lines, "    Directionality: %s | Route roles: %s" % [str(transition.get("directionality", "")), _join_values(transition.get("route_roles", []))])
		_append(lines, "    Gate: %s" % str(transition.get("gate_id", "none")))
		_append(lines, "    Quest connection: %s" % _format_dictionary(transition.get("quest_connection", {})))
		if not physical.is_empty():
			_append(lines, "    From port: %s offset=%.2f | To port: %s offset=%.2f" % [str(physical.get("from_side", "")), float(physical.get("from_offset", 0.0)), str(physical.get("to_side", "")), float(physical.get("to_offset", 0.0))])
			_append(lines, "    Opening: %.2f x %.2f m" % [float(physical.get("width", 0.0)), float(physical.get("height", 0.0))])
			var from_port := _port_position(
				layout,
				str(transition.get("from_space_id", "")),
				str(physical.get("from_side", "")),
				float(physical.get("from_offset", 0.0))
			)
			var to_port := _port_position(
				layout,
				str(transition.get("to_space_id", "")),
				str(physical.get("to_side", "")),
				float(physical.get("to_offset", 0.0))
			)
			_append(
				lines,
				"    World ports: %s -> %s" % [
					_format_vector([from_port.x, from_port.y, from_port.z]),
					_format_vector([to_port.x, to_port.y, to_port.z])
				]
			)
		else:
			_append(lines, "    Physical layout: MISSING")

	_append(lines, "\n[ANCHORS]")
	var anchor_ids: Array = design.anchors.keys()
	anchor_ids.sort()
	for anchor_id: String in anchor_ids:
		var anchor: Dictionary = design.anchors[anchor_id]
		_append(lines, "  %s | kind=%s | subplace=%s" % [anchor_id, str(anchor.get("kind", "")), str(anchor.get("subplace_id", ""))])
		_append(lines, "    Accepted entity types: %s" % _join_values(anchor.get("accepted_entity_types", [])))
		_append(lines, "    Requirements: %s" % _format_dictionary(anchor.get("requirements", {})))
		var anchor_layout: Dictionary = layout.get("anchor_positions", {}).get(anchor_id, {})
		if not anchor_layout.is_empty():
			_append(lines, "    Position: %s | Display size: %s | Y rotation: %.1f deg" % [_format_vector(anchor_layout.get("position", null)), _format_vector(anchor_layout.get("display_size", null)), float(anchor_layout.get("rotation_y_degrees", 0.0))])
		else:
			_append(lines, "    Physical position: MISSING")

	_append(lines, "\n[EVENT / OBJECT PLACEMENTS]")
	var placement_ids: Array = design.event_placements.keys()
	placement_ids.sort()
	for placement_id: String in placement_ids:
		var placement: Dictionary = design.event_placements[placement_id]
		var entity_id := str(placement.get("entity_id", ""))
		var entity: Dictionary = quest_model.get_entity(entity_id) if quest_model.entities.has(entity_id) else {}
		var anchor_id := str(placement.get("anchor_id", ""))
		var anchor_layout: Dictionary = layout.get("anchor_positions", {}).get(anchor_id, {})
		_append(lines, "  %s | entity=%s | action=%s" % [placement_id, entity_id, str(placement.get("action_id", ""))])
		_append(lines, "    Entity: %s | type=%s" % [str(entity.get("name", "<unknown>")), str(entity.get("type", ""))])
		_append(lines, "    Space: %s | Subplace: %s | Anchor: %s" % [str(placement.get("space_id", "")), str(placement.get("subplace_id", "")), anchor_id])
		if not anchor_layout.is_empty():
			_append(lines, "    World position: %s | Rotation Y: %.1f deg" % [_format_vector(anchor_layout.get("position", null)), float(anchor_layout.get("rotation_y_degrees", 0.0))])
		else:
			_append(lines, "    World position: MISSING")

	_append(lines, "\n[LANDMARKS]")
	var landmark_ids: Array = design.landmarks.keys()
	landmark_ids.sort()
	for landmark_id: String in landmark_ids:
		var landmark: Dictionary = design.landmarks[landmark_id]
		var position: Variant = layout.get("landmark_positions", {}).get(landmark_id, null)
		_append(lines, "  %s | kind=%s | space=%s" % [landmark_id, str(landmark.get("kind", "")), str(landmark.get("space_id", ""))])
		_append(lines, "    Position: %s | Visible from: %s" % [_format_vector(position), _join_values(landmark.get("visible_from_space_ids", []))])

	_append(lines, "\n[ROUTES]")
	var route_ids: Array = design.routes.keys()
	route_ids.sort()
	for route_id: String in route_ids:
		var route: Dictionary = design.routes[route_id]
		_append(lines, "  %s | role=%s" % [route_id, str(route.get("role", ""))])
		_append(lines, "    Spaces: %s" % _join_values(route.get("space_ids", []), " -> "))
		_append(lines, "    Transitions: %s" % _join_values(route.get("transition_ids", []), " -> "))

	_append(lines, "\n[SEQUENCES]")
	var sequence_ids: Array = design.sequences.keys()
	sequence_ids.sort()
	for sequence_id: String in sequence_ids:
		var sequence: Dictionary = design.sequences[sequence_id]
		_append(lines, "  %s | pattern=%s" % [sequence_id, str(sequence.get("pattern", ""))])
		_append(lines, "    Purpose: %s" % str(sequence.get("purpose", "")))
		_append(lines, "    Spaces: %s | Beats: %s" % [_join_values(sequence.get("space_ids", []), " -> "), _join_values(sequence.get("beat_ids", []))])

	_append(lines, "\n[DESIGN CONSTRAINTS]")
	var constraint_ids: Array = design.constraints.keys()
	constraint_ids.sort()
	for constraint_id: String in constraint_ids:
		var constraint: Dictionary = design.constraints[constraint_id]
		_append(lines, "  %s | rule=%s | strength=%s" % [constraint_id, str(constraint.get("rule_id", "")), str(constraint.get("strength", ""))])
		_append(lines, "    Targets: %s | Parameters: %s" % [_join_values(constraint.get("target_ids", [])), _format_dictionary(constraint.get("parameters", {}))])

	issues.append_array(quest_model.validate_level_design())
	issues.append_array(LayoutValidator.validate(design, layout, str(quest_model.start_location_id)))
	issues.append_array(design.source_issues)
	_append(lines, "\n[DIAGNOSTICS]")
	if issues.is_empty():
		_append(lines, "  No diagnostics.")
	else:
		for issue: Variant in issues:
			if typeof(issue) != TYPE_DICTIONARY:
				continue
			_append(lines, "  %s [%s] %s" % [str(issue.get("severity", "INFO")), str(issue.get("code", "UNKNOWN")), str(issue.get("message", ""))])
	_append(lines, "\nCounts: places=%d subplaces=%d spaces=%d transitions=%d routes=%d anchors=%d placements=%d landmarks=%d" % [design.places.size(), design.subplaces.size(), design.spaces.size(), design.transitions.size(), design.routes.size(), design.anchors.size(), design.event_placements.size(), design.landmarks.size()])
	_append(lines, "=".repeat(88))
	print("\n".join(lines))

static func _append(lines: Array[String], value: String) -> void:
	lines.append(value)

static func _append_space_details(lines: Array[String], design: LevelDesignModel, layout: Dictionary, space_id: String, indent: String) -> void:
	var space: Dictionary = design.spaces[space_id]
	var geometry := _find_layout_space(layout, space_id)
	_append(lines, "%sQuest location: %s" % [indent, str(space.get("quest_location_id", ""))])
	_append(lines, "%sRole: %s" % [indent, str(space.get("spatial_role", ""))])
	_append(lines, "%sCenter: %s | Size: %s" % [indent, _format_vector(geometry.get("center", null)), _format_vector(geometry.get("size", null))])

static func _find_layout_space(layout: Dictionary, space_id: String) -> Dictionary:
	for raw: Variant in layout.get("spaces", []):
		if typeof(raw) == TYPE_DICTIONARY and str(raw.get("space_id", "")) == space_id:
			return raw
	return {}

static func _find_layout_transition(layout: Dictionary, transition_id: String) -> Dictionary:
	for raw: Variant in layout.get("transitions", []):
		if typeof(raw) == TYPE_DICTIONARY and str(raw.get("transition_id", "")) == transition_id:
			return raw
	return {}

static func _port_position(layout: Dictionary, space_id: String, side: String, offset: float) -> Vector3:
	var space := _find_layout_space(layout, space_id)
	if space.is_empty():
		return Vector3.ZERO
	var center := _to_vector3(space.get("center", []))
	var size := _to_vector2(space.get("size", []))
	match side:
		"north": return center + Vector3(offset, 0.0, -size.y * 0.5)
		"south": return center + Vector3(offset, 0.0, size.y * 0.5)
		"east": return center + Vector3(size.x * 0.5, 0.0, offset)
		"west": return center + Vector3(-size.x * 0.5, 0.0, offset)
	return center

static func _to_vector3(value: Variant) -> Vector3:
	if typeof(value) != TYPE_ARRAY or value.size() != 3:
		return Vector3.ZERO
	return Vector3(float(value[0]), float(value[1]), float(value[2]))

static func _to_vector2(value: Variant) -> Vector2:
	if typeof(value) != TYPE_ARRAY or value.size() != 2:
		return Vector2.ZERO
	return Vector2(float(value[0]), float(value[1]))

static func _format_vector(value: Variant) -> String:
	if typeof(value) != TYPE_ARRAY:
		return "<missing>"
	var parts: Array[String] = []
	for component: Variant in value:
		parts.append("%.2f" % float(component))
	return "(" + ", ".join(parts) + ")"

static func _join_values(value: Variant, separator: String = ", ") -> String:
	if typeof(value) != TYPE_ARRAY:
		return ""
	var parts: Array[String] = []
	for item: Variant in value:
		parts.append(str(item))
	return separator.join(parts)

static func _format_dictionary(value: Variant) -> String:
	if typeof(value) != TYPE_DICTIONARY or value.is_empty():
		return "{}"
	var keys: Array = value.keys()
	keys.sort()
	var parts: Array[String] = []
	for key: Variant in keys:
		parts.append("%s=%s" % [str(key), str(value[key])])
	return "{" + ", ".join(parts) + "}"
