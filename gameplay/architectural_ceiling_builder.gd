
extends RefCounted
class_name ArchitecturalCeilingBuilder

const CEILING_THICKNESS := 0.12
const CEILING_COLOR := Color(0.27, 0.30, 0.32, 0.38)
const EPSILON := 0.01


static func build(
	root: Node3D,
	design: LevelDesignModel,
	layout: Dictionary
) -> Dictionary:
	var stats := {
		"room_panels": 0,
		"connector_panels": 0,
		"cutouts": 0
	}

	var default_wall_height := float(
		layout.get("wall_height", 3.2)
	)

	var wall_thickness := float(
		layout.get("wall_thickness", 0.22)
	)

	var wall_height_by_space: Dictionary = layout.get(
		"wall_height_by_space",
		{}
	)

	var spaces_by_id: Dictionary = {}

	for raw_space: Variant in layout.get("spaces", []):
		if typeof(raw_space) != TYPE_DICTIONARY:
			continue

		var space: Dictionary = raw_space
		var sid := str(space.get("space_id", ""))

		if not sid.is_empty():
			spaces_by_id[sid] = space

	# ---------------------------------------------------------
	# Determine lower spaces for vertical transitions.
	# ---------------------------------------------------------

	var lower_space_by_upper: Dictionary = {}

	for raw_vertical: Variant in layout.get(
		"vertical_transitions",
		[]
	):
		if typeof(raw_vertical) != TYPE_DICTIONARY:
			continue

		var vertical: Dictionary = raw_vertical
		var tid := str(vertical.get("transition_id", ""))

		var transition: Dictionary = design.transitions.get(
			tid,
			{}
		)

		if transition.is_empty():
			continue

		var from_id := str(
			transition.get("from_space_id", "")
		)
		var to_id := str(
			transition.get("to_space_id", "")
		)

		if not spaces_by_id.has(from_id):
			continue

		if not spaces_by_id.has(to_id):
			continue

		var from_space: Dictionary = spaces_by_id[from_id]
		var to_space: Dictionary = spaces_by_id[to_id]

		var from_center: Array = from_space.get("center", [])
		var to_center: Array = to_space.get("center", [])

		if from_center.size() != 3 or to_center.size() != 3:
			continue

		var from_y := float(from_center[1])
		var to_y := float(to_center[1])

		var lower_id := from_id if from_y < to_y else to_id
		var upper_id := to_id if from_y < to_y else from_id

		lower_space_by_upper[upper_id] = lower_id

	# ---------------------------------------------------------
	# Collect ceiling openings.
	# ---------------------------------------------------------

	var openings_by_space: Dictionary = {}

	# Explicit ceiling openings, if provided by another system.
	for raw: Variant in layout.get("ceiling_openings", []):
		if typeof(raw) != TYPE_DICTIONARY:
			continue

		var opening: Dictionary = raw
		var sid := str(opening.get("space_id", ""))

		if sid.is_empty():
			continue

		_add_opening(
			openings_by_space,
			sid,
			opening
		)

	# Floor openings are also ceiling openings for the room below.
	# This includes stairwells and the main hall atrium.
	for raw: Variant in layout.get("floor_openings", []):
		if typeof(raw) != TYPE_DICTIONARY:
			continue

		var opening: Dictionary = raw
		var upper_id := str(opening.get("space_id", ""))

		if not lower_space_by_upper.has(upper_id):
			continue

		var lower_id := str(
			lower_space_by_upper[upper_id]
		)

		_add_opening(
			openings_by_space,
			lower_id,
			opening
		)

	# ---------------------------------------------------------
	# ROOM CEILINGS
	# ---------------------------------------------------------

	for raw_space: Variant in layout.get("spaces", []):
		if typeof(raw_space) != TYPE_DICTIONARY:
			continue

		var space: Dictionary = raw_space
		var space_id := str(space.get("space_id", ""))

		var center_data: Array = space.get("center", [])
		var size_data: Array = space.get("size", [])

		if center_data.size() != 3 or size_data.size() != 2:
			continue

		var center := Vector3(
			float(center_data[0]),
			float(center_data[1]),
			float(center_data[2])
		)

		var size := Vector2(
			float(size_data[0]),
			float(size_data[1])
		)

		# center.y is the floor elevation, not the room midpoint.
		# Use the actual per-room wall height from the Composer.
		var wall_height := float(
			wall_height_by_space.get(
				space_id,
				default_wall_height
			)
		)

		var ceiling_y := (
			center.y
			+ wall_height
			- CEILING_THICKNESS * 0.5
		)

		var openings: Array = openings_by_space.get(
			space_id,
			[]
		)

		var pieces := _subtract_openings(
			center,
			size,
			openings
		)

		for i in range(pieces.size()):
			var piece: Rect2 = pieces[i]

			_add_panel(
				root,
				"Ceiling_%s_%02d" % [space_id, i],
				Vector3(
					piece.position.x + piece.size.x * 0.5,
					ceiling_y,
					piece.position.y + piece.size.y * 0.5
				),
				Vector3(
					piece.size.x,
					CEILING_THICKNESS,
					piece.size.y
				)
			)

			stats.room_panels += 1

		stats.cutouts += openings.size()

	# ---------------------------------------------------------
	# CONNECTOR CEILINGS
	# ---------------------------------------------------------

	for raw_connector: Variant in layout.get("connectors", []):
		if typeof(raw_connector) != TYPE_DICTIONARY:
			continue

		var connector: Dictionary = raw_connector

		var start_data: Array = connector.get("start", [])
		var end_data: Array = connector.get("end", [])

		if start_data.size() != 3 or end_data.size() != 3:
			continue

		var start := Vector3(
			float(start_data[0]),
			float(start_data[1]),
			float(start_data[2])
		)

		var finish := Vector3(
			float(end_data[0]),
			float(end_data[1]),
			float(end_data[2])
		)

		var direction := Vector2(
			finish.x - start.x,
			finish.z - start.z
		)

		var length := direction.length()
		var width := float(connector.get("width", 0.0))

		if length < 0.1 or width <= 0.0:
			continue

		var wall_height := float(
			connector.get(
				"wall_height",
				default_wall_height
			)
		)

		var center := (start + finish) * 0.5
		var yaw := atan2(direction.x, direction.y)

		var panel := _add_panel(
			root,
			"ConnectorCeiling_%s" % str(
				connector.get("connector_id", "unknown")
			),
			Vector3(
				center.x,
				start.y + wall_height - CEILING_THICKNESS * 0.5,
				center.z
			),
			Vector3(
				width + wall_thickness * 2.0,
				CEILING_THICKNESS,
				length + 0.16
			)
		)

		panel.rotation.y = yaw
		stats.connector_panels += 1

	print(
		"[CEILING] rooms=%d connectors=%d openings=%d" % [
			stats.room_panels,
			stats.connector_panels,
			stats.cutouts
		]
	)

	return stats


# =============================================================
# OPENING HELPERS
# =============================================================

static func _add_opening(
	target: Dictionary,
	space_id: String,
	opening: Dictionary
) -> void:
	if not target.has(space_id):
		target[space_id] = []

	target[space_id].append(opening)


static func _subtract_openings(
	center: Vector3,
	size: Vector2,
	openings: Array
) -> Array[Rect2]:
	var min_x := center.x - size.x * 0.5
	var max_x := center.x + size.x * 0.5
	var min_z := center.z - size.y * 0.5
	var max_z := center.z + size.y * 0.5

	var x_cuts: Array[float] = [min_x, max_x]
	var z_cuts: Array[float] = [min_z, max_z]

	var valid_openings: Array[Rect2] = []

	var room_rect := Rect2(
		Vector2(min_x, min_z),
		size
	)

	for raw: Variant in openings:
		if typeof(raw) != TYPE_DICTIONARY:
			continue

		var opening: Dictionary = raw
		var opening_center: Array = opening.get("center_xz", [])
		var opening_size: Array = opening.get("size", [])

		if opening_center.size() != 2 or opening_size.size() != 2:
			continue

		var rect := Rect2(
			Vector2(
				float(opening_center[0]) - float(opening_size[0]) * 0.5,
				float(opening_center[1]) - float(opening_size[1]) * 0.5
			),
			Vector2(
				float(opening_size[0]),
				float(opening_size[1])
			)
		)

		var clipped := rect.intersection(room_rect)

		if clipped.size.x <= EPSILON or clipped.size.y <= EPSILON:
			continue

		valid_openings.append(clipped)

		_add_cut(x_cuts, clipped.position.x)
		_add_cut(x_cuts, clipped.end.x)
		_add_cut(z_cuts, clipped.position.y)
		_add_cut(z_cuts, clipped.end.y)

	x_cuts.sort()
	z_cuts.sort()

	var result: Array[Rect2] = []

	for xi in range(x_cuts.size() - 1):
		for zi in range(z_cuts.size() - 1):
			var x0 := x_cuts[xi]
			var x1 := x_cuts[xi + 1]
			var z0 := z_cuts[zi]
			var z1 := z_cuts[zi + 1]

			if x1 - x0 <= EPSILON or z1 - z0 <= EPSILON:
				continue

			var cell := Rect2(
				Vector2(x0, z0),
				Vector2(x1 - x0, z1 - z0)
			)

			var midpoint := cell.get_center()
			var excluded := false

			for opening_rect: Rect2 in valid_openings:
				if opening_rect.has_point(midpoint):
					excluded = true
					break

			if not excluded:
				result.append(cell)

	return result


static func _add_cut(
	values: Array[float],
	value: float
) -> void:
	for existing: float in values:
		if absf(existing - value) < EPSILON:
			return

	values.append(value)


# =============================================================
# PANEL CREATION
# =============================================================

static func _add_panel(
	root: Node3D,
	node_name: String,
	position: Vector3,
	size: Vector3
) -> MeshInstance3D:
	var panel := MeshInstance3D.new()
	panel.name = node_name
	panel.position = position

	var mesh := BoxMesh.new()
	mesh.size = size

	panel.mesh = mesh
	panel.material_override = _make_material()

	root.add_child(panel)

	return panel


static func _make_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()

	material.albedo_color = CEILING_COLOR
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.roughness = 0.92

	return material
