extends RefCounted
class_name SpatialCorridorRouter

const CELL := 0.9
const MAX_EXPANSIONS := 120000

# Returns an orthogonal path between two points. Room rectangles are expanded by
# half the corridor width, so the resulting corridor footprint cannot cut rooms.
static func route(start: Vector3, finish: Vector3, rooms: Array, corridor_width: float, reserved_cells: Dictionary = {}) -> Dictionary:
	var start_cell := _to_cell(start)
	var goal_cell := _to_cell(finish)
	if start_cell == goal_cell:
		return {"ok": true, "cells": [start_cell]}
	var blocked: Dictionary = {}
	var margin := corridor_width * 0.5 + 0.25
	for room: Dictionary in rooms:
		var id := str(room.get("id", ""))
		var p: Array = room.get("position", [])
		var s: Array = room.get("size", [])
		if p.size() != 3 or s.size() != 2:
			continue
		var cx := float(p[0]); var cz := float(p[2])
		var hx := float(s[0]) * 0.5 + margin
		var hz := float(s[1]) * 0.5 + margin
		var min_x := int(floor((cx - hx) / CELL)); var max_x := int(ceil((cx + hx) / CELL))
		var min_z := int(floor((cz - hz) / CELL)); var max_z := int(ceil((cz + hz) / CELL))
		for x in range(min_x, max_x + 1):
			for z in range(min_z, max_z + 1):
				blocked[Vector2i(x, z)] = true
	# Keep independent corridors apart. They may meet only at a room doorway;
	# otherwise a near miss would silently turn into a merged, oversized hall.
	for reserved: Vector2i in reserved_cells:
		for ox in range(-2, 3):
			for oz in range(-2, 3):
				blocked[reserved + Vector2i(ox, oz)] = true
	blocked.erase(start_cell); blocked.erase(goal_cell)
	var open: Array[Vector2i] = [start_cell]
	var came: Dictionary = {}
	var g_score: Dictionary = {start_cell: 0}
	var f_score: Dictionary = {start_cell: _heuristic(start_cell, goal_cell)}
	var closed: Dictionary = {}
	var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	var expansions := 0
	while not open.is_empty() and expansions < MAX_EXPANSIONS:
		var best_i := 0
		for i in range(1, open.size()):
			if int(f_score.get(open[i], 2147483647)) < int(f_score.get(open[best_i], 2147483647)):
				best_i = i
		var current: Vector2i = open[best_i]
		open.remove_at(best_i)
		if current == goal_cell:
			var path: Array[Vector2i] = [current]
			while came.has(current):
				current = came[current]
				path.push_front(current)
			return {"ok": true, "cells": path}
		closed[current] = true
		expansions += 1
		for direction: Vector2i in dirs:
			var next := current + direction
			if closed.has(next) or blocked.has(next):
				continue
			var tentative := int(g_score[current]) + 1
			if tentative < int(g_score.get(next, 2147483647)):
				came[next] = current
				g_score[next] = tentative
				f_score[next] = tentative + _heuristic(next, goal_cell)
				if not open.has(next): open.append(next)
	return {"ok": false, "cells": [], "reason": "A* не нашёл свободный маршрут между точками %s и %s." % [str(start), str(finish)]}

static func _compress(path: Array[Vector2i]) -> Array[Vector2i]:
	if path.size() < 3: return path
	var result: Array[Vector2i] = [path[0]]
	var previous_dir := path[1] - path[0]
	for i in range(2, path.size()):
		var direction: Vector2i = path[i] - path[i - 1]
		if direction != previous_dir: result.append(path[i - 1])
		previous_dir = direction
	result.append(path[path.size() - 1])
	return result

static func _to_cell(point: Vector3) -> Vector2i:
	return Vector2i(roundi(point.x / CELL), roundi(point.z / CELL))

static func cell_center(cell: Vector2i, y: float) -> Vector3:
	return Vector3(float(cell.x) * CELL, y, float(cell.y) * CELL)

static func _heuristic(a: Vector2i, b: Vector2i) -> int:
	return absi(a.x - b.x) + absi(a.y - b.y)
