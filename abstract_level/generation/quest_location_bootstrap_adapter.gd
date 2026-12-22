extends RefCounted
class_name QuestLocationBootstrapAdapter

## Builds a provisional macro-level LevelDesignModel from QuestModel topology.
## This is a bootstrap representation, NOT an authored room plan.
## Each Quest Location becomes one coarse macro-space. Explicit LevelDesignModel
## always takes precedence and should replace this projection for final layouts.

const LevelDesignModelScript = preload(
	"res://abstract_level/model/level_design_model.gd"
)

const BUILDING_PLACE_ID := "bootstrap_building_place"


static func build(quest_model: Variant, options: Dictionary = {}) -> Dictionary:
	var result := {
		"success": false,
		"design": null,
		"issues": [],
		"warnings": [],
		"location_to_space": {}
	}

	if quest_model == null:
		_error(result, "QuestModel отсутствует.")
		return result

	if typeof(quest_model.locations) != TYPE_DICTIONARY:
		_error(result, "QuestModel.locations должен быть Dictionary.")
		return result

	if quest_model.locations.is_empty():
		_error(result, "QuestModel не содержит Quest Locations. Невозможно построить пространственный граф.")
		return result

	var design: LevelDesignModel = LevelDesignModelScript.new()
	design.schema_version = LevelDesignModelScript.SUPPORTED_SCHEMA_VERSION
	design.level_id = str(quest_model.level_id)
	design.display_name = str(quest_model.display_name)

	# One shared architectural context. Quest Locations remain logical IDs;
	# the generated LevelSpaces are explicitly marked as coarse macro-zones.
	design.places[BUILDING_PLACE_ID] = {
		"id": BUILDING_PLACE_ID,
		"name": str(quest_model.display_name).strip_edges(),
		"function_tags": ["building", "quest_topology_bootstrap"],
		"context_tags": ["provisional", "macro_layout"]
	}

	var location_ids: Array = quest_model.locations.keys()
	location_ids.sort()

	for raw_location_id: Variant in location_ids:
		var location_id := str(raw_location_id)
		var raw_location: Variant = quest_model.locations[location_id]

		if typeof(raw_location) != TYPE_DICTIONARY:
			_error(result, "Quest Location %s должна быть Dictionary." % location_id)
			continue

		var location: Dictionary = raw_location
		var space_id := _space_id(location_id)
		var location_name := str(
			location.get("name", location_id)
		).strip_edges()

		if location_name.is_empty():
			location_name = location_id

		var role := _infer_spatial_role(location_id, location_name)

		design.spaces[space_id] = {
			"id": space_id,
			"name": location_name,
			"spatial_role": role,
			"quest_location_id": location_id,
			"place_ids": [BUILDING_PLACE_ID],
			"subplace_ids": [],
			"affordances": [],
			"target_properties": {
				"bootstrap": {
					"source": "quest_location",
					"resolution": "macro_space",
					"provisional": true
				}
			}
		}

		result.location_to_space[location_id] = space_id

	if not result.issues.is_empty():
		return result

	# Collect directed links first. Reverse links are collapsed into one
	# bidirectional Transition only when their gate IDs agree.
	var directed_edges: Dictionary = {}

	for raw_from_id: Variant in location_ids:
		var from_location_id := str(raw_from_id)
		var location: Dictionary = quest_model.locations[from_location_id]
		var raw_connections: Variant = location.get("connections", [])

		if typeof(raw_connections) != TYPE_ARRAY:
			_error(result, "connections Quest Location %s должен быть Array." % from_location_id)
			continue

		for raw_connection: Variant in raw_connections:
			var connection: Dictionary = {}

			if typeof(raw_connection) == TYPE_STRING:
				connection = {"to": str(raw_connection)}
			elif typeof(raw_connection) == TYPE_DICTIONARY:
				connection = raw_connection
			else:
				_error(result, "Quest Location %s содержит некорректную связь." % from_location_id)
				continue

			var to_location_id := str(connection.get("to", ""))

			if to_location_id.is_empty() or not quest_model.locations.has(to_location_id):
				_error(result, "Связь %s -> %s указывает на неизвестную Quest Location." % [from_location_id, to_location_id])
				continue

			if from_location_id == to_location_id:
				_error(result, "Самосвязь Quest Location %s не может быть преобразована в Transition." % from_location_id)
				continue

			var key := _edge_key(from_location_id, to_location_id)
			var edge := {
				"from_location_id": from_location_id,
				"to_location_id": to_location_id,
				"gate_id": str(connection.get("gate_id", "")),
				"segment_id": str(connection.get("segment_id", ""))
			}

			# Duplicate directed links are collapsed. Prefer the one carrying
			# a gate reference because it carries a stronger physical constraint.
			if not directed_edges.has(key):
				directed_edges[key] = edge
			elif (
				str(directed_edges[key].get("gate_id", "")).is_empty()
				and not str(edge.gate_id).is_empty()
			):
				directed_edges[key] = edge

	if not result.issues.is_empty():
		return result

	var edge_keys: Array = directed_edges.keys()
	edge_keys.sort()

	var consumed: Dictionary = {}

	for raw_key: Variant in edge_keys:
		var key := str(raw_key)

		if consumed.has(key):
			continue

		var edge: Dictionary = directed_edges[key]
		var from_location_id := str(edge.from_location_id)
		var to_location_id := str(edge.to_location_id)
		var reverse_key := _edge_key(to_location_id, from_location_id)
		var reverse_edge: Dictionary = directed_edges.get(reverse_key, {})

		# Keep the transition oriented like the original Quest connection
		# that actually declares the gate.
		# This matters because gate validation checks quest_connection
		# against the directed QuestModel connection.
		var gate_id := str(edge.get("gate_id", ""))
		var edge_gate_id := str(edge.get("gate_id", ""))
		var reverse_gate_id := str(reverse_edge.get("gate_id", ""))

		if edge_gate_id.is_empty() and not reverse_gate_id.is_empty():
			var previous_edge: Dictionary = edge
			edge = reverse_edge
			reverse_edge = previous_edge

			var previous_from := from_location_id
			from_location_id = to_location_id
			to_location_id = previous_from

			key = _edge_key(from_location_id, to_location_id)
			reverse_key = _edge_key(to_location_id, from_location_id)


		# Physical topology is bidirectional whenever the reverse link exists.
		# Gate metadata may be declared on only one side of the Quest connection.
		# It still describes the same physical doorway and must not create
		# a second Transition.
		var bidirectional := not reverse_edge.is_empty()

		if gate_id.is_empty():
			gate_id = reverse_gate_id

		var transition_id := _transition_id(
			from_location_id,
			to_location_id,
			gate_id
		)

		var from_space_id := str(result.location_to_space[from_location_id])
		var to_space_id := str(result.location_to_space[to_location_id])

		var segment_id := str(edge.get("segment_id", ""))

		if segment_id.is_empty() and not reverse_edge.is_empty():
			segment_id = str(reverse_edge.get("segment_id", ""))

		var route_roles: Array = []

		if not segment_id.is_empty():
			route_roles.append(segment_id)

		var transition := {
			"id": transition_id,
			"from_space_id": from_space_id,
			"to_space_id": to_space_id,

			# Обратная связь существует в QuestModel?
			"directionality": (
				"bidirectional" if bidirectional else "one_way"
			),

			# Bootstrap не знает реальную архитектуру перехода.
			# Используем коридор-соединитель как временную геометрию.
			"kind": "corridor",
			"route_roles": route_roles,

			"quest_connection": {
				"from_location_id": from_location_id,
				"to_location_id": to_location_id
			},

			# SpatialDemand читает spatial_demand непосредственно
			# из Transition, а не из target_properties.
			"spatial_demand": {
				"geometry_mode": "connector",
				"min_width_m": 1.2,
				"preferred_width_m": 2.0,
				"min_clear_height_m": 2.4,
				"min_connector_length_m": 2.0,
				"preferred_connector_length_m": 3.0
			}
		}

		if not gate_id.is_empty():
			transition["gate_id"] = gate_id

		design.transitions[transition_id] = transition
		consumed[key] = true

		if bidirectional:
			consumed[reverse_key] = true

	# The Quest graph has no elevation data. Do not invent floors or stairs.
	# This preview uses shared-wall portals because Quest connections do not
	# provide corridor lengths, bends, or independent connector geometry.
	# An authored LevelDesign layer can replace this with real connectors.
	design.source_issues.append({
		"severity": "WARNING",
		"code": "QUEST_TOPOLOGY_MACRO_BOOTSTRAP",
		"message": "LevelDesignModel временно выведен из QuestModel: одна макро-зона на Quest Location. Горизонтальные связи представлены отдельными connector-переходами. Это топологический preview, а не реконструкция реальных коридоров или архитектурного плана. В исходном QuestModel нет данных о планировке, этажах, высотах и внутренних делениях пространств."
	})

	if design.transitions.is_empty():
		_error(result, "Quest Locations не содержат соединений. Невозможно построить связный blockout.")
		return result

	result.design = design
	result.success = true
	return result


static func _space_id(location_id: String) -> String:
	return "macro_space_%s" % location_id


static func _edge_key(from_id: String, to_id: String) -> String:
	return "%s->%s" % [from_id, to_id]


static func _transition_id(from_id: String, to_id: String, gate_id: String) -> String:
	var suffix := ""
	if not gate_id.is_empty():
		suffix = "_%s" % gate_id
	return "transition_%s_to_%s%s" % [from_id, to_id, suffix]


static func _infer_spatial_role(location_id: String, location_name: String) -> String:
	var token := (location_id + " " + location_name).to_lower()

	if (
		token.contains("main_hall")
		or token.contains("main hall")
		or token.contains("atrium")
		or token.contains("lobby")
	):
		return "main_hall"

	if token.contains("corridor") or token.contains("passage"):
		return "corridor"

	if token.contains("stair") or token.contains("лестниц"):
		return "stairwell"

	if token.contains("office") or token.contains("офис"):
		return "office"

	if token.contains("library") or token.contains("библиот"):
		return "library"

	if token.contains("storage") or token.contains("кладов"):
		return "storage"

	if token.contains("medallion") or token.contains("медальон"):
		return "objective"

	if token.contains("underground") or token.contains("basement") or token.contains("подзем"):
		return "objective"

	if token.contains("darkroom") or token.contains("тёмн") or token.contains("темн"):
		return "support_room"

	return "generic_room"


static func _error(result: Dictionary, message: String) -> void:
	result.issues.append(message)
