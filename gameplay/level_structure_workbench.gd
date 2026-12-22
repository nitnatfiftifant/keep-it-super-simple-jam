extends Control

const QUEST_PATH := "res://tests/fixtures/sample_clinic.json"
const DESIGN_PATH := "res://tests/fixtures/sample_clinic_level_design.json"
const LAYOUT_PATH := "res://tests/fixtures/sample_clinic_level_design_layout.json"

const BG := Color("#171c20")
const PANEL := Color("#222a30")
const GRID := Color("#303a40")
const SPACE_FILL := Color("#35434a")
const SPACE_SELECTED := Color("#526b72")
const SPACE_STROKE := Color("#9aabb0")
const TRANSITION := Color("#62b9a6")
const GATE := Color("#d59b55")
const OBJECT := Color("#e1c46d")
const LANDMARK := Color("#9b9be0")
const MapCanvasScript = preload("res://gameplay/level_structure_map_canvas.gd")

var quest: Dictionary = {}
var design: Dictionary = {}
var layout: Dictionary = {}
var selected_kind := ""
var selected_id := ""
var show_spaces := true
var show_transitions := true
var show_objects := true
var show_landmarks := true
var show_routes := true
var map_rect := Rect2()
var map_scale := 1.0
var map_origin := Vector2.ZERO
var tree: Tree
var inspector: RichTextLabel
var diagnostics: RichTextLabel
var map_view: Control
var status: Label
var layer_checks: Dictionary = {}
var map_zoom := 1.0
var map_pan := Vector2.ZERO
var dragging := false
var last_mouse := Vector2.ZERO

func _ready() -> void:
	_load_data()
	_build_ui()
	_select("space", str(layout.get("start_space_id", "")))
	queue_redraw()

func _load_data() -> void:
	quest = _read_json(QUEST_PATH)
	design = _read_json(DESIGN_PATH)
	layout = _read_json(LAYOUT_PATH)
	if quest.is_empty() or design.is_empty() or layout.is_empty():
		push_error("Level Structure Workbench: не удалось загрузить fixtures.")

func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_error("Не найден файл: " + path)
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}

func _build_ui() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var root := HBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 0)
	add_child(root)

	var left := PanelContainer.new()
	left.custom_minimum_size.x = 260
	left.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(left)
	var left_box := VBoxContainer.new()
	left.add_child(left_box)
	var title := Label.new()
	title.text = "LEVEL STRUCTURE"
	title.add_theme_font_size_override("font_size", 18)
	left_box.add_child(title)
	var subtitle := Label.new()
	subtitle.text = "Иерархия моделей и физических элементов"
	subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	subtitle.add_theme_color_override("font_color", Color("#aab8bd"))
	left_box.add_child(subtitle)
	tree = Tree.new()
	tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tree.hide_root = true
	left_box.add_child(tree)
	tree.item_selected.connect(_on_tree_selected)
	_populate_tree()

	var center := VBoxContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(center)
	var toolbar := HBoxContainer.new()
	center.add_child(toolbar)
	var map_title := Label.new()
	map_title.text = "SPATIAL VIEW · FLOOR 0"
	map_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	toolbar.add_child(map_title)
	_add_layer_toggle(toolbar, "Spaces", "spaces", true)
	_add_layer_toggle(toolbar, "Transitions", "transitions", true)
	_add_layer_toggle(toolbar, "Objects", "objects", true)
	_add_layer_toggle(toolbar, "Landmarks", "landmarks", true)
	_add_layer_toggle(toolbar, "Routes", "routes", true)
	map_view = Control.new()
	map_view.set_script(MapCanvasScript)
	map_view.set("workbench", self)
	map_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	map_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	map_view.mouse_filter = Control.MOUSE_FILTER_STOP
	map_view.gui_input.connect(_on_map_input)
	center.add_child(map_view)
	var footer := Label.new()
	footer.text = "ЛКМ: выбрать элемент   ·   Колесо: масштаб   ·   Средняя кнопка: перемещение   ·   Esc: сбросить выделение"
	footer.add_theme_color_override("font_color", Color("#aab8bd"))
	center.add_child(footer)

	var right := PanelContainer.new()
	right.custom_minimum_size.x = 340
	right.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(right)
	var right_box := VBoxContainer.new()
	right.add_child(right_box)
	var inspector_title := Label.new()
	inspector_title.text = "INSPECTOR"
	inspector_title.add_theme_font_size_override("font_size", 18)
	right_box.add_child(inspector_title)
	inspector = RichTextLabel.new()
	inspector.fit_content = true
	inspector.bbcode_enabled = true
	inspector.scroll_active = true
	inspector.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_box.add_child(inspector)
	var diag_title := Label.new()
	diag_title.text = "DIAGNOSTICS"
	diag_title.add_theme_font_size_override("font_size", 16)
	right_box.add_child(diag_title)
	diagnostics = RichTextLabel.new()
	diagnostics.bbcode_enabled = true
	diagnostics.custom_minimum_size.y = 190
	diagnostics.scroll_active = true
	right_box.add_child(diagnostics)
	status = Label.new()
	status.text = "Данные загружены из трёх независимых fixtures"
	status.add_theme_color_override("font_color", Color("#8ec9ad"))
	right_box.add_child(status)
	_refresh_diagnostics()

func _add_layer_toggle(parent: HBoxContainer, caption: String, key: String, initial: bool) -> void:
	var check := CheckBox.new()
	check.text = caption
	check.button_pressed = initial
	check.toggled.connect(func(value: bool):
		match key:
			"spaces": show_spaces = value
			"transitions": show_transitions = value
			"objects": show_objects = value
			"landmarks": show_landmarks = value
			"routes": show_routes = value
		map_view.queue_redraw()
	)
	parent.add_child(check)
	layer_checks[key] = check

func _populate_tree() -> void:
	tree.clear()
	var root := tree.create_item()
	_add_tree_group(root, "Quest Locations", "quest_location", quest.get("locations", []), "id")
	_add_tree_group(root, "Places", "place", design.get("places", []), "id")
	_add_tree_group(root, "LevelSpaces", "space", design.get("spaces", []), "id")
	_add_tree_group(root, "Transitions", "transition", design.get("transitions", []), "id")
	_add_tree_group(root, "Routes", "route", design.get("routes", []), "id")
	_add_tree_group(root, "Anchors", "anchor", design.get("anchors", []), "id")
	_add_tree_group(root, "Event Placements", "placement", design.get("event_placements", []), "id")
	_add_tree_group(root, "Landmarks", "landmark", design.get("landmarks", []), "id")

func _add_tree_group(root: TreeItem, title: String, kind: String, values: Variant, id_key: String) -> void:
	var group := tree.create_item(root)
	group.set_text(0, title)
	group.set_selectable(0, false)
	if typeof(values) != TYPE_ARRAY:
		return
	for value: Variant in values:
		if typeof(value) != TYPE_DICTIONARY:
			continue
		var item := tree.create_item(group)
		var identifier := str(value.get(id_key, ""))
		item.set_text(0, "%s  ·  %s" % [str(value.get("name", value.get("role", value.get("kind", "")))), identifier])
		item.set_metadata(0, {"kind": kind, "id": identifier})

func _on_tree_selected() -> void:
	var item := tree.get_selected()
	if item == null:
		return
	var data: Variant = item.get_metadata(0)
	if typeof(data) == TYPE_DICTIONARY:
		_select(str(data.get("kind", "")), str(data.get("id", "")))

func _select(kind: String, identifier: String) -> void:
	selected_kind = kind
	selected_id = identifier
	_refresh_inspector()
	if is_instance_valid(map_view):
		map_view.queue_redraw()

func _refresh_inspector() -> void:
	if inspector == null:
		return
	var data := _find_record(selected_kind, selected_id)
	if data.is_empty():
		inspector.text = "[color=#aab8bd]Выберите элемент в иерархии или на карте.[/color]"
		return
	inspector.text = "[b]%s[/b]\n[color=#8fa3aa]%s[/color]\n\n" % [selected_id, selected_kind.to_upper()]
	for key: String in data:
		inspector.append_text("[color=#9fb2b8]%s[/color]: %s\n" % [key, _format_value(data[key])])
	var physical := _physical_record(selected_kind, selected_id)
	if not physical.is_empty():
		inspector.append_text("\n[b]PHYSICAL DATA[/b]\n")
		for key: String in physical:
			inspector.append_text("[color=#9fb2b8]%s[/color]: %s\n" % [key, _format_value(physical[key])])

func _find_record(kind: String, identifier: String) -> Dictionary:
	var source := {}
	match kind:
		"quest_location": source = quest.get("locations", {})
		"place": source = design.get("places", {})
		"space": source = design.get("spaces", {})
		"transition": source = design.get("transitions", {})
		"route": source = design.get("routes", {})
		"anchor": source = design.get("anchors", {})
		"placement": source = design.get("event_placements", {})
		"landmark": source = design.get("landmarks", {})
	if typeof(source) == TYPE_DICTIONARY:
		var value: Variant = source.get(identifier, {})
		return value if typeof(value) == TYPE_DICTIONARY else {}
	if typeof(source) == TYPE_ARRAY:
		for value: Variant in source:
			if typeof(value) == TYPE_DICTIONARY and str(value.get("id", "")) == identifier:
				return value
	return {}

func _physical_record(kind: String, identifier: String) -> Dictionary:
	match kind:
		"space":
			for value: Variant in layout.get("spaces", []):
				if str(value.get("space_id", "")) == identifier:
					return value
		"transition":
			for value: Variant in layout.get("transitions", []):
				if str(value.get("transition_id", "")) == identifier:
					return value
		"anchor": return layout.get("anchor_positions", {}).get(identifier, {})
		"landmark": return {"position": layout.get("landmark_positions", {}).get(identifier, [])}
	return {}

func _format_value(value: Variant) -> String:
	if typeof(value) == TYPE_DICTIONARY or typeof(value) == TYPE_ARRAY:
		return JSON.stringify(value)
	return str(value)

func draw_map(canvas: Control) -> void:
	var rect := map_view.get_rect()
	canvas.draw_rect(rect, BG, true)
	var spaces: Array = layout.get("spaces", [])
	if spaces.is_empty():
		return
	var bounds := _world_bounds()
	var padding := 70.0
	var fit := minf((rect.size.x - padding * 2.0) / maxf(bounds.size.x, 1.0), (rect.size.y - padding * 2.0) / maxf(bounds.size.y, 1.0))
	map_scale = fit * map_zoom
	map_origin = rect.size * 0.5 - (bounds.position + bounds.size * 0.5) * map_scale + map_pan
	_draw_grid(canvas, rect)
	if show_routes:
		_draw_routes(canvas)
	if show_spaces:
		_draw_spaces(canvas)
	if show_transitions:
		_draw_transitions(canvas)
	if show_landmarks:
		_draw_landmarks(canvas)
	if show_objects:
		_draw_objects(canvas)
	_draw_spawn(canvas)
	if not selected_id.is_empty():
		_draw_selection(canvas)

func _world_to_map(point: Vector2) -> Vector2:
	return map_origin + point * map_scale

func _world_bounds() -> Rect2:
	var result := Rect2()
	var first := true
	for item: Dictionary in layout.get("spaces", []):
		var c := Vector2(float(item.center[0]), float(item.center[2]))
		var s := Vector2(float(item.size[0]), float(item.size[1]))
		var r := Rect2(c - s * 0.5, s)
		result = r if first else result.merge(r)
		first = false
	return result

func _draw_grid(canvas: Control, rect: Rect2) -> void:
	var step := 2.0 * map_scale
	if step < 8.0:
		return
	var start_x := fposmod(map_origin.x, step)
	var start_y := fposmod(map_origin.y, step)
	for x in range(int(rect.size.x / step) + 2):
		var px := start_x + x * step
		canvas.draw_line(Vector2(px, 0), Vector2(px, rect.size.y), GRID, 1.0)
	for y in range(int(rect.size.y / step) + 2):
		var py := start_y + y * step
		canvas.draw_line(Vector2(0, py), Vector2(rect.size.x, py), GRID, 1.0)

func _draw_spaces(canvas) -> void:
	for item: Dictionary in layout.get("spaces", []):
		var id := str(item.space_id)
		var c := Vector2(float(item.center[0]), float(item.center[2]))
		var s := Vector2(float(item.size[0]), float(item.size[1]))
		var top_left := _world_to_map(c - s * 0.5)
		var screen_size := s * map_scale
		var rect := Rect2(top_left, screen_size)
		var fill := SPACE_SELECTED if selected_kind == "space" and selected_id == id else SPACE_FILL
		canvas.draw_rect(rect, fill, true)
		canvas.draw_rect(rect, SPACE_STROKE, false, 2.0)
		var label := id.replace("space_", "")
		canvas.draw_string(ThemeDB.fallback_font, rect.position + Vector2(8, 20), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color.WHITE)

func _draw_transitions(canvas) -> void:
	for t: Dictionary in design.get("transitions", []):
		var physical := _physical_record("transition", str(t.id))
		if physical.is_empty():
			continue
		var from := _port_for(str(t.from_space_id), str(physical.from_side), float(physical.from_offset))
		var to := _port_for(str(t.to_space_id), str(physical.to_side), float(physical.to_offset))
		var color := GATE if not str(t.get("gate_id", "")).is_empty() else TRANSITION
		if selected_kind == "transition" and selected_id == str(t.id):
			color = Color.WHITE
		canvas.draw_line(_world_to_map(from), _world_to_map(to), color, 5.0)
		var mid := _world_to_map((from + to) * 0.5)
		canvas.draw_circle(mid, 5.0, color)

func _port_for(space_id: String, side: String, offset: float) -> Vector2:
	for item: Dictionary in layout.get("spaces", []):
		if str(item.space_id) != space_id:
			continue
		var c := Vector2(float(item.center[0]), float(item.center[2]))
		var s := Vector2(float(item.size[0]), float(item.size[1]))
		match side:
			"north": return c + Vector2(offset, -s.y * 0.5)
			"south": return c + Vector2(offset, s.y * 0.5)
			"east": return c + Vector2(s.x * 0.5, offset)
			"west": return c + Vector2(-s.x * 0.5, offset)
	return Vector2.ZERO

func _draw_routes(canvas) -> void:
	for route: Dictionary in design.get("routes", []):
		var ids: Array = route.get("space_ids", [])
		for i in range(ids.size() - 1):
			var a := _space_center_2d(str(ids[i]))
			var b := _space_center_2d(str(ids[i + 1]))
			if a != Vector2.INF and b != Vector2.INF:
				canvas.draw_line(_world_to_map(a), _world_to_map(b), Color(0.82, 0.72, 0.35, 0.22), 1.5)

func _space_center_2d(id: String) -> Vector2:
	for item: Dictionary in layout.get("spaces", []):
		if str(item.space_id) == id:
			return Vector2(float(item.center[0]), float(item.center[2]))
	return Vector2.INF

func _draw_objects(canvas) -> void:
	for id: String in layout.get("anchor_positions", {}):
		var p: Dictionary = layout.anchor_positions[id]
		var world := Vector2(float(p.position[0]), float(p.position[2]))
		var screen := _world_to_map(world)
		var color := Color.WHITE if selected_kind == "anchor" and selected_id == id else OBJECT
		canvas.draw_circle(screen, 6.0, color)
		canvas.draw_string(ThemeDB.fallback_font, screen + Vector2(8, -5), id, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, color)

func _draw_landmarks(canvas) -> void:
	for id: String in layout.get("landmark_positions", {}):
		var p: Array = layout.landmark_positions[id]
		var screen := _world_to_map(Vector2(float(p[0]), float(p[2])))
		canvas.draw_colored_polygon(PackedVector2Array([screen + Vector2(0, -8), screen + Vector2(8, 0), screen + Vector2(0, 8), screen + Vector2(-8, 0)]), LANDMARK)
		canvas.draw_string(ThemeDB.fallback_font, screen + Vector2(10, 4), id, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, LANDMARK)

func _draw_spawn(canvas) -> void:
	var spawn: Array = layout.get("player_spawn", [0.0, 0.95, 0.0])
	var p := _world_to_map(Vector2(float(spawn[0]), float(spawn[2])))
	canvas.draw_circle(p, 8.0, Color("#69d3a2"))
	canvas.draw_arc(p, 13.0, 0.0, TAU, 24, Color("#69d3a2"), 2.0)
	canvas.draw_string(ThemeDB.fallback_font, p + Vector2(12, 4), "PLAYER SPAWN", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("#69d3a2"))

func _draw_selection(canvas) -> void:
	if selected_kind == "space":
		for item: Dictionary in layout.get("spaces", []):
			if str(item.space_id) == selected_id:
				var c := Vector2(float(item.center[0]), float(item.center[2]))
				var s := Vector2(float(item.size[0]), float(item.size[1]))
				canvas.draw_rect(Rect2(_world_to_map(c - s * 0.5), s * map_scale).grow(4), Color.WHITE, false, 3.0)

func _on_map_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			map_zoom = minf(3.0, map_zoom * 1.15)
			map_view.queue_redraw()
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			map_zoom = maxf(0.35, map_zoom / 1.15)
			map_view.queue_redraw()
		elif event.button_index == MOUSE_BUTTON_MIDDLE:
			dragging = event.pressed
			last_mouse = event.position
		elif event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			_pick_map_element(event.position)
	elif event is InputEventMouseMotion and dragging:
		map_pan += event.position - last_mouse
		last_mouse = event.position
		map_view.queue_redraw()

func _pick_map_element(point: Vector2) -> void:
	var best_id := ""
	var best_kind := ""
	var best_distance := 18.0
	for item: Dictionary in layout.get("spaces", []):
		var c := Vector2(float(item.center[0]), float(item.center[2]))
		var s := Vector2(float(item.size[0]), float(item.size[1]))
		var r := Rect2(_world_to_map(c - s * 0.5), s * map_scale)
		if r.has_point(point):
			best_id = str(item.space_id)
			best_kind = "space"
	for id: String in layout.get("anchor_positions", {}):
		var p: Dictionary = layout.anchor_positions[id]
		var d := point.distance_to(_world_to_map(Vector2(float(p.position[0]), float(p.position[2]))))
		if d < best_distance:
			best_distance = d
			best_id = id
			best_kind = "anchor"
	for id: String in layout.get("landmark_positions", {}):
		var p: Array = layout.landmark_positions[id]
		var d := point.distance_to(_world_to_map(Vector2(float(p[0]), float(p[2]))))
		if d < best_distance:
			best_distance = d
			best_id = id
			best_kind = "landmark"
	if not best_id.is_empty():
		_select(best_kind, best_id)

func _refresh_diagnostics() -> void:
	if diagnostics == null:
		return
	var lines: Array[String] = []
	var spawn: Array = layout.get("player_spawn", [])
	var start_id := str(layout.get("start_space_id", ""))
	var start := _physical_record("space", start_id)
	if start.is_empty():
		lines.append("[color=#e58b78]ERROR[/color] Стартовое пространство отсутствует.")
	elif spawn.size() == 3:
		var c: Array = start.center
		var s: Array = start.size
		var inside := absf(float(spawn[0]) - float(c[0])) <= float(s[0]) * 0.5 - 0.35 and absf(float(spawn[2]) - float(c[2])) <= float(s[1]) * 0.5 - 0.35
		lines.append(("[color=#8ec9ad]OK[/color]" if inside else "[color=#e58b78]ERROR[/color]") + " Spawn внутри стартового пространства: %s" % str(inside))
		if inside:
			var near_transition := false
			for t: Dictionary in design.get("transitions", []):
				if str(t.from_space_id) == start_id or str(t.to_space_id) == start_id:
					near_transition = true
			lines.append(("[color=#8ec9ad]OK[/color]" if near_transition else "[color=#e58b78]ERROR[/color]") + " У стартового пространства есть переход: %s" % str(near_transition))
	lines.append("LevelSpaces: %d" % design.get("spaces", []).size())
	lines.append("Transitions: %d" % design.get("transitions", []).size())
	lines.append("Routes: %d" % design.get("routes", []).size())
	lines.append("Anchors: %d" % design.get("anchors", []).size())
	lines.append("Event placements: %d" % design.get("event_placements", []).size())
	diagnostics.text = "\n".join(lines)
