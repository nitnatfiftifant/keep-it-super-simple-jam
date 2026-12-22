extends RefCounted
class_name MultiLevelLayoutValidator

const EPS := 0.05
const SIDES := ["north", "east", "south", "west"]

static func validate(data: Dictionary) -> Array[String]:
	var issues: Array[String] = []
	if int(data.get("schema_version", 0)) != 2:
		issues.append("schema_version должен быть 2.")
	var floors: Dictionary = {}
	for raw: Variant in data.get("floors", []):
		if typeof(raw) != TYPE_DICTIONARY:
			issues.append("Некорректная запись floors.")
			continue
		var id := str(raw.get("floor_id", ""))
		if id.is_empty() or floors.has(id):
			issues.append("Пустой или повторяющийся floor_id: %s." % id)
			continue
		var elevation := float(raw.get("elevation", 0.0))
		if not is_finite(elevation):
			issues.append("Некорректная высота этажа %s." % id)
			continue
		floors[id] = raw
	if floors.is_empty():
		issues.append("Не задано ни одного этажа.")

	var spaces: Dictionary = {}
	for raw: Variant in data.get("spaces", []):
		if typeof(raw) != TYPE_DICTIONARY:
			issues.append("Некорректная запись spaces.")
			continue
		var id := str(raw.get("space_id", ""))
		if id.is_empty() or spaces.has(id):
			issues.append("Пустой или повторяющийся space_id: %s." % id)
			continue
		var floor_id := str(raw.get("floor_id", ""))
		if not floors.has(floor_id):
			issues.append("Пространство %s ссылается на неизвестный этаж %s." % [id, floor_id])
			continue
		if not _vector(raw.get("center_xz", null), 2) or not _vector(raw.get("size", null), 2):
			issues.append("Пространство %s должно иметь center_xz и size по 2 числа." % id)
			continue
		var size: Array = raw["size"]
		if float(size[0]) < 3.0 or float(size[1]) < 3.0:
			issues.append("Пространство %s меньше 3x3 м." % id)
			continue
		spaces[id] = raw
	if spaces.is_empty():
		issues.append("Не задано ни одного пространства.")

	var transition_ids: Dictionary = {}
	for raw: Variant in data.get("vertical_transitions", []):
		if typeof(raw) != TYPE_DICTIONARY:
			issues.append("Некорректная запись vertical_transitions.")
			continue
		var id := str(raw.get("transition_id", ""))
		if id.is_empty() or transition_ids.has(id):
			issues.append("Пустой или повторяющийся transition_id: %s." % id)
			continue
		transition_ids[id] = true
		var from_id := str(raw.get("from_space_id", ""))
		var to_id := str(raw.get("to_space_id", ""))
		if not spaces.has(from_id) or not spaces.has(to_id):
			issues.append("Вертикальный переход %s ссылается на неизвестное пространство." % id)
			continue
		if str(spaces[from_id]["floor_id"]) == str(spaces[to_id]["floor_id"]):
			issues.append("Вертикальный переход %s соединяет один этаж с самим собой." % id)
		if not _vector(raw.get("start", null), 3) or not _vector(raw.get("end", null), 3):
			issues.append("Переход %s должен иметь start/end [x,y,z]." % id)
			continue
		var start: Array = raw["start"]
		var finish: Array = raw["end"]
		if absf(float(finish[1]) - float(start[1])) < 1.0:
			issues.append("Переход %s не имеет достаточного перепада высоты." % id)
		if float(raw.get("width", 0.0)) < 0.9:
			issues.append("Ширина перехода %s меньше 0.9 м." % id)
		if int(raw.get("steps", 0)) < 3:
			issues.append("Переход %s должен содержать не менее 3 ступеней." % id)
		if not _point_inside_space(start, spaces[from_id], floors[str(spaces[from_id]["floor_id"])]) :
			issues.append("Начало перехода %s находится вне пространства %s." % [id, from_id])
		if not _point_inside_space(finish, spaces[to_id], floors[str(spaces[to_id]["floor_id"])]) :
			issues.append("Конец перехода %s находится вне пространства %s." % [id, to_id])

	var horizontal_ids: Dictionary = {}
	for raw: Variant in data.get("horizontal_transitions", []):
		if typeof(raw) != TYPE_DICTIONARY:
			issues.append("Некорректная запись horizontal_transitions.")
			continue
		var id := str(raw.get("transition_id", ""))
		if id.is_empty() or horizontal_ids.has(id):
			issues.append("Пустой или повторяющийся horizontal transition_id: %s." % id)
			continue
		horizontal_ids[id] = true
		var a := str(raw.get("from_space_id", ""))
		var b := str(raw.get("to_space_id", ""))
		if not spaces.has(a) or not spaces.has(b):
			issues.append("Горизонтальный переход %s ссылается на неизвестное пространство." % id)
			continue
		if str(spaces[a]["floor_id"]) != str(spaces[b]["floor_id"]):
			issues.append("Горизонтальный переход %s соединяет разные этажи." % id)
			continue
		var from_side := str(raw.get("from_side", ""))
		var to_side := str(raw.get("to_side", ""))
		if not _horizontal_transition_is_valid(raw, spaces[a], spaces[b]):
			issues.append("Горизонтальный переход %s не совпадает с общей границей пространств или проёмом." % id)
			continue
		if str(spaces[a].get("open_side", "")) != from_side or str(spaces[b].get("open_side", "")) != to_side:
			issues.append("Горизонтальный переход %s не имеет соответствующих открытых сторон в обоих пространствах." % id)

	for raw: Variant in data.get("floor_openings", []):
		if typeof(raw) != TYPE_DICTIONARY:
			issues.append("Некорректная запись floor_openings.")
			continue
		var floor_id := str(raw.get("floor_id", ""))
		if not floors.has(floor_id):
			issues.append("Проём ссылается на неизвестный этаж %s." % floor_id)
			continue
		if not _vector(raw.get("center_xz", null), 2) or not _vector(raw.get("size", null), 2):
			issues.append("Проём на этаже %s должен иметь center_xz и size." % floor_id)
			continue
		var opening_size: Array = raw["size"]
		var opening_center: Array = raw["center_xz"]
		if float(opening_size[0]) <= 0.5 or float(opening_size[1]) <= 0.5:
			issues.append("Проём на этаже %s слишком мал." % floor_id)
		var contained := false
		for space: Dictionary in spaces.values():
			if str(space.get("floor_id", "")) != floor_id:
				continue
			var sc: Array = space["center_xz"]
			var ss: Array = space["size"]
			var inside_x := absf(float(opening_center[0]) - float(sc[0])) + float(opening_size[0]) * 0.5 <= float(ss[0]) * 0.5 + EPS
			var inside_z := absf(float(opening_center[1]) - float(sc[1])) + float(opening_size[1]) * 0.5 <= float(ss[1]) * 0.5 + EPS
			if inside_x and inside_z:
				contained = true
		if not contained:
			issues.append("Проём на этаже %s не помещается внутри footprint ни одного пространства." % floor_id)

	# Physical connectivity is explicit: only listed horizontal and vertical transitions join spaces.
	var adjacency: Dictionary = {}
	for id: String in spaces:
		adjacency[id] = {}
	for raw: Variant in data.get("vertical_transitions", []):
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var a := str(raw.get("from_space_id", ""))
		var b := str(raw.get("to_space_id", ""))
		if adjacency.has(a) and adjacency.has(b):
			adjacency[a][b] = true
			adjacency[b][a] = true
	for raw: Variant in data.get("horizontal_transitions", []):
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var a := str(raw.get("from_space_id", ""))
		var b := str(raw.get("to_space_id", ""))
		if spaces.has(a) and spaces.has(b) and _horizontal_transition_is_valid(raw, spaces[a], spaces[b]):
			adjacency[a][b] = true
			adjacency[b][a] = true
	var start_space := str(data.get("start_space_id", ""))
	if not adjacency.has(start_space):
		issues.append("start_space_id не указывает на существующее пространство.")
	else:
		var seen := {start_space: true}
		var queue: Array[String] = [start_space]
		var cursor := 0
		while cursor < queue.size():
			var current := queue[cursor]
			cursor += 1
			for next_id: String in adjacency[current]:
				if not seen.has(next_id):
					seen[next_id] = true
					queue.append(next_id)
		for id: String in spaces:
			if not seen.has(id):
				issues.append("Пространство %s не связано со стартовым через явные переходы." % id)
	return issues

static func _horizontal_transition_is_valid(raw: Dictionary, a: Dictionary, b: Dictionary) -> bool:
	var from_side := str(raw.get("from_side", ""))
	var to_side := str(raw.get("to_side", ""))
	var width := float(raw.get("width", 0.0))
	var center: Variant = raw.get("center_xz", null)
	if not _vector(center, 2) or width < 0.9:
		return false
	var ac: Array = a["center_xz"]
	var az: Array = a["size"]
	var bc: Array = b["center_xz"]
	var bz: Array = b["size"]
	var overlap_min: float
	var overlap_max: float
	var boundary: float
	var expected_boundary: float
	if from_side == "east" and to_side == "west":
		boundary = float(ac[0]) + float(az[0]) * 0.5
		expected_boundary = float(bc[0]) - float(bz[0]) * 0.5
		overlap_min = maxf(float(ac[1]) - float(az[1]) * 0.5, float(bc[1]) - float(bz[1]) * 0.5)
		overlap_max = minf(float(ac[1]) + float(az[1]) * 0.5, float(bc[1]) + float(bz[1]) * 0.5)
		return absf(boundary - expected_boundary) <= EPS and absf(float(center[0]) - boundary) <= EPS and float(center[1]) - width * 0.5 >= overlap_min - EPS and float(center[1]) + width * 0.5 <= overlap_max + EPS
	if from_side == "west" and to_side == "east":
		boundary = float(ac[0]) - float(az[0]) * 0.5
		expected_boundary = float(bc[0]) + float(bz[0]) * 0.5
		overlap_min = maxf(float(ac[1]) - float(az[1]) * 0.5, float(bc[1]) - float(bz[1]) * 0.5)
		overlap_max = minf(float(ac[1]) + float(az[1]) * 0.5, float(bc[1]) + float(bz[1]) * 0.5)
		return absf(boundary - expected_boundary) <= EPS and absf(float(center[0]) - boundary) <= EPS and float(center[1]) - width * 0.5 >= overlap_min - EPS and float(center[1]) + width * 0.5 <= overlap_max + EPS
	if from_side == "south" and to_side == "north":
		boundary = float(ac[1]) + float(az[1]) * 0.5
		expected_boundary = float(bc[1]) - float(bz[1]) * 0.5
		overlap_min = maxf(float(ac[0]) - float(az[0]) * 0.5, float(bc[0]) - float(bz[0]) * 0.5)
		overlap_max = minf(float(ac[0]) + float(az[0]) * 0.5, float(bc[0]) + float(bz[0]) * 0.5)
		return absf(boundary - expected_boundary) <= EPS and absf(float(center[1]) - boundary) <= EPS and float(center[0]) - width * 0.5 >= overlap_min - EPS and float(center[0]) + width * 0.5 <= overlap_max + EPS
	if from_side == "north" and to_side == "south":
		boundary = float(ac[1]) - float(az[1]) * 0.5
		expected_boundary = float(bc[1]) + float(bz[1]) * 0.5
		overlap_min = maxf(float(ac[0]) - float(az[0]) * 0.5, float(bc[0]) - float(bz[0]) * 0.5)
		overlap_max = minf(float(ac[0]) + float(az[0]) * 0.5, float(bc[0]) + float(bz[0]) * 0.5)
		return absf(boundary - expected_boundary) <= EPS and absf(float(center[1]) - boundary) <= EPS and float(center[0]) - width * 0.5 >= overlap_min - EPS and float(center[0]) + width * 0.5 <= overlap_max + EPS
	return false

static func _point_inside_space(point: Array, space: Dictionary, floor: Dictionary) -> bool:
	var center: Array = space["center_xz"]
	var size: Array = space["size"]
	var x := float(point[0])
	var z := float(point[2])
	var elevation := float(floor["elevation"])
	return absf(x - float(center[0])) <= float(size[0]) * 0.5 + EPS and absf(z - float(center[1])) <= float(size[1]) * 0.5 + EPS and absf(float(point[1]) - elevation) <= 0.2

static func _vector(value: Variant, count: int) -> bool:
	if typeof(value) != TYPE_ARRAY or value.size() != count:
		return false
	for item: Variant in value:
		if typeof(item) != TYPE_INT and typeof(item) != TYPE_FLOAT:
			return false
		if not is_finite(float(item)):
			return false
	return true
