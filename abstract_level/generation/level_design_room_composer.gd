extends RefCounted
class_name LevelDesignRoomComposer

## Builds deterministic local room composition from an already composed
## Architectural Layout. This layer does not alter the LevelSpace graph.
##
## Output:
## - disjoint semantic zones inside each LevelSpace;
## - internal partitions with explicit openings;
## - large functional fixtures with physical collision;
## - trigger Areas identifying the generated zones.
##
## External transition ports reserve direct approach corridors to the room
## center. Internal partition openings are placed where those approach paths
## cross the partition line.

const SCHEMA_VERSION := 1

const VALID_SIDES := ["north", "east", "south", "west"]
const MIN_PARTITION_ROOM_SIZE := 5.8
const DEFAULT_PARTITION_INSET := 1.9
const DEFAULT_PARTITION_HEIGHT := 1.35
const DEFAULT_PARTITION_THICKNESS := 0.12
const PARTITION_SPAN_RATIO := 0.72
const DEFAULT_OPENING_WIDTH := 1.6
const PARTITION_END_MARGIN := 0.4
const ZONE_GAP := 0.08
const FIXTURE_MARGIN := 0.28
const APPROACH_EXTRA_CLEARANCE := 0.35


static func compose(
	design: LevelDesignModel,
	demand: Dictionary,
	layout: Dictionary,
	options: Dictionary = {}
) -> Dictionary:
	var result := {
		"success": false,
		"layout": {},
		"issues": [],
		"diagnostics": {
			"room_count": 0,
			"zone_count": 0,
			"partition_count": 0,
			"partition_segment_count": 0,
			"fixture_count": 0,
			"unpartitioned_room_count": 0,
			"variant_index": int(options.get("variant_index", 0))
		}
	}

	if design == null:
		_error(result, "LevelDesignModel отсутствует.")
		return result

	if int(demand.get("schema_version", 0)) != 1:
		_error(result, "Некорректная версия Spatial Demand.")
		return result

	var demand_spaces: Dictionary = demand.get("spaces", {})
	var raw_layout_spaces: Variant = layout.get("spaces", [])

	if typeof(raw_layout_spaces) != TYPE_ARRAY or raw_layout_spaces.is_empty():
		_error(result, "Architectural Layout не содержит spaces.")
		return result

	for space_id: String in design.spaces:
		if not demand_spaces.has(space_id):
			_error(result, "Отсутствует Spatial Demand для %s." % space_id)

	if not result.issues.is_empty():
		return result

	var portals_by_space: Dictionary = {}
	for space_id: String in design.spaces:
		portals_by_space[space_id] = []

	var raw_transition_layouts: Variant = layout.get("transitions", [])
	if typeof(raw_transition_layouts) != TYPE_ARRAY:
		_error(result, "Architectural Layout.transitions должен быть массивом.")
		return result

	for raw_transition_layout: Variant in raw_transition_layouts:
		if typeof(raw_transition_layout) != TYPE_DICTIONARY:
			_error(result, "Некорректная запись горизонтального Transition в Layout.")
			continue

		var transition_layout: Dictionary = raw_transition_layout
		var transition_id := str(transition_layout.get("transition_id", ""))
		if not design.transitions.has(transition_id):
			_error(result, "Layout ссылается на неизвестный Transition %s." % transition_id)
			continue

		var transition: Dictionary = design.transitions[transition_id]
		var from_id := str(transition.get("from_space_id", ""))
		var to_id := str(transition.get("to_space_id", ""))

		if not portals_by_space.has(from_id) or not portals_by_space.has(to_id):
			_error(result, "Transition %s ссылается на неизвестное пространство." % transition_id)
			continue

		var width := float(transition_layout.get("width", 1.6))
		portals_by_space[from_id].append({
			"transition_id": transition_id,
			"side": str(transition_layout.get("from_side", "")),
			"offset": float(transition_layout.get("from_offset", 0.0)),
			"width": width
		})
		portals_by_space[to_id].append({
			"transition_id": transition_id,
			"side": str(transition_layout.get("to_side", "")),
			"offset": float(transition_layout.get("to_offset", 0.0)),
			"width": width
		})

	if not result.issues.is_empty():
		return result

	var variant_index := posmod(
		int(options.get("variant_index", 0)),
		3
	)

	var compositions: Array[Dictionary] = []

	var floor_openings_by_space: Dictionary = {}

	for raw_opening: Variant in layout.get("floor_openings", []):
		if typeof(raw_opening) != TYPE_DICTIONARY:
			continue

		var opening: Dictionary = raw_opening
		var opening_space_id := str(opening.get("space_id", ""))

		if not floor_openings_by_space.has(opening_space_id):
			floor_openings_by_space[opening_space_id] = []

		floor_openings_by_space[opening_space_id].append(opening)

	for raw_space: Variant in raw_layout_spaces:
		if typeof(raw_space) != TYPE_DICTIONARY:
			_error(result, "Некорректная запись Architectural Layout space.")
			continue

		var space_layout: Dictionary = raw_space
		var space_id := str(space_layout.get("space_id", ""))

		if (
			space_id.is_empty()
			or not design.spaces.has(space_id)
			or not demand_spaces.has(space_id)
		):
			_error(result, "Room Composition получил неизвестный space_id '%s'." % space_id)
			continue

		if not _valid_array(space_layout.get("center", null), 3):
			_error(result, "Room Composition: center пространства %s некорректен." % space_id)
			continue

		if not _valid_array(space_layout.get("size", null), 2):
			_error(result, "Room Composition: size пространства %s некорректен." % space_id)
			continue

		var center := Vector3(
			float(space_layout.center[0]),
			float(space_layout.center[1]),
			float(space_layout.center[2])
		)
		var size := Vector2(
			float(space_layout.size[0]),
			float(space_layout.size[1])
		)

		if size.x < 3.0 or size.y < 3.0:
			_error(result, "Room Composition: пространство %s меньше 3x3 м." % space_id)
			continue

		var room_result := _compose_room(
			space_id,
			design.spaces[space_id],
			demand_spaces[space_id],
			center,
			size,
			portals_by_space[space_id],
			variant_index,
			floor_openings_by_space.get(space_id, [])
		)

		compositions.append(room_result)

		var diagnostics: Dictionary = result.diagnostics
		diagnostics.room_count += 1
		diagnostics.zone_count += room_result.zones.size()
		diagnostics.partition_count += room_result.partitions.size()
		diagnostics.fixture_count += room_result.fixtures.size()

		for partition: Dictionary in room_result.partitions:
			diagnostics.partition_segment_count += partition.segments.size()

		if room_result.partitions.is_empty() and not ["hall", "corridor", "landing", "open"].has(str(room_result.get("recipe", ""))):
			diagnostics.unpartitioned_room_count += 1

	if not result.issues.is_empty():
		return result

	var output_layout: Dictionary = layout.duplicate(true)
	output_layout["room_compositions"] = compositions

	result.layout = output_layout
	result.success = true
	return result


static func build_geometry(
	parent: Node3D,
	room_compositions: Array
) -> Dictionary:
	var stats := {
		"zones": 0,
		"partitions": 0,
		"partition_segments": 0,
		"fixtures": 0
	}

	if parent == null:
		return stats

	for raw_composition: Variant in room_compositions:
		if typeof(raw_composition) != TYPE_DICTIONARY:
			continue

		var composition: Dictionary = raw_composition
		var space_id := str(composition.get("space_id", ""))

		for raw_zone: Variant in composition.get("zones", []):
			if typeof(raw_zone) != TYPE_DICTIONARY:
				continue

			_build_zone_area(parent, space_id, raw_zone)
			stats.zones += 1

		for raw_partition: Variant in composition.get("partitions", []):
			if typeof(raw_partition) != TYPE_DICTIONARY:
				continue

			var partition: Dictionary = raw_partition
			var partition_id := str(partition.get("id", "partition"))
			var height := float(partition.get("height", DEFAULT_PARTITION_HEIGHT))
			var thickness := float(partition.get("thickness", DEFAULT_PARTITION_THICKNESS))

			stats.partitions += 1

			for segment_index in range(partition.get("segments", []).size()):
				var segment: Dictionary = partition.segments[segment_index]
				if not _valid_array(segment.get("start", null), 3):
					continue
				if not _valid_array(segment.get("end", null), 3):
					continue

				_build_partition_segment(
					parent,
					"%s_%02d" % [partition_id, segment_index],
					_to_vector3(segment.start),
					_to_vector3(segment.end),
					height,
					thickness
				)
				stats.partition_segments += 1

		for raw_fixture: Variant in composition.get("fixtures", []):
			if typeof(raw_fixture) != TYPE_DICTIONARY:
				continue

			_build_fixture(parent, raw_fixture, space_id)
			stats.fixtures += 1

	return stats


static func _compose_room(
	space_id: String,
	source: Dictionary,
	space_demand: Dictionary,
	center: Vector3,
	size: Vector2,
	portals: Array,
	variant_index: int,
	floor_openings: Array
) -> Dictionary:
	var properties: Variant = source.get("target_properties", {})
	if typeof(properties) != TYPE_DICTIONARY:
		properties = {}

	var authored: Variant = properties.get("room_composition", {})
	if typeof(authored) != TYPE_DICTIONARY:
		authored = {}

	var settings: Dictionary = authored
	var role := str(
		space_demand.get("role", source.get("spatial_role", ""))
	).to_lower()

	var recipe := str(settings.get("recipe", "")).to_lower()
	if recipe.is_empty():
		recipe = _infer_recipe(role)

	var composition := {
		"space_id": space_id,
		"recipe": recipe,
		"variant_index": variant_index,
		"portal_count": portals.size(),
		"partition_side": "",
		"zones": [],
		"partitions": [],
		"fixtures": []
	}

	var full_bounds := _full_bounds(center, size)

	if not bool(settings.get("enabled", true)) or recipe == "open":
		composition.zones.append(
			_zone_entry(
				space_id + "__open",
				"open",
				full_bounds,
				center.y
			)
		)
		return composition

	var route_rects := _route_rectangles_for_room(center, size, portals)

	if recipe == "hall":
		composition.zones.append(
			_zone_entry(
				space_id + "__hall",
				"central_hall",
				full_bounds,
				center.y
			)
		)
		composition.fixtures = _build_hall_columns(
			space_id,
			center,
			size,
			route_rects
		)
		return composition

	if recipe == "corridor":
		composition.zones.append(
			_zone_entry(
				space_id + "__circulation",
				"circulation",
				full_bounds,
				center.y
			)
		)
		return composition

	if recipe == "landing":
		# A Quest Location named "stairwell" is not sufficient evidence for
		# an actual staircase. This recipe only marks a clear landing/core.
		composition.zones.append(
			_zone_entry(
				space_id + "__landing",
				"landing",
				full_bounds,
				center.y
			)
		)
		return composition

	if minf(size.x, size.y) < MIN_PARTITION_ROOM_SIZE or portals.is_empty():
		composition.zones.append(
			_zone_entry(
				space_id + "__main",
				"main",
				full_bounds,
				center.y
			)
		)
		return composition

	var requested_side := str(settings.get("partition_side", "auto")).to_lower()
	var partition_side := _choose_partition_side(
		recipe,
		portals,
		requested_side,
		variant_index,
		space_id
	)

	if not VALID_SIDES.has(partition_side):
		composition.zones.append(
			_zone_entry(
				space_id + "__main",
				"main",
				full_bounds,
				center.y
			)
		)
		return composition

	var partition_data := _make_partition(
		space_id,
		center,
		size,
		partition_side,
		portals,
		settings
	)

	if not partition_data.is_empty():
		_remove_partition_segments_over_floor_openings(
	partition_data,
	floor_openings,
	partition_side)

	if partition_data.is_empty():
		composition.zones.append(
			_zone_entry(
				space_id + "__main",
				"main",
				full_bounds,
				center.y
			)
		)
		return composition

	composition.partition_side = partition_side
	composition.partitions.append(partition_data)

	var zone_bounds: Dictionary = partition_data.zone_bounds
	composition.zones.append(
		_zone_entry(
			space_id + "__main",
			"main_circulation",
			zone_bounds.primary,
			center.y
		)
	)
	composition.zones.append(
		_zone_entry(
			space_id + "__secondary",
			_secondary_zone_role(recipe),
			zone_bounds.secondary,
			center.y
		)
	)

	composition.fixtures = _place_secondary_fixtures(
		space_id,
		recipe,
		partition_side,
		zone_bounds.secondary,
		partition_data.opening_intervals,
		route_rects,
		center.y,
		variant_index
	)

	return composition


static func _remove_partition_segments_over_floor_openings(
	partition: Dictionary,
	openings: Array,
	side: String
) -> void:
	var thickness := float(
		partition.get("thickness", DEFAULT_PARTITION_THICKNESS)
	)

	var source_segments: Array = partition.get("segments", [])
	var result_segments: Array[Dictionary] = []

	for raw_segment: Variant in source_segments:
		if typeof(raw_segment) != TYPE_DICTIONARY:
			continue

		var segment: Dictionary = raw_segment
		var start := _to_vector3(segment.get("start", []))
		var finish := _to_vector3(segment.get("end", []))

		var tangent_start := (
			start.x if side in ["north", "south"] else start.z
		)
		var tangent_end := (
			finish.x if side in ["north", "south"] else finish.z
		)

		var fixed := (
			start.z if side in ["north", "south"] else start.x
		)

		var ranges: Array[Vector2] = [
			Vector2(
				minf(tangent_start, tangent_end),
				maxf(tangent_start, tangent_end)
			)
		]

		for opening: Dictionary in openings:
			var c: Array = opening.get("center_xz", [])
			var s: Array = opening.get("size", [])

			if c.size() != 2 or s.size() != 2:
				continue

			var opening_min_normal := (
				float(c[1]) - float(s[1]) * 0.5
				if side in ["north", "south"]
				else float(c[0]) - float(s[0]) * 0.5
			)

			var opening_max_normal := (
				float(c[1]) + float(s[1]) * 0.5
				if side in ["north", "south"]
				else float(c[0]) + float(s[0]) * 0.5
			)

			if (
				fixed < opening_min_normal - thickness * 0.5
				or fixed > opening_max_normal + thickness * 0.5
			):
				continue

			var opening_min_tangent := (
				float(c[0]) - float(s[0]) * 0.5
				if side in ["north", "south"]
				else float(c[1]) - float(s[1]) * 0.5
			)

			var opening_max_tangent := (
				float(c[0]) + float(s[0]) * 0.5
				if side in ["north", "south"]
				else float(c[1]) + float(s[1]) * 0.5
			)

			var next_ranges: Array[Vector2] = []

			for current: Vector2 in ranges:
				if (
					opening_max_tangent <= current.x
					or opening_min_tangent >= current.y
				):
					next_ranges.append(current)
					continue

				if opening_min_tangent > current.x:
					next_ranges.append(
						Vector2(current.x, opening_min_tangent)
					)

				if opening_max_tangent < current.y:
					next_ranges.append(
						Vector2(opening_max_tangent, current.y)
					)

			ranges = next_ranges

		for interval: Vector2 in ranges:
			if interval.y - interval.x < 0.25:
				continue

			var new_start := start
			var new_finish := finish

			if side in ["north", "south"]:
				new_start.x = interval.x
				new_finish.x = interval.y
			else:
				new_start.z = interval.x
				new_finish.z = interval.y

			result_segments.append({
				"start": _vector3_array(new_start),
				"end": _vector3_array(new_finish)
			})

	partition["segments"] = result_segments


static func _make_partition(
	space_id: String,
	center: Vector3,
	size: Vector2,
	side: String,
	portals: Array,
	settings: Dictionary
) -> Dictionary:
	var normal_extent := (
		size.y if side in ["north", "south"] else size.x
	)
	var tangent_extent := (
		size.x if side in ["north", "south"] else size.y
	)

	var inset := clampf(
		float(settings.get(
			"partition_depth_m",
			DEFAULT_PARTITION_INSET
		)),
		1.25,
		minf(2.6, normal_extent * 0.42)
	)

	var partition_normal := (
		-normal_extent * 0.5 + inset
		if side in ["north", "west"]
		else normal_extent * 0.5 - inset
	)

	# Use a partial-height screen rather than a full room-wide divider.
	# Leaving open ends makes the secondary area read as a functional pocket,
	# not as a second box carved out by an obvious BSP wall.
	var usable_span := maxf(0.0, tangent_extent - PARTITION_END_MARGIN * 2.0)
	var partition_span := minf(usable_span, tangent_extent * PARTITION_SPAN_RATIO)
	var tangent_min := -partition_span * 0.5
	var tangent_max := partition_span * 0.5

	if tangent_max - tangent_min < 2.0:
		return {}

	var default_opening := clampf(
		float(settings.get("opening_width_m", DEFAULT_OPENING_WIDTH)),
		1.2,
		2.8
	)

	var intervals: Array[Vector2] = [
		Vector2(
			-default_opening * 0.5,
			default_opening * 0.5
		)
	]

	for portal: Dictionary in portals:
		var portal_side := str(portal.get("side", ""))
		if not VALID_SIDES.has(portal_side):
			continue

		var local_port := _portal_local(
			portal_side,
			float(portal.get("offset", 0.0)),
			size
		)

		var portal_normal := (
			local_port.y
			if side in ["north", "south"]
			else local_port.x
		)
		var portal_tangent := (
			local_port.x
			if side in ["north", "south"]
			else local_port.y
		)

		if absf(portal_normal) < 0.05:
			continue

		var t := 1.0 - (partition_normal / portal_normal)
		if t < -0.001 or t > 1.001:
			continue

		var crossing_tangent := portal_tangent * (1.0 - t)
		var portal_width := float(portal.get("width", default_opening))
		var crossing_width := maxf(
			default_opening,
			portal_width + 0.45
		)

		intervals.append(
			Vector2(
				crossing_tangent - crossing_width * 0.5,
				crossing_tangent + crossing_width * 0.5
			)
		)

	var merged_intervals := _merge_intervals(
		intervals,
		tangent_min,
		tangent_max
	)

	var solid_ranges: Array[Vector2] = []
	var cursor := tangent_min

	for interval: Vector2 in merged_intervals:
		if interval.x > cursor + 0.12:
			solid_ranges.append(Vector2(cursor, interval.x))
		cursor = maxf(cursor, interval.y)

	if tangent_max > cursor + 0.12:
		solid_ranges.append(Vector2(cursor, tangent_max))

	var remaining_wall_length := 0.0
	for solid_range: Vector2 in solid_ranges:
		remaining_wall_length += solid_range.y - solid_range.x

	if remaining_wall_length < maxf(1.25, (tangent_max - tangent_min) * 0.22):
		return {}

	# Keep internal dividers visually subordinate to the room shell.
	# Authored values are respected within a half-wall / screen range.
	var partition_height := clampf(
		float(settings.get("partition_height_m", DEFAULT_PARTITION_HEIGHT)),
		0.75,
		1.65
	)
	var partition_thickness := clampf(
		float(settings.get("partition_thickness_m", DEFAULT_PARTITION_THICKNESS)),
		0.08,
		0.20
	)

	var fixed_coordinate := (
		center.z + partition_normal
		if side in ["north", "south"]
		else center.x + partition_normal
	)

	var segments: Array[Dictionary] = []

	for solid_index in range(solid_ranges.size()):
		var solid: Vector2 = solid_ranges[solid_index]
		var start := Vector3.ZERO
		var finish := Vector3.ZERO

		if side in ["north", "south"]:
			start = Vector3(
				center.x + solid.x,
				center.y,
				fixed_coordinate
			)
			finish = Vector3(
				center.x + solid.y,
				center.y,
				fixed_coordinate
			)
		else:
			start = Vector3(
				fixed_coordinate,
				center.y,
				center.z + solid.x
			)
			finish = Vector3(
				fixed_coordinate,
				center.y,
				center.z + solid.y
			)

		segments.append({
			"start": _vector3_array(start),
			"end": _vector3_array(finish)
		})

	var bounds := _partition_zone_bounds(
		center,
		size,
		side,
		fixed_coordinate
	)

	var opening_output: Array = []
	for interval: Vector2 in merged_intervals:
		opening_output.append([interval.x, interval.y])

	return {
		"id": space_id + "__partition",
		"side": side,
		"height": partition_height,
		"thickness": partition_thickness,
		"segments": segments,
		"opening_intervals": opening_output,
		"zone_bounds": bounds
	}


static func _partition_zone_bounds(
	center: Vector3,
	size: Vector2,
	side: String,
	fixed_coordinate: float
) -> Dictionary:
	var min_x := center.x - size.x * 0.5
	var max_x := center.x + size.x * 0.5
	var min_z := center.z - size.y * 0.5
	var max_z := center.z + size.y * 0.5

	match side:
		"north":
			return {
				"secondary": [min_x, min_z, max_x, fixed_coordinate - ZONE_GAP],
				"primary": [min_x, fixed_coordinate + ZONE_GAP, max_x, max_z]
			}
		"south":
			return {
				"secondary": [min_x, fixed_coordinate + ZONE_GAP, max_x, max_z],
				"primary": [min_x, min_z, max_x, fixed_coordinate - ZONE_GAP]
			}
		"west":
			return {
				"secondary": [min_x, min_z, fixed_coordinate - ZONE_GAP, max_z],
				"primary": [fixed_coordinate + ZONE_GAP, min_z, max_x, max_z]
			}
		"east":
			return {
				"secondary": [fixed_coordinate + ZONE_GAP, min_z, max_x, max_z],
				"primary": [min_x, min_z, fixed_coordinate - ZONE_GAP, max_z]

			}

	return {}


static func _place_secondary_fixtures(
	space_id: String,
	recipe: String,
	partition_side: String,
	zone_bounds: Array,
	opening_intervals: Array,
	route_rects: Array[Rect2],
	floor_y: float,
	variant_index: int
) -> Array[Dictionary]:
	var specs := _fixture_specs(recipe)
	var placed: Array[Dictionary] = []
	var occupied: Array[Rect2] = []

	var bounds := Rect2(
		Vector2(float(zone_bounds[0]), float(zone_bounds[1])),
		Vector2(
			float(zone_bounds[2]) - float(zone_bounds[0]),
			float(zone_bounds[3]) - float(zone_bounds[1])
		)
	)

	var tangent_is_x := partition_side in ["north", "south"]
	var tangent_extent := bounds.size.x if tangent_is_x else bounds.size.y

	var candidate_offsets := [-1.9, 1.9, -1.25, 1.25, 0.0]
	var rotation := posmod(variant_index + space_id.length(), candidate_offsets.size())

	for spec_index in range(specs.size()):
		var spec: Dictionary = specs[spec_index]
		var fixture_width := float(spec.get("width", 1.0))
		var fixture_height := float(spec.get("height", 1.0))
		var fixture_depth := float(spec.get("depth", 0.7))

		var world_width := fixture_width if tangent_is_x else fixture_depth
		var world_depth := fixture_depth if tangent_is_x else fixture_width
		var tangent_size := world_width if tangent_is_x else world_depth
		var max_offset := tangent_extent * 0.5 - tangent_size * 0.5 - FIXTURE_MARGIN

		if max_offset < 0.1:
			continue

		for candidate_index in range(candidate_offsets.size()):
			var offset_index := posmod(
				candidate_index + rotation + spec_index,
				candidate_offsets.size()
			)
			var tangent_offset := clampf(
				float(candidate_offsets[offset_index]),
				-max_offset,
				max_offset
			)

			var fixture_center := Vector2(
				bounds.position.x + bounds.size.x * 0.5,
				bounds.position.y + bounds.size.y * 0.5
			)

			if tangent_is_x:
				fixture_center.x += tangent_offset
			else:
				fixture_center.y += tangent_offset

			var fixture_rect := Rect2(
				fixture_center - Vector2(world_width, world_depth) * 0.5,
				Vector2(world_width, world_depth)
			)

			var opening_blocked := false
			for opening_value: Variant in opening_intervals:
				if typeof(opening_value) != TYPE_ARRAY or opening_value.size() != 2:
					continue
				var opening_center := (
					float(opening_value[0]) + float(opening_value[1])
				) * 0.5
				var opening_half := (
					float(opening_value[1]) - float(opening_value[0])
				) * 0.5
				if absf(tangent_offset - opening_center) < tangent_size * 0.5 + opening_half + 0.10:
					opening_blocked = true
					break
			if opening_blocked:
				continue

			if (
				fixture_rect.position.x < bounds.position.x + FIXTURE_MARGIN
				or fixture_rect.position.y < bounds.position.y + FIXTURE_MARGIN
				or fixture_rect.end.x > bounds.end.x - FIXTURE_MARGIN
				or fixture_rect.end.y > bounds.end.y - FIXTURE_MARGIN
			):
				continue

			var blocked := false
			for route_rect: Rect2 in route_rects:
				if fixture_rect.grow(0.12).intersects(route_rect):
					blocked = true
					break

			if blocked:
				continue

			for occupied_rect: Rect2 in occupied:
				if fixture_rect.grow(0.15).intersects(occupied_rect):
					blocked = true
					break

			if blocked:
				continue

			var rotation_degrees := 0.0 if tangent_is_x else 90.0
			var fixture_position := Vector3(
				fixture_center.x,
				floor_y + fixture_height * 0.5,
				fixture_center.y
			)

			var fixture_id := "%s__fixture_%02d" % [space_id, placed.size()]

			placed.append({
				"id": fixture_id,
				"kind": str(spec.get("kind", "worktable")),
				"center": _vector3_array(fixture_position),
				"size": [world_width, fixture_height, world_depth],
				"rotation_y_degrees": rotation_degrees,
				"collision": true
			})

			occupied.append(fixture_rect)
			break

	return placed


static func _build_hall_columns(
	space_id: String,
	center: Vector3,
	size: Vector2,
	route_rects: Array[Rect2]
) -> Array[Dictionary]:
	var result: Array[Dictionary] = []

	if size.x < 9.0 or size.y < 9.0:
		return result

	var x_offset := size.x * 0.5 - 1.25
	var z_offset := size.y * 0.5 - 1.25
	var column_size := Vector2(0.55, 0.55)
	var candidates: Array[Vector2] = [
		Vector2(-x_offset, -z_offset),
		Vector2(x_offset, -z_offset),
		Vector2(-x_offset, z_offset),
		Vector2(x_offset, z_offset)
	]

	for candidate: Vector2 in candidates:
		var world_center := Vector2(
			center.x + candidate.x,
			center.z + candidate.y
		)
		var rect := Rect2(
			world_center - column_size * 0.5,
			column_size
		)

		var blocked := false
		for route_rect: Rect2 in route_rects:
			if rect.grow(0.15).intersects(route_rect):
				blocked = true
				break

		if blocked:
			continue

		var position := Vector3(
			world_center.x,
			center.y + 1.5,
			world_center.y
		)

		result.append({
			"id": "%s__column_%02d" % [space_id, result.size()],
			"kind": "column",
			"center": _vector3_array(position),
			"size": [column_size.x, 3.0, column_size.y],
			"rotation_y_degrees": 0.0,
			"collision": true
		})

	return result


static func _route_rectangles_for_room(
	center: Vector3,
	size: Vector2,
	portals: Array
) -> Array[Rect2]:
	var result: Array[Rect2] = []

	for portal: Dictionary in portals:
		var side := str(portal.get("side", ""))
		if not VALID_SIDES.has(side):
			continue

		var local := _portal_local(
			side,
			float(portal.get("offset", 0.0)),
			size
		)

		var start := Vector2(
			center.x + local.x,
			center.z + local.y
		)
		var finish := Vector2(center.x, center.z)
		var clearance := float(portal.get("width", 1.6)) * 0.5 + APPROACH_EXTRA_CLEARANCE

		var rect := Rect2(
			Vector2(
				minf(start.x, finish.x) - clearance,
				minf(start.y, finish.y) - clearance
			),
			Vector2(
				absf(start.x - finish.x) + clearance * 2.0,
				absf(start.y - finish.y) + clearance * 2.0
			)
		)
		result.append(rect)

	return result


static func _portal_local(
	side: String,
	offset: float,
	size: Vector2
) -> Vector2:
	match side:
		"north":
			return Vector2(offset, -size.y * 0.5)
		"south":
			return Vector2(offset, size.y * 0.5)
		"east":
			return Vector2(size.x * 0.5, offset)
		"west":
			return Vector2(-size.x * 0.5, offset)
	return Vector2.ZERO


static func _choose_partition_side(
	recipe: String,
	portals: Array,
	requested_side: String,
	variant_index: int,
	space_id: String
) -> String:
	if VALID_SIDES.has(requested_side):
		return requested_side

	var counts := {
		"north": 0,
		"east": 0,
		"south": 0,
		"west": 0
	}

	for portal: Dictionary in portals:
		var side := str(portal.get("side", ""))
		if counts.has(side):
			counts[side] = int(counts[side]) + 1

	var minimum_count := 999
	for side: String in VALID_SIDES:
		minimum_count = mini(minimum_count, int(counts[side]))

	var preferred := _preferred_sides(recipe)
	var candidates: Array[String] = []

	for side: String in preferred:
		if int(counts[side]) == minimum_count:
			candidates.append(side)

	if candidates.is_empty():
		return ""

	var selection := posmod(
		variant_index + space_id.length(),
		candidates.size()
	)
	return candidates[selection]


static func _preferred_sides(recipe: String) -> Array[String]:
	match recipe:
		"library":
			return ["north", "south", "west", "east"]
		"office":
			return ["east", "north", "south", "west"]
		"storage":
			return ["south", "west", "north", "east"]
		"support":
			return ["south", "west", "north", "east"]
		"objective":
			return ["north", "east", "south", "west"]
		_:
			return ["north", "east", "south", "west"]


static func _fixture_specs(recipe: String) -> Array[Dictionary]:
	match recipe:
		"library":
			return [
				{"kind": "bookcase", "width": 1.8, "height": 1.9, "depth": 0.55},
				{"kind": "bookcase", "width": 1.8, "height": 1.9, "depth": 0.55}
			]
		"storage":
			return [
				{"kind": "storage_rack", "width": 1.45, "height": 2.0, "depth": 0.65},
				{"kind": "storage_rack", "width": 1.45, "height": 2.0, "depth": 0.65}
			]
		"office":
			return [
				{"kind": "desk", "width": 1.55, "height": 0.82, "depth": 0.78},
				{"kind": "filing_cabinet", "width": 0.7, "height": 1.55, "depth": 0.58}
			]
		"support":
			return [
				{"kind": "workbench", "width": 1.7, "height": 0.88, "depth": 0.72},
				{"kind": "equipment_cabinet", "width": 0.72, "height": 1.7, "depth": 0.62}
			]
		"objective":
			return [
				{"kind": "objective_pedestal", "width": 1.0, "height": 1.05, "depth": 1.0}
			]
		_:
			return [
				{"kind": "worktable", "width": 1.4, "height": 0.78, "depth": 0.75}
			]


static func _secondary_zone_role(recipe: String) -> String:
	match recipe:
		"library": return "book_storage"
		"storage": return "storage_bay"
		"office": return "work_area"
		"support": return "service_bay"
		"objective": return "objective_bay"
		_: return "secondary_function"


static func _infer_recipe(role: String) -> String:
	if role.contains("atrium") or role.contains("main_hall") or role.contains("hub"):
		return "hall"
	if role.contains("corridor") or role.contains("passage"):
		return "corridor"
	if role.contains("stair") or role.contains("landing") or role.contains("vertical_core"):
		return "landing"
	if role.contains("library"):
		return "library"
	if role.contains("office"):
		return "office"
	if role.contains("storage"):
		return "storage"
	if role.contains("objective") or role.contains("control") or role.contains("laboratory"):
		return "objective"
	if role.contains("support") or role.contains("darkroom") or role.contains("medical"):
		return "support"
	return "generic"


static func _full_bounds(center: Vector3, size: Vector2) -> Array:
	return [
		center.x - size.x * 0.5,
		center.z - size.y * 0.5,
		center.x + size.x * 0.5,
		center.z + size.y * 0.5
	]


static func _zone_entry(
	zone_id: String,
	role: String,
	bounds: Array,
	floor_y: float
) -> Dictionary:
	return {
		"zone_id": zone_id,
		"role": role,
		"bounds": bounds.duplicate(true),
		"floor_y": floor_y
	}


static func _merge_intervals(
	source: Array[Vector2],
	minimum: float,
	maximum: float
) -> Array[Vector2]:
	var clipped: Array[Vector2] = []

	for interval: Vector2 in source:
		var x0 := clampf(interval.x, minimum, maximum)
		var x1 := clampf(interval.y, minimum, maximum)
		if x1 > x0 + 0.01:
			clipped.append(Vector2(x0, x1))

	clipped.sort_custom(
		func(a: Vector2, b: Vector2) -> bool:
			return a.x < b.x
	)

	var merged: Array[Vector2] = []
	for interval: Vector2 in clipped:
		if merged.is_empty():
			merged.append(interval)
			continue

		var previous: Vector2 = merged.pop_back()
		if interval.x <= previous.y + 0.08:
			merged.append(
				Vector2(previous.x, maxf(previous.y, interval.y))
			)
		else:
			merged.append(previous)
			merged.append(interval)

	return merged


static func _build_zone_area(
	parent: Node3D,
	space_id: String,
	zone: Dictionary
) -> void:
	var bounds: Variant = zone.get("bounds", [])
	if not _valid_array(bounds, 4):
		return

	var min_x := float(bounds[0])
	var min_z := float(bounds[1])
	var max_x := float(bounds[2])
	var max_z := float(bounds[3])

	var width := max_x - min_x
	var depth := max_z - min_z
	if width < 0.5 or depth < 0.5:
		return

	var area := Area3D.new()
	area.name = "RoomZone_%s" % str(zone.get("zone_id", "unknown"))
	area.collision_layer = 0
	area.collision_mask = 1
	area.monitoring = true
	area.monitorable = false
	area.add_to_group("room_zones")

	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(width, 2.2, depth)
	collision.shape = shape
	area.add_child(collision)

	area.position = Vector3(
		(min_x + max_x) * 0.5,
		float(zone.get("floor_y", 0.0)) + 1.1,
		(min_z + max_z) * 0.5
	)

	area.set_meta("space_id", space_id)
	area.set_meta("zone_id", str(zone.get("zone_id", "")))
	area.set_meta("zone_role", str(zone.get("role", "")))
	parent.add_child(area)


static func _build_partition_segment(
	parent: Node3D,
	node_name: String,
	start: Vector3,
	finish: Vector3,
	height: float,
	thickness: float
) -> void:
	var delta := Vector3(
		finish.x - start.x,
		0.0,
		finish.z - start.z
	)
	var length := delta.length()
	if length < 0.25:
		return

	var body := StaticBody3D.new()
	body.name = "RoomPartition_%s" % node_name
	body.collision_layer = 1
	body.collision_mask = 1
	body.position = (start + finish) * 0.5 + Vector3(0.0, height * 0.5, 0.0)
	body.rotation.y = atan2(delta.x, delta.z)
	body.set_meta("room_partition", true)
	body.add_to_group("room_partitions")
	body.set_meta("partition_id", node_name)

	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(thickness, height, length)
	collision.shape = shape
	body.add_child(collision)

	var visual := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = shape.size
	visual.mesh = mesh
	visual.material_override = _material(Color(0.31, 0.34, 0.35))
	body.add_child(visual)

	parent.add_child(body)


static func _build_fixture(
	parent: Node3D,
	fixture: Dictionary,
	space_id: String
) -> void:
	if not _valid_array(fixture.get("center", null), 3):
		return
	if not _valid_array(fixture.get("size", null), 3):
		return

	var fixture_id := str(fixture.get("id", "fixture"))
	var kind := str(fixture.get("kind", "generic"))
	var size := _to_vector3(fixture.size)

	if size.x <= 0.05 or size.y <= 0.05 or size.z <= 0.05:
		return

	var body := StaticBody3D.new()
	body.name = "RoomFixture_%s" % fixture_id
	body.position = _to_vector3(fixture.center)
	body.rotation.y = deg_to_rad(
		float(fixture.get("rotation_y_degrees", 0.0))
	)
	body.collision_layer = 1 if bool(fixture.get("collision", true)) else 0
	body.collision_mask = 1 if bool(fixture.get("collision", true)) else 0
	body.set_meta("space_id", space_id)
	body.set_meta("fixture_id", fixture_id)
	body.set_meta("fixture_kind", kind)
	body.add_to_group("room_fixtures")

	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	if bool(fixture.get("collision", true)):
		body.add_child(collision)

	var visual := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	visual.mesh = mesh
	visual.material_override = _material(_fixture_color(kind))
	body.add_child(visual)

	parent.add_child(body)


static func _fixture_color(kind: String) -> Color:
	match kind:
		"bookcase":
			return Color(0.29, 0.27, 0.22)
		"storage_rack", "filing_cabinet", "equipment_cabinet":
			return Color(0.30, 0.33, 0.34)
		"desk", "workbench", "worktable":
			return Color(0.31, 0.29, 0.25)
		"objective_pedestal":
			return Color(0.43, 0.39, 0.30)
		"column":
			return Color(0.27, 0.30, 0.31)
		_:
			return Color(0.32, 0.33, 0.32)


static func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.92
	return material


static func _to_vector3(value: Array) -> Vector3:
	return Vector3(
		float(value[0]),
		float(value[1]),
		float(value[2])
	)


static func _vector3_array(value: Vector3) -> Array:
	return [value.x, value.y, value.z]


static func _valid_array(value: Variant, count: int) -> bool:
	if typeof(value) != TYPE_ARRAY or value.size() != count:
		return false

	for component: Variant in value:
		if typeof(component) != TYPE_INT and typeof(component) != TYPE_FLOAT:
			return false
		if not is_finite(float(component)):
			return false

	return true


static func _error(result: Dictionary, message: String) -> void:
	result.issues.append(message)
