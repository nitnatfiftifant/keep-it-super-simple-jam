extends Control

var _topology: Dictionary = {}


func set_topology(topology: Dictionary) -> void:
	_topology = topology
	queue_redraw()


func _draw() -> void:
	draw_rect(
		Rect2(Vector2.ZERO, size),
		Color("#111820"),
		true
	)

	var nodes: Array = _topology.get("nodes", [])
	var edges: Array = _topology.get("edges", [])

	if nodes.is_empty():
		return

	var positions: Dictionary = {}

	var min_pos := Vector2(1e20, 1e20)
	var max_pos := Vector2(-1e20, -1e20)

	for node_value: Variant in nodes:
		var node: Dictionary = node_value
		var node_id := str(node.get("id", ""))
		var position: Vector2 = node.get(
			"position",
			Vector2.ZERO
		)

		positions[node_id] = position

		min_pos.x = minf(min_pos.x, position.x)
		min_pos.y = minf(min_pos.y, position.y)
		max_pos.x = maxf(max_pos.x, position.x)
		max_pos.y = maxf(max_pos.y, position.y)

	var span := max_pos - min_pos
	span.x = maxf(span.x, 1.0)
	span.y = maxf(span.y, 1.0)

	var available := size - Vector2(110.0, 110.0)

	var scale_x := available.x / span.x
	var scale_y := available.y / span.y
	var graph_scale := maxf(
		1.0,
		minf(scale_x, scale_y)
	)

	var graph_size := span * graph_scale
	var origin := (size - graph_size) * 0.5

	var screen_positions: Dictionary = {}

	for node_id: String in positions:
		var world_pos: Vector2 = positions[node_id]

		screen_positions[node_id] = (
			origin
			+ (world_pos - min_pos) * graph_scale
		)

	_draw_edges(edges, screen_positions)
	_draw_nodes(nodes, screen_positions)


func _draw_edges(
	edges: Array,
	positions: Dictionary
) -> void:
	for edge_value: Variant in edges:
		var edge: Dictionary = edge_value

		var from_id := str(edge.get("from", ""))
		var to_id := str(edge.get("to", ""))

		if not positions.has(from_id):
			continue

		if not positions.has(to_id):
			continue

		var start: Vector2 = positions[from_id]
		var finish: Vector2 = positions[to_id]

		var role := str(edge.get("role", ""))

		var color := Color("#64748B")
		var width := 2.0

		match role:
			"primary":
				color = Color("#83C8F4")
				width = 4.0

			"secondary":
				color = Color("#8493A5")
				width = 2.0

			"loopback":
				color = Color("#C2A3F2")
				width = 3.0

		if role == "loopback":
			_draw_curved_edge(
				start,
				finish,
				color,
				width
			)
		else:
			draw_line(
				start,
				finish,
				color,
				width,
				true
			)


func _draw_curved_edge(
	start: Vector2,
	finish: Vector2,
	color: Color,
	width: float
) -> void:
	var direction := (finish - start).normalized()
	var perpendicular := Vector2(
		-direction.y,
		direction.x
	)

	var midpoint := (start + finish) * 0.5
	var control := midpoint + perpendicular * 34.0

	var points := PackedVector2Array()

	for i in range(17):
		var t := float(i) / 16.0
		var inverse := 1.0 - t

		var point := (
			inverse * inverse * start
			+ 2.0 * inverse * t * control
			+ t * t * finish
		)

		points.append(point)

	draw_polyline(
		points,
		color,
		width,
		true
	)


func _draw_nodes(
	nodes: Array,
	positions: Dictionary
) -> void:
	var font := get_theme_default_font()

	for node_value: Variant in nodes:
		var node: Dictionary = node_value
		var node_id := str(node.get("id", ""))

		if not positions.has(node_id):
			continue

		var point: Vector2 = positions[node_id]

		var kind := str(node.get("kind", ""))
		var role := str(node.get("role", ""))

		var color := Color("#8493A5")

		if kind == "backbone":
			color = Color("#83C8F4")

		if kind == "branch":
			color = Color("#8493A5")

		match role:
			"entry":
				color = Color("#82D6A4")

			"exit":
				color = Color("#F08080")

			"landmark":
				color = Color("#E8BD70")

			"functional_area":
				color = Color("#83C8F4")

			"optional_area":
				color = Color("#C2A3F2")

		if kind == "backbone":
			draw_rect(
				Rect2(
					point - Vector2(12, 12),
					Vector2(24, 24)
				),
				color,
				true
			)
		else:
			draw_circle(point, 11.0, color)

		draw_arc(
			point,
			14.0,
			0.0,
			TAU,
			32,
			Color("#E4EAF2"),
			1.5,
			true
		)

		draw_string(
			font,
			point + Vector2(-55, 30),
			node_id,
			HORIZONTAL_ALIGNMENT_CENTER,
			110.0,
			10,
			Color("#D5DEE8")
		)
