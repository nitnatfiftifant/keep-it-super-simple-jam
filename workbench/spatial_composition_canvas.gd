extends Control

var _model: SpatialCompositionModel
var _draw_max_y := 0.0
var _field_mode := "role"


func set_composition(model: SpatialCompositionModel) -> void:
	_model = model
	queue_redraw()


func set_field_mode(mode: String) -> void:
	_field_mode = mode
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("#101820"), true)
	if _model == null or _model.regions.is_empty():
		return

	var min_point := Vector2(INF, INF)
	var max_point := Vector2(-INF, -INF)
	for region_id: String in _model.regions:
		var region: Dictionary = _model.regions[region_id]
		for point_value: Variant in region.get("polygon", []):
			var point := _to_vector(point_value)
			min_point.x = minf(min_point.x, point.x)
			min_point.y = minf(min_point.y, point.y)
			max_point.x = maxf(max_point.x, point.x)
			max_point.y = maxf(max_point.y, point.y)
	for connector_id: String in _model.connectors:
		var connector: Dictionary = _model.connectors[connector_id]
		for point_value: Variant in connector.get("path", []):
			var point := _to_vector(point_value)
			min_point.x = minf(min_point.x, point.x)
			min_point.y = minf(min_point.y, point.y)
			max_point.x = maxf(max_point.x, point.x)
			max_point.y = maxf(max_point.y, point.y)

	_draw_max_y = max_point.y
	var span := max_point - min_point
	span.x = maxf(span.x, 1.0)
	span.y = maxf(span.y, 1.0)
	var available := size - Vector2(100.0, 100.0)
	var scale_factor := minf(available.x / span.x, available.y / span.y)
	scale_factor = maxf(0.1, scale_factor)
	var rendered_size := span * scale_factor
	var origin := (size - rendered_size) * 0.5

	_draw_connectors(origin, min_point, scale_factor)
	_draw_regions(origin, min_point, scale_factor)
	_draw_ports(origin, min_point, scale_factor)
	_draw_landmarks(origin, min_point, scale_factor)


func _draw_connectors(origin: Vector2, min_point: Vector2, scale_factor: float) -> void:
	for connector_id: String in _model.connectors:
		var connector: Dictionary = _model.connectors[connector_id]
		var raw_path: Array = connector.get("path", [])
		if raw_path.size() < 2:
			continue
		var points := PackedVector2Array()
		for point_value: Variant in raw_path:
			points.append(_to_screen(_to_vector(point_value), origin, min_point, scale_factor))
		var role := str(connector.get("source_role", ""))
		var color := Color("#8493A5")
		match role:
			"primary": color = Color("#83C8F4")
			"loopback": color = Color("#C2A3F2")
			"secondary": color = Color("#8493A5")
		var connector_tension := clampf(float(connector.get("semantic_tension", 0.0)), 0.0, 1.0)
		if _field_mode == "tension":
			color = Color("#2878B8").lerp(Color("#F05A45"), connector_tension)
		var width := clampf(float(connector.get("width", 2.0)) * 1.15, 0.8, 6.0)
		draw_polyline(points, color, width, true)


func _draw_regions(origin: Vector2, min_point: Vector2, scale_factor: float) -> void:
	var font := get_theme_default_font()
	var field_values: Dictionary = {}
	if _model.fields.has(_field_mode):
		field_values = _model.fields[_field_mode].get("values", {})
	for region_id: String in _model.regions:
		var region: Dictionary = _model.regions[region_id]
		var raw_polygon: Array = region.get("polygon", [])
		if raw_polygon.size() < 3:
			continue
		var points := PackedVector2Array()
		for point_value: Variant in raw_polygon:
			points.append(_to_screen(_to_vector(point_value), origin, min_point, scale_factor))
		var fill := _region_role_color(str(region.get("source_role", "")))
		var value := clampf(float(field_values.get(region_id, 0.0)), 0.0, 1.0)
		if _field_mode == "tension":
			fill = Color("#173A63").lerp(Color("#F05A45"), value)
		elif _field_mode == "openness":
			fill = Color("#334155").lerp(Color("#E8C66A"), value)
		draw_colored_polygon(points, fill)
		var outline := PackedVector2Array(points)
		outline.append(points[0])
		draw_polyline(outline, Color("#B8C6D6"), 1.8, true)
		var center := _to_screen(_to_vector(region.get("center", [0.0, 0.0])), origin, min_point, scale_factor)
		var label := str(region.get("source_node_id", region_id))
		if _field_mode == "tension":
			label += "\nT %.2f" % value
		elif _field_mode == "openness":
			label += "\nO %.2f" % value
		draw_string(font, center + Vector2(-58.0, 4.0), label, HORIZONTAL_ALIGNMENT_CENTER, 116.0, 10, Color("#F1F5F9"))


func _region_role_color(role: String) -> Color:
	match role:
		"entry": return Color("#315C4B")
		"exit": return Color("#633F46")
		"landmark": return Color("#665334")
		"optional_area": return Color("#514568")
		"functional_area": return Color("#31536B")
		_: return Color("#354657")


func _draw_ports(origin: Vector2, min_point: Vector2, scale_factor: float) -> void:
	for port_id: String in _model.ports:
		var port: Dictionary = _model.ports[port_id]
		var point := _to_screen(_to_vector(port.get("position", [0.0, 0.0])), origin, min_point, scale_factor)
		draw_circle(point, 3.2, Color("#F3D28A"))


func _draw_landmarks(origin: Vector2, min_point: Vector2, scale_factor: float) -> void:
	for landmark_id: String in _model.landmarks:
		var landmark: Dictionary = _model.landmarks[landmark_id]
		var point := _to_screen(_to_vector(landmark.get("position", [0.0, 0.0])), origin, min_point, scale_factor)
		draw_circle(point, 6.0, Color("#F3D28A"))
		draw_arc(point, 8.0, 0.0, TAU, 24, Color("#171E26"), 1.5, true)


func _to_screen(point: Vector2, origin: Vector2, min_point: Vector2, scale_factor: float) -> Vector2:
	return origin + Vector2((point.x - min_point.x) * scale_factor, (_draw_max_y - point.y) * scale_factor)


func _to_vector(value: Variant) -> Vector2:
	if typeof(value) != TYPE_ARRAY or value.size() != 2:
		return Vector2.ZERO
	return Vector2(float(value[0]), float(value[1]))
