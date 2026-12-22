extends RefCounted
class_name SpatialCompositionValidator

## Validates the abstract 2D composition contract. It does not attempt to
## validate 3D collision, wall construction, navigation, or visibility.

const EPSILON := 0.0001
const PORT_ALIGNMENT_TOLERANCE := 0.05
const MIN_PORT_WIDTH := 0.25
const MAX_PORT_WIDTH := 20.0

static func validate(model: SpatialCompositionModel, require_connected: bool = true) -> Array:
	var issues: Array = []
	if model == null:
		_add(issues, "SPATIAL_COMPOSITION_MODEL_MISSING", "Для проверки требуется SpatialCompositionModel.")
		return issues

	issues.append_array(model.source_issues)
	if model.schema_version != SpatialCompositionModel.SUPPORTED_SCHEMA_VERSION:
		_add(issues, "SPATIAL_COMPOSITION_SCHEMA_UNSUPPORTED", "Поддерживается SpatialCompositionModel schema_version=1.")
	if model.composition_id.strip_edges().is_empty():
		_add(issues, "SPATIAL_COMPOSITION_ID_MISSING", "composition_id не должен быть пустым.")
	if str(model.coordinate_system.get("units", "")) != "meters":
		_add(issues, "SPATIAL_COMPOSITION_UNITS_UNSUPPORTED", "В schema v1 coordinate_system.units должен быть 'meters'.")
	if str(model.coordinate_system.get("plane", "")) != "xy":
		_add(issues, "SPATIAL_COMPOSITION_PLANE_UNSUPPORTED", "В schema v1 координатная плоскость должна быть 'xy'.")
	if model.regions.is_empty():
		_add(issues, "SPATIAL_COMPOSITION_REGIONS_MISSING", "Композиция должна содержать хотя бы один region.")

	var polygons: Dictionary = {}
	for region_id: String in model.regions:
		var region: Dictionary = model.regions[region_id]
		var polygon: Variant = region.get("polygon", null)
		if not _valid_polygon(polygon):
			_add(issues, "SPATIAL_REGION_POLYGON_INVALID", "Region %s должен содержать корректный простой polygon из минимум трёх точек [x, y]." % region_id, [region_id])
			continue
		polygons[region_id] = polygon

	_validate_ports(model, polygons, issues)
	var graph := _validate_connectors(model, issues)
	_validate_connectivity(model, graph, require_connected, issues)
	_validate_landmarks(model, polygons, issues)
	_validate_fields(model, issues)
	_validate_constraints(model, issues)
	return issues

static func is_valid(model: SpatialCompositionModel, require_connected: bool = true) -> bool:
	for issue: Dictionary in validate(model, require_connected):
		if str(issue.get("severity", "ERROR")) == "ERROR":
			return false
	return true

static func _validate_ports(model: SpatialCompositionModel, polygons: Dictionary, issues: Array) -> void:
	for port_id: String in model.ports:
		var port: Dictionary = model.ports[port_id]
		var region_id := str(port.get("region_id", ""))
		if not model.regions.has(region_id):
			_add(issues, "SPATIAL_PORT_REGION_UNKNOWN", "Port %s ссылается на неизвестный region %s." % [port_id, region_id], [port_id, region_id])
			continue
		var position: Variant = port.get("position", null)
		if not _valid_point(position):
			_add(issues, "SPATIAL_PORT_POSITION_INVALID", "Port %s должен иметь position [x, y]." % port_id, [port_id])
		else:
			if polygons.has(region_id) and not _point_in_or_on_polygon(_to_point(position), polygons[region_id]):
				_add(issues, "SPATIAL_PORT_OUTSIDE_REGION", "Port %s находится вне Region %s." % [port_id, region_id], [port_id, region_id])
		var normal: Variant = port.get("normal", null)
		if not _valid_point(normal) or _to_point(normal).length() <= EPSILON:
			_add(issues, "SPATIAL_PORT_NORMAL_INVALID", "Port %s должен иметь ненулевую normal [x, y]." % port_id, [port_id])
		var width := float(port.get("width", 0.0))
		if width < MIN_PORT_WIDTH or width > MAX_PORT_WIDTH:
			_add(issues, "SPATIAL_PORT_WIDTH_INVALID", "Ширина Port %s должна быть в диапазоне %.2f–%.2f м." % [port_id, MIN_PORT_WIDTH, MAX_PORT_WIDTH], [port_id])

static func _validate_connectors(model: SpatialCompositionModel, issues: Array) -> Dictionary:
	var graph: Dictionary = {}
	for region_id: String in model.regions:
		graph[region_id] = {}
	var used_ports: Dictionary = {}

	for connector_id: String in model.connectors:
		var connector: Dictionary = model.connectors[connector_id]
		var from_port_id := str(connector.get("from_port_id", ""))
		var to_port_id := str(connector.get("to_port_id", ""))
		if not model.ports.has(from_port_id) or not model.ports.has(to_port_id):
			_add(issues, "SPATIAL_CONNECTOR_PORT_UNKNOWN", "Connector %s ссылается на неизвестный порт." % connector_id, [connector_id, from_port_id, to_port_id])
			continue
		if from_port_id == to_port_id:
			_add(issues, "SPATIAL_CONNECTOR_PORTS_IDENTICAL", "Connector %s не может соединять порт с самим собой." % connector_id, [connector_id, from_port_id])
			continue
		if used_ports.has(from_port_id) or used_ports.has(to_port_id):
			_add(issues, "SPATIAL_PORT_REUSED", "Порт может принадлежать только одному Connector: %s." % connector_id, [connector_id, from_port_id, to_port_id])
		used_ports[from_port_id] = connector_id
		used_ports[to_port_id] = connector_id

		var from_port: Dictionary = model.ports[from_port_id]
		var to_port: Dictionary = model.ports[to_port_id]
		var from_region := str(from_port.get("region_id", ""))
		var to_region := str(to_port.get("region_id", ""))
		if from_region == to_region:
			_add(issues, "SPATIAL_CONNECTOR_SAME_REGION", "Connector %s должен соединять два разных региона." % connector_id, [connector_id, from_region])
			continue
		if not graph.has(from_region) or not graph.has(to_region):
			continue
		graph[from_region][to_region] = true
		graph[to_region][from_region] = true

		var path: Variant = connector.get("path", null)
		if typeof(path) != TYPE_ARRAY or path.size() < 2:
			_add(issues, "SPATIAL_CONNECTOR_PATH_INVALID", "Connector %s должен иметь path минимум из двух точек." % connector_id, [connector_id])
			continue
		var path_valid := true
		for point_value: Variant in path:
			if not _valid_point(point_value):
				path_valid = false
				break
		if not path_valid:
			_add(issues, "SPATIAL_CONNECTOR_PATH_POINT_INVALID", "Connector %s содержит некорректную точку path." % connector_id, [connector_id])
			continue
		if _valid_point(from_port.get("position", null)) and _to_point(path[0]).distance_to(_to_point(from_port["position"])) > PORT_ALIGNMENT_TOLERANCE:
			_add(issues, "SPATIAL_CONNECTOR_FROM_ENDPOINT_MISALIGNED", "Начало path Connector %s не совпадает с from_port." % connector_id, [connector_id, from_port_id])
		if _valid_point(to_port.get("position", null)) and _to_point(path[path.size() - 1]).distance_to(_to_point(to_port["position"])) > PORT_ALIGNMENT_TOLERANCE:
			_add(issues, "SPATIAL_CONNECTOR_TO_ENDPOINT_MISALIGNED", "Конец path Connector %s не совпадает с to_port." % connector_id, [connector_id, to_port_id])
		if str(connector.get("kind", "connection")).strip_edges().is_empty():
			_add(issues, "SPATIAL_CONNECTOR_KIND_MISSING", "Connector %s должен иметь непустой kind." % connector_id, [connector_id])
	return graph

static func _validate_connectivity(model: SpatialCompositionModel, graph: Dictionary, require_connected: bool, issues: Array) -> void:
	if not require_connected or model.regions.is_empty():
		return
	var start_region_id := model.start_region_id
	# start_region_id is optional in schema v1; use a deterministic first region
	# when it is omitted. It is not part of the indexed region records.
	if start_region_id.is_empty():
		start_region_id = str(model.regions.keys()[0])
	if not model.regions.has(start_region_id):
		_add(issues, "SPATIAL_START_REGION_UNKNOWN", "start_region_id ссылается на неизвестный Region %s." % start_region_id, [start_region_id])
		return
	var visited: Dictionary = {start_region_id: true}
	var queue: Array[String] = [start_region_id]
	var head := 0
	while head < queue.size():
		var current := queue[head]
		head += 1
		for neighbor: String in graph.get(current, {}):
			if visited.has(neighbor):
				continue
			visited[neighbor] = true
			queue.append(neighbor)
	for region_id: String in model.regions:
		if not visited.has(region_id):
			_add(issues, "SPATIAL_REGION_DISCONNECTED", "Region %s не связан с остальной композицией." % region_id, [region_id])

static func _validate_landmarks(model: SpatialCompositionModel, polygons: Dictionary, issues: Array) -> void:
	for landmark_id: String in model.landmarks:
		var landmark: Dictionary = model.landmarks[landmark_id]
		var region_id := str(landmark.get("region_id", ""))
		if not model.regions.has(region_id):
			_add(issues, "SPATIAL_LANDMARK_REGION_UNKNOWN", "Landmark %s ссылается на неизвестный Region %s." % [landmark_id, region_id], [landmark_id, region_id])
			continue
		var position: Variant = landmark.get("position", null)
		if not _valid_point(position):
			_add(issues, "SPATIAL_LANDMARK_POSITION_INVALID", "Landmark %s должен иметь position [x, y]." % landmark_id, [landmark_id])
		elif polygons.has(region_id) and not _point_in_or_on_polygon(_to_point(position), polygons[region_id]):
			_add(issues, "SPATIAL_LANDMARK_OUTSIDE_REGION", "Landmark %s находится вне Region %s." % [landmark_id, region_id], [landmark_id, region_id])

static func _validate_fields(model: SpatialCompositionModel, issues: Array) -> void:
	for field_id: String in model.fields:
		var field: Dictionary = model.fields[field_id]
		if str(field.get("field_type", "")).strip_edges().is_empty():
			_add(issues, "SPATIAL_FIELD_TYPE_MISSING", "Field %s должен иметь field_type." % field_id, [field_id])
		var values: Variant = field.get("values", {})
		if typeof(values) != TYPE_DICTIONARY:
			_add(issues, "SPATIAL_FIELD_VALUES_INVALID", "Field %s должен содержать values: Dictionary<region_id, number>." % field_id, [field_id])
			continue
		for region_id: Variant in values:
			if not model.regions.has(str(region_id)):
				_add(issues, "SPATIAL_FIELD_REGION_UNKNOWN", "Field %s содержит неизвестный Region %s." % [field_id, str(region_id)], [field_id, str(region_id)])
			var value: Variant = values[region_id]
			if typeof(value) != TYPE_INT and typeof(value) != TYPE_FLOAT:
				_add(issues, "SPATIAL_FIELD_VALUE_NOT_NUMERIC", "Field %s: значение для Region %s должно быть числом." % [field_id, str(region_id)], [field_id, str(region_id)])
		var range_value: Variant = field.get("range", null)
		if range_value != null:
			if typeof(range_value) != TYPE_ARRAY or range_value.size() != 2 or not _is_number(range_value[0]) or not _is_number(range_value[1]) or float(range_value[0]) > float(range_value[1]):
				_add(issues, "SPATIAL_FIELD_RANGE_INVALID", "Field %s: range должен быть упорядоченной парой чисел [min, max]." % field_id, [field_id])

static func _validate_constraints(model: SpatialCompositionModel, issues: Array) -> void:
	for constraint_id: String in model.constraints:
		var constraint: Dictionary = model.constraints[constraint_id]
		if str(constraint.get("kind", "")).strip_edges().is_empty():
			_add(issues, "SPATIAL_CONSTRAINT_KIND_MISSING", "Constraint %s должен иметь kind." % constraint_id, [constraint_id])
		var scope: Variant = constraint.get("region_ids", [])
		if typeof(scope) != TYPE_ARRAY:
			_add(issues, "SPATIAL_CONSTRAINT_SCOPE_INVALID", "Constraint %s: region_ids должен быть массивом." % constraint_id, [constraint_id])
			continue
		for region_id_value: Variant in scope:
			var region_id := str(region_id_value)
			if not model.regions.has(region_id):
				_add(issues, "SPATIAL_CONSTRAINT_REGION_UNKNOWN", "Constraint %s ссылается на неизвестный Region %s." % [constraint_id, region_id], [constraint_id, region_id])

static func _valid_polygon(value: Variant) -> bool:
	if typeof(value) != TYPE_ARRAY or value.size() < 3:
		return false
	var points: Array[Vector2] = []
	for point_value: Variant in value:
		if not _valid_point(point_value):
			return false
		var point := _to_point(point_value)
		if not points.is_empty() and point.distance_to(points.back()) <= EPSILON:
			return false
		points.append(point)
	if points[0].distance_to(points.back()) <= EPSILON:
		return false
	if absf(_signed_area(points)) <= EPSILON:
		return false
	for i in range(points.size()):
		var i_next := (i + 1) % points.size()
		for j in range(i + 1, points.size()):
			var j_next := (j + 1) % points.size()
			if i == j or i_next == j or j_next == i:
				continue
			if _segments_intersect(points[i], points[i_next], points[j], points[j_next]):
				return false
	return true

static func _point_in_or_on_polygon(point: Vector2, polygon: Array) -> bool:
	var points: Array[Vector2] = []
	for value: Variant in polygon:
		points.append(_to_point(value))
	for i in range(points.size()):
		if _point_on_segment(point, points[i], points[(i + 1) % points.size()]):
			return true
	var inside := false
	var j := points.size() - 1
	for i in range(points.size()):
		var a := points[i]
		var b := points[j]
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

static func _signed_area(points: Array[Vector2]) -> float:
	var area := 0.0
	for i in range(points.size()):
		var a := points[i]
		var b := points[(i + 1) % points.size()]
		area += a.x * b.y - b.x * a.y
	return area * 0.5

static func _valid_point(value: Variant) -> bool:
	if typeof(value) != TYPE_ARRAY or value.size() != 2:
		return false
	return _is_number(value[0]) and _is_number(value[1]) and absf(float(value[0])) < 100000.0 and absf(float(value[1])) < 100000.0

static func _is_number(value: Variant) -> bool:
	return typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT

static func _to_point(value: Variant) -> Vector2:
	return Vector2(float(value[0]), float(value[1]))

static func _add(issues: Array, code: String, message: String, entity_ids: Array = []) -> void:
	issues.append({
		"severity": "ERROR",
		"code": code,
		"message": message,
		"entity_ids": entity_ids
	})
