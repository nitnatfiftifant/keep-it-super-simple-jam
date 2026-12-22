extends RefCounted
class_name SpatialCompositionAnalyzer

## Non-mutating spatial diagnostics for SpatialCompositionModel schema v1.
## Reports geometric conflicts separately from structural validity.
## This analyzer does not repair layouts or claim physical 3D traversability.

const EPSILON := 0.0001

static func analyze(model: SpatialCompositionModel) -> Dictionary:
	var report := {
		"region_pair_count": 0,
		"overlap_count": 0,
		"overlapping_region_pairs": [],
		"connector_count": 0,
		"obstructed_connector_count": 0,
		"obstructed_connectors": [],
		"warnings": [],
		"has_conflicts": false
	}
	if model == null:
		report.warnings.append(_warning("ANALYSIS_MODEL_MISSING", "Для пространственного анализа требуется модель."))
		report.has_conflicts = true
		return report

	var polygons: Dictionary = {}
	var bounds: Dictionary = {}
	for region_id: String in model.regions:
		var raw: Variant = model.regions[region_id].get("polygon", null)
		var polygon := _to_polygon(raw)
		if polygon.size() < 3:
			report.warnings.append(_warning("ANALYSIS_REGION_POLYGON_INVALID", "Region %s не имеет пригодного полигона." % region_id, [region_id]))
			continue
		polygons[region_id] = polygon
		bounds[region_id] = _bounds(polygon)

	var region_ids: Array = polygons.keys()
	region_ids.sort()
	for i in range(region_ids.size()):
		for j in range(i + 1, region_ids.size()):
			var a_id := str(region_ids[i])
			var b_id := str(region_ids[j])
			report.region_pair_count += 1
			if not _bounds_overlap(bounds[a_id], bounds[b_id]):
				continue
			if _polygons_overlap(polygons[a_id], polygons[b_id]):
				report.overlap_count += 1
				report.overlapping_region_pairs.append([a_id, b_id])
				report.warnings.append(_warning(
					"SPATIAL_REGIONS_OVERLAP",
					"Области Region %s и Region %s геометрически пересекаются." % [a_id, b_id],
					[a_id, b_id]
				))

	var connector_ids: Array = model.connectors.keys()
	connector_ids.sort()
	for connector_id_value: Variant in connector_ids:
		var connector_id := str(connector_id_value)
		var connector: Dictionary = model.connectors[connector_id]
		report.connector_count += 1
		var from_port_id := str(connector.get("from_port_id", ""))
		var to_port_id := str(connector.get("to_port_id", ""))
		if not model.ports.has(from_port_id) or not model.ports.has(to_port_id):
			continue
		var from_region := str(model.ports[from_port_id].get("region_id", ""))
		var to_region := str(model.ports[to_port_id].get("region_id", ""))
		var path := _to_polygon(connector.get("path", []))
		if path.size() < 2:
			continue
		var blocked_by: Array[String] = []
		for region_id: String in polygons:
			if region_id == from_region or region_id == to_region:
				continue
			if _polyline_intersects_polygon(path, polygons[region_id], bounds[region_id]):
				blocked_by.append(region_id)
		if not blocked_by.is_empty():
			report.obstructed_connector_count += 1
			report.obstructed_connectors.append({"connector_id": connector_id, "blocked_by": blocked_by})
			report.warnings.append(_warning(
				"SPATIAL_CONNECTOR_OBSTRUCTED",
				"Connector %s пересекает посторонние регионы: %s." % [connector_id, ", ".join(blocked_by)],
				[connector_id] + blocked_by
			))

	report.has_conflicts = report.overlap_count > 0 or report.obstructed_connector_count > 0
	return report

static func _to_polygon(value: Variant) -> Array[Vector2]:
	var result: Array[Vector2] = []
	if typeof(value) != TYPE_ARRAY:
		return result
	for point_value: Variant in value:
		if typeof(point_value) == TYPE_VECTOR2:
			result.append(point_value)
		elif typeof(point_value) == TYPE_ARRAY and point_value.size() == 2:
			if (typeof(point_value[0]) == TYPE_INT or typeof(point_value[0]) == TYPE_FLOAT) and (typeof(point_value[1]) == TYPE_INT or typeof(point_value[1]) == TYPE_FLOAT):
				result.append(Vector2(float(point_value[0]), float(point_value[1])))
	return result

static func _bounds(points: Array[Vector2]) -> Rect2:
	var min_point := points[0]
	var max_point := points[0]
	for point in points:
		min_point = min_point.min(point)
		max_point = max_point.max(point)
	return Rect2(min_point, max_point - min_point)

static func _bounds_overlap(a: Rect2, b: Rect2) -> bool:
	return a.position.x <= b.end.x + EPSILON and a.end.x + EPSILON >= b.position.x and a.position.y <= b.end.y + EPSILON and a.end.y + EPSILON >= b.position.y

static func _polygons_overlap(a: Array[Vector2], b: Array[Vector2]) -> bool:
	for i in range(a.size()):
		var a0 := a[i]
		var a1 := a[(i + 1) % a.size()]
		for j in range(b.size()):
			var b0 := b[j]
			var b1 := b[(j + 1) % b.size()]
			if _segments_intersect(a0, a1, b0, b1):
				return true
	return _point_in_polygon(a[0], b) or _point_in_polygon(b[0], a)

static func _polyline_intersects_polygon(path: Array[Vector2], polygon: Array[Vector2], polygon_bounds: Rect2) -> bool:
	for point in path:
		if _point_in_polygon(point, polygon):
			return true
	for i in range(path.size() - 1):
		var a := path[i]
		var b := path[i + 1]
		var segment_points: Array[Vector2] = [a, b]
		var segment_bounds := _bounds(segment_points)
		if not _bounds_overlap(segment_bounds, polygon_bounds):
			continue
		if _point_in_polygon((a + b) * 0.5, polygon):
			return true
		for j in range(polygon.size()):
			if _segments_intersect(a, b, polygon[j], polygon[(j + 1) % polygon.size()]):
				return true
	return false

static func _point_in_polygon(point: Vector2, polygon: Array[Vector2]) -> bool:
	var inside := false
	var j := polygon.size() - 1
	for i in range(polygon.size()):
		var a := polygon[i]
		var b := polygon[j]
		if _point_on_segment(point, a, b):
			return true
		if (a.y > point.y) != (b.y > point.y):
			var crossing_x := (b.x - a.x) * (point.y - a.y) / (b.y - a.y) + a.x
			if point.x < crossing_x:
				inside = not inside
		j = i
	return inside

static func _segments_intersect(a: Vector2, b: Vector2, c: Vector2, d: Vector2) -> bool:
	var o1 := _orientation(a, b, c)
	var o2 := _orientation(a, b, d)
	var o3 := _orientation(c, d, a)
	var o4 := _orientation(c, d, b)
	if ((o1 > EPSILON and o2 < -EPSILON) or (o1 < -EPSILON and o2 > EPSILON)) and ((o3 > EPSILON and o4 < -EPSILON) or (o3 < -EPSILON and o4 > EPSILON)):
		return true
	return (absf(o1) <= EPSILON and _point_on_segment(c, a, b)) or (absf(o2) <= EPSILON and _point_on_segment(d, a, b)) or (absf(o3) <= EPSILON and _point_on_segment(a, c, d)) or (absf(o4) <= EPSILON and _point_on_segment(b, c, d))

static func _orientation(a: Vector2, b: Vector2, c: Vector2) -> float:
	return (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)

static func _point_on_segment(point: Vector2, a: Vector2, b: Vector2) -> bool:
	if absf(_orientation(a, b, point)) > EPSILON:
		return false
	return point.x >= minf(a.x, b.x) - EPSILON and point.x <= maxf(a.x, b.x) + EPSILON and point.y >= minf(a.y, b.y) - EPSILON and point.y <= maxf(a.y, b.y) + EPSILON

static func _warning(code: String, message: String, entity_ids: Array = []) -> Dictionary:
	return {"severity": "WARNING", "code": code, "message": message, "entity_ids": entity_ids}
