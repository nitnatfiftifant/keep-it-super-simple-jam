extends Control

const LevelModelScript = preload("res://abstract_level/model/level_model.gd")
const TextSessionScript = preload("res://abstract_level/simulation/text_session.gd")
const ConditionEvaluatorScript = preload("res://abstract_level/model/condition_evaluator.gd")
const ActionExecutorScript = preload("res://abstract_level/model/action_executor.gd")
const LevelValidatorScript = preload("res://abstract_level/validation/level_validator.gd")
const LevelMetricsAnalyzerScript = preload("res://abstract_level/analysis/level_metrics_analyzer.gd")
const ActionCardScene = preload("res://workbench/action_card.tscn")

const FIXTURES := [
	{"label": "БАЗА · Клиника", "path": "res://tests/fixtures/sample_clinic.json"},
	{"label": "БАЗА · Клиника с необязательной веткой", "path": "res://tests/fixtures/optional_branch_sample.json"},
	{"label": "БАЗА · Миссия без локаций", "path": "res://tests/fixtures/mission_only_sample.json"},
	{"label": "ЭТАЛОН · System Shock 2 · Engineering Deck", "path": "res://tests/fixtures/system_shock_2_engineering.json"},
	{"label": "ЭТАЛОН · Prey · Break Out", "path": "res://tests/fixtures/prey_break_out.json"},
	{"label": "ЭТАЛОН · Alien: Isolation · San Cristobal", "path": "res://tests/fixtures/alien_isolation_san_cristobal.json"},
	{"label": "ЭТАЛОН · Silent Hill 3 · Church / Tarot Door", "path": "res://tests/fixtures/silent_hill_3_church_tarot.json"},
	{"label": "ЭТАЛОН · Skyrim · The Forsworn Conspiracy", "path": "res://tests/fixtures/skyrim_forsworn_conspiracy.json"},
	{"label": "SURVIVAL · RE1 Remake · Особняк", "path": "res://tests/fixtures/re1_remake_mansion.json"},
	{"label": "SURVIVAL · RE2 Remake · Полицейский участок", "path": "res://tests/fixtures/re2r_rpd.json"},
	{"label": "SURVIVAL · RE3 Nemesis · Часовая башня и госпиталь", "path": "res://tests/fixtures/re3_nemesis_clock_hospital.json"},
	{"label": "SURVIVAL · Dino Crisis · Исследовательский комплекс", "path": "res://tests/fixtures/dino_crisis_facility.json"},
	{"label": "SURVIVAL · Parasite Eve · Carnegie Hall", "path": "res://tests/fixtures/parasite_eve_day1.json"},
	{"label": "SURVIVAL · Parasite Eve II · Akropolis / Dryfield / Shelter", "path": "res://tests/fixtures/parasite_eve_2_route.json"},
	{"label": "SURVIVAL · Requiem · Care Center (Grace)", "path": "res://tests/fixtures/re9_grace_care_center.json"},
	{"label": "SURVIVAL · Requiem · Basement (Grace)", "path": "res://tests/fixtures/re9_grace_basement.json"}
]

const COLOR_ACCENT := "#83C8F4"
const COLOR_ACCENT_SOFT := "#A8C8E2"
const COLOR_TEXT := "#E4EAF2"
const COLOR_MUTED := "#91A0B2"
const COLOR_OK := "#82D6A4"
const COLOR_WARN := "#E8BD70"
const COLOR_ERROR := "#F08080"
const COLOR_PURPLE := "#C2A3F2"

var _model: LevelModel
var _session: TextSession
var _survival_model: SurvivalModel
var _fixture_picker: OptionButton
var _status_label: Label
var _board: GraphEdit
var _inspector_text: RichTextLabel
var _state_view: RichTextLabel
var _survival_view: RichTextLabel
var _action_list: VBoxContainer
var _context_action_list: VBoxContainer
var _history_view: RichTextLabel
var _validation_output: RichTextLabel
var _validation_progress_label: Label
var _validation_progress: ProgressBar
var _cancel_validation_button: Button
var _route_picker: OptionButton
var _scenario_info: Label
var _analytics_tab: Control

var _selected_id := ""
var _selected_type := ""
var _demo_routes: Array = []
var _history: Array[String] = []
var _history_cursor := 0
var _finished := false
var _board_model_id := ""
var _validation_running := false
var _validation_cancel_requested := false

func _ready() -> void:
	_build_interface()
	_start_session(0)

func _build_interface() -> void:
	%Title.text = "LEVEL WORKBENCH · %d СЦЕНАРИЕВ" % FIXTURES.size()
	_fixture_picker = %FixturePicker
	_status_label = %StatusLabel
	_board = %Board
	_inspector_text = %InspectorText
	_state_view = %StateView
	_survival_view = %SurvivalView
	# Label не поддерживает BBCode. Для форматируемого содержимого используем RichTextLabel.
	_inspector_text.bbcode_enabled = true
	_state_view.bbcode_enabled = true
	_survival_view.bbcode_enabled = true
	_action_list = %ActionList
	_context_action_list = %ContextActionList
	_history_view = %HistoryView
	_history_view.bbcode_enabled = true
	_history_view.scroll_following = true
	_validation_output = %ValidationOutput
	_validation_output.bbcode_enabled = true
	_validation_progress_label = %ValidationProgressLabel
	_validation_progress = %ValidationProgress
	_cancel_validation_button = %CancelValidationButton
	_route_picker = %RoutePicker
	_scenario_info = %ScenarioInfo

	var tabs: TabContainer = %InspectorTabs
	tabs.set_tab_title(0, "Элемент")
	tabs.set_tab_title(1, "Состояние")
	tabs.set_tab_title(2, "Выживание")
	tabs.set_tab_title(3, "Аналитика")
	tabs.set_tab_title(4, "Топология")
	_analytics_tab = tabs.get_node("AnalyticsTab") as Control

	for fixture: Dictionary in FIXTURES:
		_fixture_picker.add_item(str(fixture["label"]))

	_fixture_picker.item_selected.connect(_start_session)
	%NewSessionButton.pressed.connect(_reset_session)
	%ValidateButton.pressed.connect(_validate_model)
	%ValidateAllButton.pressed.connect(_validate_all_fixtures)
	%RunDemoButton.pressed.connect(_run_demo)
	%CancelValidationButton.pressed.connect(_cancel_validation)
	_cancel_validation_button.disabled = true
	_board.node_selected.connect(_on_graph_node_selected)
	_board.connection_request.connect(_on_board_connection_request)
	_board.disconnection_request.connect(_on_board_disconnection_request)

func _start_session(index: int) -> void:
	var safe_index := clampi(index, 0, FIXTURES.size() - 1)
	var fixture_path := str(FIXTURES[safe_index]["path"])
	if not FileAccess.file_exists(fixture_path):
		_append_notice("Не найден файл сценария: %s" % fixture_path)
		return

	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(fixture_path))
	if typeof(parsed) != TYPE_DICTIONARY:
		_append_notice("Не удалось прочитать JSON сценария: %s" % fixture_path)
		return

	var root_data: Dictionary = parsed
	_demo_routes = root_data.get("demo_routes", []) if typeof(root_data.get("demo_routes", [])) == TYPE_ARRAY else []
	if _demo_routes.is_empty():
		var commands: Variant = root_data.get("demo_commands", [])
		if typeof(commands) == TYPE_ARRAY and not commands.is_empty():
			_demo_routes = [{"label": "Основной маршрут", "commands": commands}]

	_route_picker.clear()
	for route_value: Variant in _demo_routes:
		if typeof(route_value) == TYPE_DICTIONARY:
			_route_picker.add_item(str(route_value.get("label", "Маршрут %d" % (_route_picker.get_item_count() + 1))))
	_route_picker.disabled = _route_picker.get_item_count() == 0
	if _route_picker.get_item_count() > 0:
		_route_picker.select(0)

	_model = LevelModelScript.from_dictionary(root_data)
	_session = TextSessionScript.new(_model)
	_survival_model = _model.survival
	_finished = false
	_history.clear()
	_history_cursor = 0
	_history_view.clear()
	_validation_output.clear()
	if _analytics_tab != null:
		_analytics_tab.call("clear_analysis", "Сначала выполните проверку уровня.")
	_selected_type = "location"
	_selected_id = _model.start_location_id

	_scenario_info.text = "%s  ·  %d локаций  ·  %d сущностей  ·  %d действий" % [
		str(_model.metadata.get("benchmark_game", "Базовый тест")),
		_model.locations.size(), _model.entities.size(), _model.actions.size()
	]
	_scenario_info.tooltip_text = str(_model.metadata.get("summary", ""))
	_record_event("Новая сессия: %s" % _model.display_name)
	_refresh_all()

func _reset_session() -> void:
	_start_session(_fixture_picker.selected)

func _refresh_all() -> void:
	if _model == null or _session == null:
		return
	_refresh_status()
	_refresh_board()
	_refresh_inspector()
	_refresh_context_actions()
	_refresh_actions()
	_refresh_state()
	_refresh_survival()

func _refresh_status() -> void:
	_finished = _is_goal_complete()
	if _finished:
		_status_label.text = "ЦЕЛЬ ДОСТИГНУТА"
		_status_label.modulate = Color(0.45, 0.9, 0.58)
	else:
		_status_label.text = "СЕССИЯ АКТИВНА"
		_status_label.modulate = Color(0.9, 0.78, 0.42)

func _is_goal_complete() -> bool:
	if _model.goal_entity_ids.is_empty():
		return false
	var count := 0
	for goal_id: String in _model.goal_entity_ids:
		if bool(_session.state.completed_tasks.get(goal_id, false)):
			count += 1
	return count > 0 if _model.goal_mode == "ANY" else count == _model.goal_entity_ids.size()

func _refresh_board() -> void:
	if _model.locations.is_empty():
		if _board_model_id != _model.level_id:
			_board.clear_connections()
			for child in _board.get_children():
				if child is GraphNode:
					_board.remove_child(child)
					child.queue_free()
			_board_model_id = _model.level_id
		%BoardTitle.text = "В СЦЕНАРИИ НЕТ ЛОКАЦИЙ"
		return

	%BoardTitle.text = "СХЕМА ЛОКАЦИЙ"
	if _board_model_id == _model.level_id:
		for location_id: String in _model.locations.keys():
			var existing_node := _board.get_node_or_null("loc_" + location_id) as GraphNode
			if existing_node != null:
				_update_location_node(existing_node, location_id)
				existing_node.selected = _selected_type == "location" and location_id == _selected_id
		return

	_board.clear_connections()
	for child in _board.get_children():
		if child is GraphNode:
			_board.remove_child(child)
			child.queue_free()
	_board.zoom = 1.0
	_board.scroll_offset = Vector2.ZERO

	var depths := _calculate_location_depths()
	var columns: Dictionary = {}
	for location_id: String in _model.locations.keys():
		var depth := int(depths.get(location_id, 0))
		if not columns.has(depth):
			columns[depth] = []
		columns[depth].append(location_id)

	var location_nodes: Dictionary = {}
	var sorted_depths: Array = columns.keys()
	sorted_depths.sort()
	for depth_value: Variant in sorted_depths:
		var ids: Array = columns[depth_value]
		ids.sort_custom(func(a: String, b: String) -> bool:
			return _location_name(a).naturalcasecmp_to(_location_name(b)) < 0
		)
		var y_offset := 50.0
		for location_id_value: Variant in ids:
			var location_id := str(location_id_value)
			var graph_node := _create_location_node(location_id)
			_board.add_child(graph_node)
			graph_node.position_offset = Vector2(50 + int(depth_value) * 330, y_offset)
			graph_node.selected = location_id == _focused_location_id()
			location_nodes[location_id] = graph_node
			y_offset += _estimate_location_node_height(location_id) + 48.0

	var connected_pairs: Dictionary = {}
	for from_id: String in _model.locations.keys():
		var location: Dictionary = _model.get_location(from_id)
		for raw_connection: Variant in location.get("connections", []):
			var connection: Dictionary = raw_connection if typeof(raw_connection) == TYPE_DICTIONARY else {"to": str(raw_connection)}
			var to_id := str(connection.get("to", ""))
			if not location_nodes.has(to_id) or from_id == to_id:
				continue
			var pair := [from_id, to_id]
			pair.sort()
			var key := "%s|%s" % [pair[0], pair[1]]
			if connected_pairs.has(key):
				continue
			connected_pairs[key] = true
			_board.connect_node("loc_" + from_id, 0, "loc_" + to_id, 0)

	_board_model_id = _model.level_id

func _estimate_location_node_height(location_id: String) -> float:
	var entity_count := 0
	for entity_id: String in _model.entities.keys():
		if str(_model.get_entity(entity_id).get("location_id", "")) == location_id:
			entity_count += 1
	return 112.0 + entity_count * 25.0

func _focused_location_id() -> String:
	match _selected_type:
		"entity":
			return str(_model.get_entity(_selected_id).get("location_id", ""))
		"action":
			return str(_model.get_action(_selected_id).get("location_id", ""))
		_:
			return _selected_id

func _calculate_location_depths() -> Dictionary:
	var depths: Dictionary = {}
	var start := _model.start_location_id
	if not _model.locations.has(start):
		start = str(_model.locations.keys()[0])
	depths[start] = 0
	var queue: Array[String] = [start]
	var cursor := 0
	while cursor < queue.size():
		var current := queue[cursor]
		cursor += 1
		var location: Dictionary = _model.get_location(current)
		for raw_connection: Variant in location.get("connections", []):
			var connection: Dictionary = raw_connection if typeof(raw_connection) == TYPE_DICTIONARY else {"to": str(raw_connection)}
			var target := str(connection.get("to", ""))
			if _model.locations.has(target) and not depths.has(target):
				depths[target] = int(depths[current]) + 1
				queue.append(target)
	var max_depth := 0
	for value: Variant in depths.values():
		max_depth = maxi(max_depth, int(value))
	var unvisited: Array = []
	for location_id: String in _model.locations.keys():
		if not depths.has(location_id):
			unvisited.append(location_id)
	unvisited.sort()
	for location_id_value: Variant in unvisited:
		max_depth += 1
		depths[str(location_id_value)] = max_depth
	return depths

func _create_location_node(location_id: String) -> GraphNode:
	var location: Dictionary = _model.get_location(location_id)
	var node := GraphNode.new()
	node.name = "loc_" + location_id
	node.title = _location_name(location_id)
	node.tooltip_text = str(location.get("description", ""))
	node.custom_minimum_size = Vector2(240, 0)
	node.resizable = false
	node.selectable = true

	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 3)
	node.add_child(content)

	var state_label := Label.new()
	state_label.add_theme_font_size_override("font_size", 9)
	content.add_child(state_label)

	var entities: Array[String] = []
	for entity_id: String in _model.entities.keys():
		var entity: Dictionary = _model.get_entity(entity_id)
		if str(entity.get("location_id", "")) == location_id:
			entities.append(entity_id)
	entities.sort_custom(func(a: String, b: String) -> bool:
		return _entity_name(a).naturalcasecmp_to(_entity_name(b)) < 0
	)

	if entities.is_empty():
		var no_entities := Label.new()
		no_entities.text = "Нет размещённых сущностей"
		no_entities.add_theme_font_size_override("font_size", 9)
		no_entities.modulate = Color(0.65, 0.65, 0.65)
		content.add_child(no_entities)
	else:
		for entity_id: String in entities:
			var entity: Dictionary = _model.get_entity(entity_id)
			var entity_button := Button.new()
			entity_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
			entity_button.flat = true
			entity_button.focus_mode = Control.FOCUS_NONE
			entity_button.add_theme_font_size_override("font_size", 10)
			entity_button.tooltip_text = "%s · %s" % [str(entity.get("type", "сущность")), entity_id]
			entity_button.set_meta("entity_id", entity_id)
			entity_button.pressed.connect(_select_entity.bind(entity_id))
			content.add_child(entity_button)

	_update_location_node(node, location_id)
	node.set_slot(0, true, 0, Color(0.55, 0.72, 0.92), true, 0, Color(0.55, 0.72, 0.92))
	return node

func _update_location_node(node: GraphNode, location_id: String) -> void:
	var content := node.get_child(0) as VBoxContainer
	if content == null or content.get_child_count() == 0:
		return
	var state_label := content.get_child(0) as Label
	var visited := bool(_session.state.visited_locations.get(location_id, false))
	var is_current := _session.state.current_location == location_id
	state_label.text = "ТЕКУЩАЯ ЛОКАЦИЯ" if is_current else ("ПОСЕЩЕНА" if visited else "НЕ ПОСЕЩЕНА")
	state_label.modulate = Color(COLOR_ACCENT) if is_current else (Color(COLOR_OK) if visited else Color(COLOR_MUTED))
	for index in range(1, content.get_child_count()):
		var entity_button := content.get_child(index) as Button
		if entity_button == null:
			continue
		var entity_id := str(entity_button.get_meta("entity_id", ""))
		var entity: Dictionary = _model.get_entity(entity_id)
		var completed := bool(_session.state.completed_tasks.get(entity_id, false))
		entity_button.text = ("✓ " if completed else _entity_marker(entity)) + _entity_name(entity_id)
		var entity_color := COLOR_TEXT
		if completed:
			entity_color = COLOR_OK
		else:
			match str(entity.get("type", "")):
				"gate": entity_color = COLOR_PURPLE
				"item_key": entity_color = COLOR_WARN
				"objective", "task": entity_color = COLOR_ACCENT
				"puzzle", "mechanism": entity_color = COLOR_ACCENT_SOFT
				_: entity_color = COLOR_TEXT
		entity_button.add_theme_color_override("font_color", Color(entity_color))
		entity_button.add_theme_color_override("font_hover_color", Color("#FFFFFF"))
		entity_button.add_theme_color_override("font_pressed_color", Color("#B4DDF8"))

func _entity_marker(entity: Dictionary) -> String:
	match str(entity.get("type", "")):
		"gate": return "ЗАМОК · "
		"item_key": return "КЛЮЧ · "
		"item_tool": return "ИНСТРУМЕНТ · "
		"objective": return "ЦЕЛЬ · "
		"mechanism": return "МЕХАНИЗМ · "
		_: return "ПРЕДМЕТ · "

func _on_board_connection_request(_from_node: StringName, _from_port: int, _to_node: StringName, _to_port: int) -> void:
	_append_notice("Связи схемы доступны только для просмотра. Изменяйте connections в модели уровня.")

func _on_board_disconnection_request(_from_node: StringName, _from_port: int, _to_node: StringName, _to_port: int) -> void:
	_append_notice("Связи схемы доступны только для просмотра. Изменяйте connections в модели уровня.")

func _on_graph_node_selected(node: Node) -> void:
	if not node.name.begins_with("loc_"):
		return
	_selected_type = "location"
	_selected_id = node.name.trim_prefix("loc_")
	_refresh_inspector()
	_refresh_context_actions()
	_refresh_actions()

func _select_entity(entity_id: String) -> void:
	_selected_type = "entity"
	_selected_id = entity_id
	_refresh_inspector()
	_refresh_context_actions()
	_refresh_actions()
	%InspectorTabs.current_tab = 0

func _refresh_inspector() -> void:
	if _selected_id.is_empty():
		_inspector_text.text = "[color=%s][b]ИНСПЕКТОР[/b][/color]\n[color=%s]Выберите локацию, сущность или действие на схеме.[/color]" % [COLOR_ACCENT, COLOR_MUTED]
		return

	if _selected_type == "action":
		var action: Dictionary = _model.get_action(_selected_id)
		_inspector_text.text = "[color=%s][b]%s[/b][/color]\n[color=%s]ДЕЙСТВИЕ · %s[/color]\n\n[color=%s]Тип[/color]\n[color=%s]%s[/color]\n\n[color=%s]Цель[/color]  [color=%s]%s[/color]\n[color=%s]Предмет[/color]  [color=%s]%s[/color]\n[color=%s]Локация[/color]  [color=%s]%s[/color]\n[color=%s]Сегмент[/color]  [color=%s]%s[/color]\n\n[color=%s][b]УСЛОВИЯ[/b][/color]\n%s\n\n[color=%s][b]ЭФФЕКТЫ[/b][/color]\n%s" % [
			COLOR_ACCENT, _bb(str(action.get("name", _selected_id))),
			COLOR_MUTED, _bb(_selected_id),
			COLOR_MUTED, COLOR_TEXT, _bb(str(action.get("verb", ""))),
			COLOR_MUTED, COLOR_TEXT, _bb(_entity_name(str(action.get("target_id", "")))),
			COLOR_MUTED, COLOR_TEXT, _bb(_entity_name(str(action.get("item_id", "")))),
			COLOR_MUTED, COLOR_TEXT, _bb(_location_name(str(action.get("location_id", "")))),
			COLOR_MUTED, COLOR_TEXT, _bb(str(action.get("segment_id", "не задан"))),
			COLOR_ACCENT_SOFT, _format_condition(action.get("prerequisite", {})),
			COLOR_ACCENT_SOFT, _format_effects(action.get("effects", []))
		]
		return

	if _selected_type == "entity":
		var entity: Dictionary = _model.get_entity(_selected_id)
		if entity.is_empty():
			_inspector_text.text = "[color=%s]Сущность не найдена.[/color]" % COLOR_ERROR
			return
		var known := _session.state.is_entity_revealed(_selected_id)
		var completed := bool(_session.state.completed_tasks.get(_selected_id, false))
		var known_color := COLOR_OK if known else COLOR_WARN
		var completed_color := COLOR_OK if completed else COLOR_MUTED
		_inspector_text.text = "[color=%s][b]%s[/b][/color]\n[color=%s]СУЩНОСТЬ · %s[/color]\n\n[color=%s]Тип[/color]  [color=%s]%s[/color]\n[color=%s]Описание[/color]\n[color=%s]%s[/color]\n\n[color=%s]Размещение[/color]  [color=%s]%s[/color]\n[color=%s]Состояние[/color]  [color=%s]%s[/color]\n[color=%s]Обнаружена[/color]  [color=%s]%s[/color]\n[color=%s]Цель выполнена[/color]  [color=%s]%s[/color]" % [
			COLOR_ACCENT, _bb(_entity_name(_selected_id)),
			COLOR_MUTED, _bb(_selected_id),
			COLOR_MUTED, COLOR_TEXT, _bb(str(entity.get("type", "сущность"))),
			COLOR_MUTED, COLOR_TEXT, _bb(str(entity.get("description", "Описание отсутствует."))),
			COLOR_MUTED, COLOR_TEXT, _bb(_location_name(str(entity.get("location_id", "")))),
			COLOR_MUTED, COLOR_TEXT, _bb(str(_session.state.entity_states.get(_selected_id, "обычное"))),
			COLOR_MUTED, known_color, "да" if known else "нет",
			COLOR_MUTED, completed_color, "да" if completed else "нет"
		]
		return

	var location: Dictionary = _model.get_location(_selected_id)
	var visited := bool(_session.state.visited_locations.get(_selected_id, false))
	var connected: Array[String] = []
	for raw_connection: Variant in location.get("connections", []):
		var connection: Dictionary = raw_connection if typeof(raw_connection) == TYPE_DICTIONARY else {"to": str(raw_connection)}
		var destination := str(connection.get("to", ""))
		var gate_id := str(connection.get("gate_id", ""))
		var suffix := ""
		if not gate_id.is_empty():
			var gate_open := _session.state.is_gate_open(gate_id)
			var gate_color := COLOR_OK if gate_open else COLOR_WARN
			var gate_state := "открыт" if gate_open else "закрыт"
			suffix = "  [color=%s]· %s (%s)[/color]" % [gate_color, _bb(_entity_name(gate_id)), gate_state]
		connected.append("[color=%s]→[/color] [color=%s]%s[/color]%s" % [COLOR_ACCENT, COLOR_TEXT, _bb(_location_name(destination)), suffix])
	var visited_color := COLOR_OK if visited else COLOR_MUTED
	_inspector_text.text = "[color=%s][b]%s[/b][/color]\n[color=%s]ЛОКАЦИЯ · %s[/color]\n\n[color=%s]%s[/color]\n\n[color=%s]Состояние[/color]  [color=%s]%s[/color]\n\n[color=%s][b]ПЕРЕХОДЫ[/b][/color]\n%s" % [
		COLOR_ACCENT, _bb(_location_name(_selected_id)),
		COLOR_MUTED, _bb(_selected_id),
		COLOR_TEXT, _bb(str(location.get("description", "Описание отсутствует."))),
		COLOR_MUTED, visited_color, "посещена" if visited else "не посещена",
		COLOR_ACCENT_SOFT, "\n".join(connected) if not connected.is_empty() else "[color=%s]Нет переходов.[/color]" % COLOR_MUTED
	]

func _refresh_context_actions() -> void:
	for child in _context_action_list.get_children():
		_context_action_list.remove_child(child)
		child.queue_free()

	if _selected_type == "entity":
		var entity: Dictionary = _model.get_entity(_selected_id)
		if entity.is_empty():
			return
		var entity_location := str(entity.get("location_id", ""))
		var globally_inspectable := bool(entity.get("globally_inspectable", false))
		var can_inspect := (entity_location.is_empty() and globally_inspectable) or (not entity_location.is_empty() and entity_location == _session.state.current_location)
		if not bool(entity.get("visible", true)) and not globally_inspectable:
			can_inspect = false
		var inspect_button := Button.new()
		inspect_button.text = "Осмотреть сущность" if not _session.state.is_entity_revealed(_selected_id) else "Сущность уже обнаружена"
		inspect_button.add_theme_color_override("font_color", Color(COLOR_ACCENT))
		inspect_button.disabled = not can_inspect or _session.state.is_entity_revealed(_selected_id) or _finished
		inspect_button.pressed.connect(_inspect_selected_entity)
		_context_action_list.add_child(inspect_button)
		if not can_inspect and not _session.state.is_entity_revealed(_selected_id):
			var hint := Label.new()
			hint.text = "Осмотр доступен только в текущей локации."
			hint.modulate = Color(COLOR_WARN)
			hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			_context_action_list.add_child(hint)
		return

	if _selected_type == "location":
		var current_location := _session.state.current_location
		var connection := _model.get_connection(current_location, _selected_id)
		if _selected_id != current_location and not connection.is_empty():
			var gate_id := str(connection.get("gate_id", ""))
			var can_move := gate_id.is_empty() or _session.state.is_gate_open(gate_id)
			var move_button := Button.new()
			move_button.text = "Перейти сюда: %s" % _location_name(_selected_id)
			move_button.add_theme_color_override("font_color", Color(COLOR_OK))
			move_button.disabled = not can_move or _finished
			move_button.pressed.connect(_move_to_location.bind(_selected_id))
			_context_action_list.add_child(move_button)
			if not can_move:
				var gate_hint := Label.new()
				gate_hint.text = "Переход закрыт: %s" % _entity_name(gate_id)
				gate_hint.modulate = Color(COLOR_WARN)
				_context_action_list.add_child(gate_hint)
		elif _selected_id == current_location:
			var location: Dictionary = _model.get_location(_selected_id)
			for raw_connection: Variant in location.get("connections", []):
				var edge: Dictionary = raw_connection if typeof(raw_connection) == TYPE_DICTIONARY else {"to": str(raw_connection)}
				var destination := str(edge.get("to", ""))
				if not _model.locations.has(destination):
					continue
				var gate_id := str(edge.get("gate_id", ""))
				var can_move := gate_id.is_empty() or _session.state.is_gate_open(gate_id)
				var move_button := Button.new()
				move_button.text = "Перейти: %s" % _location_name(destination)
				move_button.add_theme_color_override("font_color", Color(COLOR_OK))
				move_button.disabled = not can_move or _finished
				move_button.pressed.connect(_move_to_location.bind(destination))
				_context_action_list.add_child(move_button)
		if _context_action_list.get_child_count() == 0:
			var hint := Label.new()
			hint.text = "Нет доступных переходов из текущей локации."
			_context_action_list.add_child(hint)

func _inspect_selected_entity() -> void:
	if _session == null or _finished or _selected_type != "entity":
		return
	var before: Dictionary = _session.state.to_dictionary()
	var result: Dictionary = _session._inspect(_selected_id)
	var changes := _describe_state_changes(before, _session.state.to_dictionary())
	_record_interaction("Осмотреть: %s" % _entity_name(_selected_id), result, changes)
	_refresh_all()

func _move_to_location(location_id: String) -> void:
	if _session == null or _finished:
		return
	var before: Dictionary = _session.state.to_dictionary()
	var result: Dictionary = _session._move(location_id)
	var changes := _describe_state_changes(before, _session.state.to_dictionary())
	_record_interaction("Переход: %s" % _location_name(location_id), result, changes)
	if bool(result.get("ok", false)):
		_selected_type = "location"
		_selected_id = location_id
	_refresh_all()

func _refresh_actions() -> void:
	var empty_label: Label = _action_list.get_node("EmptyActionsLabel")
	for child in _action_list.get_children():
		if child != empty_label:
			_action_list.remove_child(child)
			child.queue_free()

	var selected_location := _session.state.current_location
	match _selected_type:
		"location":
			selected_location = _selected_id
		"entity":
			selected_location = str(_model.get_entity(_selected_id).get("location_id", selected_location))
		"action":
			selected_location = str(_model.get_action(_selected_id).get("location_id", selected_location))
	if selected_location.is_empty():
		selected_location = _session.state.current_location

	var ids: Array[String] = []
	for action_id: String in _model.actions.keys():
		var action: Dictionary = _model.get_action(action_id)
		var action_location := str(action.get("location_id", ""))
		var target := str(action.get("target_id", ""))
		var matches := action_location.is_empty() or action_location == selected_location
		if _selected_type == "entity" and target == _selected_id:
			matches = true
		if matches:
			ids.append(action_id)
	ids.sort()

	empty_label.visible = ids.is_empty()
	for action_id in ids:
		var action: Dictionary = _model.get_action(action_id)
		var status := _action_status(action_id, action)
		var card := ActionCardScene.instantiate()
		_action_list.add_child(card)
		var name_label: Button = card.get_node("Column/ActionRow/ActionName")
		var run_button: Button = card.get_node("Column/ActionRow/ExecuteButton")
		var option_picker: OptionButton = card.get_node("Column/OptionPicker")
		var detail: Label = card.get_node("Column/DetailLabel")
		var meta: Label = card.get_node("Column/MetaLabel")
		name_label.text = str(action.get("name", action_id))
		name_label.flat = true
		name_label.alignment = HORIZONTAL_ALIGNMENT_LEFT
		name_label.add_theme_color_override("font_color", Color("#83C8F4"))
		name_label.add_theme_color_override("font_hover_color", Color("#B4DDF8"))
		name_label.add_theme_color_override("font_pressed_color", Color("#E4EAF2"))
		name_label.tooltip_text = "Показать условия и эффекты действия"
		name_label.pressed.connect(_select_action.bind(action_id))
		var is_solve := str(action.get("verb", "")) == "solve"
		var options: Array = action.get("allowed_options", [])
		option_picker.clear()
		option_picker.visible = is_solve and not options.is_empty()
		for option_value: Variant in options:
			option_picker.add_item(str(option_value))
		run_button.text = "Решить" if is_solve else "Выполнить"
		var run_color := COLOR_PURPLE if is_solve else COLOR_OK
		run_button.add_theme_color_override("font_color", Color(run_color))
		run_button.disabled = not bool(status["ok"]) or _finished or (is_solve and options.is_empty())
		if is_solve and options.is_empty():
			run_button.text = "Нет вариантов"
		run_button.pressed.connect(_on_action_card_pressed.bind(action_id, option_picker))
		detail.text = "Доступно" if status["ok"] else str(status["reason"])
		detail.modulate = Color(0.55, 0.85, 0.62) if status["ok"] else Color(0.92, 0.62, 0.48)
		meta.text = "Сегмент: %s" % str(action.get("segment_id", "не задан"))
		meta.modulate = Color("#91A0B2")

func _action_status(action_id: String, action: Dictionary) -> Dictionary:
	if bool(action.get("one_shot", true)) and bool(_session.state.completed_actions.get(action_id, false)):
		return {"ok": false, "reason": "Уже выполнено."}
	var required_location := str(action.get("location_id", ""))
	if not required_location.is_empty() and _session.state.current_location != required_location:
		return {"ok": false, "reason": "Нужна локация: %s." % _location_name(required_location)}
	if str(action.get("verb", "")) == "use":
		var required_item := str(action.get("item_id", ""))
		if required_item.is_empty() or not _session.state.has_item(required_item):
			return {"ok": false, "reason": "Нет предмета: %s." % _entity_name(required_item)}
	var condition := ConditionEvaluatorScript.evaluate(action.get("prerequisite", {}), _session.state, _model)
	if not bool(condition.get("ok", false)):
		return {"ok": false, "reason": "Не выполнено условие. Откройте карточку действия, чтобы увидеть требования."}
	return {"ok": true, "reason": ""}

func _select_action(action_id: String) -> void:
	_selected_type = "action"
	_selected_id = action_id
	_refresh_inspector()
	_refresh_context_actions()
	%InspectorTabs.current_tab = 0

func _on_action_card_pressed(action_id: String, option_picker: OptionButton) -> void:
	var option := ""
	if option_picker.visible and option_picker.get_item_count() > 0:
		option = option_picker.get_item_text(option_picker.selected)
	_on_action_pressed(action_id, option)

func _on_action_pressed(action_id: String, option: String = "") -> void:
	if _session == null or _finished:
		return
	var context: Dictionary = {}
	if not option.is_empty():
		context["option"] = option
	var before: Dictionary = _session.state.to_dictionary()
	var result: Dictionary = ActionExecutorScript.execute(action_id, _model, _session.state, context)
	var changes := _describe_state_changes(before, _session.state.to_dictionary())
	var action: Dictionary = _model.get_action(action_id)
	var label := "Действие: %s" % str(action.get("name", action_id))
	if not option.is_empty():
		label += " · вариант: %s" % option
	_record_interaction(label, result, changes)
	_refresh_all()

func _refresh_state() -> void:
	var state = _session.state
	var inventory := _format_entity_counts(state.inventory)
	var flags := _format_plain_dictionary(state.flags)
	var resources := _format_plain_dictionary(state.resources)
	var goals: Array[String] = []
	for goal_id: String in _model.goal_entity_ids:
		var goal_done := bool(state.completed_tasks.get(goal_id, false))
		var goal_color := COLOR_OK if goal_done else COLOR_WARN
		goals.append("[color=%s]%s[/color]  [color=%s]%s[/color]" % [goal_color, "✓" if goal_done else "○", COLOR_TEXT, _bb(_entity_name(goal_id))])
	var session_color := COLOR_OK if _finished else COLOR_WARN
	_state_view.text = "[color=%s][b]СЕССИЯ[/b][/color]\n[color=%s][b]%s[/b][/color]\n\n[color=%s][b]ЦЕЛИ[/b][/color]\n%s\n\n[color=%s][b]ПОЛОЖЕНИЕ ИГРОКА[/b][/color]\n[color=%s]%s[/color]\n\n[color=%s][b]ИНВЕНТАРЬ[/b][/color]\n%s\n\n[color=%s][b]РЕСУРСЫ[/b][/color]\n%s\n\n[color=%s][b]ФЛАГИ[/b][/color]\n%s\n\n[color=%s][b]ОТКРЫТЫЕ ЗАМКИ[/b][/color]\n%s" % [
		COLOR_ACCENT, session_color, "ЗАВЕРШЕНА" if _finished else "АКТИВНА",
		COLOR_ACCENT, "\n".join(goals) if not goals.is_empty() else "[color=%s]Не задано[/color]" % COLOR_MUTED,
		COLOR_ACCENT, COLOR_TEXT, _bb(_location_name(state.current_location)),
		COLOR_ACCENT, inventory,
		COLOR_ACCENT, resources,
		COLOR_ACCENT, flags,
		COLOR_ACCENT, _format_entity_id_list(state.opened_gates.keys())
	]

func _refresh_survival() -> void:
	if _survival_model == null:
		_survival_view.text = "[color=%s][b]SURVIVAL-СЛОЙ НЕ ЗАДАН[/b][/color]\n[color=%s]Квестовая модель работает независимо от него.[/color]" % [COLOR_WARN, COLOR_MUTED]
		return
	var issues: Array = _survival_model.validate_structure(_model)
	var lines: Array[String] = [
		"[color=%s][b]СОСТАВ SURVIVAL-СЛОЯ[/b][/color]" % COLOR_ACCENT,
		"[color=%s]Угрозы[/color]  [color=%s]%d[/color]     [color=%s]Ресурсы[/color]  [color=%s]%d[/color]     [color=%s]Лечение[/color]  [color=%s]%d[/color]" % [COLOR_MUTED, COLOR_TEXT, _survival_model.threats.size(), COLOR_MUTED, COLOR_TEXT, _survival_model.resources.size(), COLOR_MUTED, COLOR_TEXT, _survival_model.healing.size()],
		"[color=%s]Столкновения[/color]  [color=%s]%d[/color]     [color=%s]Сохранения[/color]  [color=%s]%d[/color]     [color=%s]Размещения[/color]  [color=%s]%d[/color]" % [COLOR_MUTED, COLOR_TEXT, _survival_model.encounters.size(), COLOR_MUTED, COLOR_TEXT, _survival_model.saves.size(), COLOR_MUTED, COLOR_TEXT, _survival_model.placements.size()],
		""
	]
	_append_survival_entries(lines, "УГРОЗЫ", _survival_model.threats)
	_append_survival_entries(lines, "РЕСУРСЫ", _survival_model.resources)
	_append_survival_entries(lines, "ЛЕЧЕНИЕ", _survival_model.healing)
	_append_survival_entries(lines, "СТОЛКНОВЕНИЯ", _survival_model.encounters)
	_append_survival_entries(lines, "СОХРАНЕНИЯ", _survival_model.saves)
	lines.append("[color=%s][b]ПРОВЕРКА СТРУКТУРЫ[/b][/color]" % COLOR_ACCENT)
	lines.append("[color=%s]Замечаний нет.[/color]" % COLOR_OK if issues.is_empty() else _format_issues(issues))
	_survival_view.text = "\n".join(lines)

func _append_survival_entries(lines: Array[String], heading: String, entries: Array) -> void:
	if entries.is_empty():
		return
	lines.append("[color=%s][b]%s[/b][/color]" % [COLOR_ACCENT_SOFT, heading])
	for entry_value: Variant in entries:
		if typeof(entry_value) != TYPE_DICTIONARY:
			continue
		var entry: Dictionary = entry_value
		var details: Array[String] = []
		if entry.has("pressure"):
			details.append("давление %s" % str(entry.get("pressure", 0)))
		if entry.has("amount"):
			details.append("количество %s" % str(entry.get("amount", 0)))
		lines.append("[color=%s]•[/color] [color=%s][b]%s[/b][/color][color=%s]%s[/color]" % [COLOR_ACCENT, COLOR_TEXT, _bb(str(entry.get("name", entry.get("id", "без имени")))), COLOR_MUTED, " · " + _bb(", ".join(details)) if not details.is_empty() else ""])
		var refs: Array[String] = []
		for ref_value: Variant in entry.get("quest_refs", []):
			refs.append(_bb(_entity_name(str(ref_value))))
		if not refs.is_empty():
			lines.append("  [color=%s]Связано с квестом:[/color] [color=%s]%s[/color]" % [COLOR_MUTED, COLOR_ACCENT_SOFT, ", ".join(refs)])
	lines.append("")

func _record_interaction(command: String, result: Dictionary, changes: Array[String] = []) -> void:
	var ok := bool(result.get("ok", false))
	var message := str(result.get("message", "Нет сообщения от исполнителя."))
	var status_text := "ВЫПОЛНЕНО" if ok else "ОТКЛОНЕНО"
	var status_color := COLOR_OK if ok else COLOR_ERROR
	var sequence := _history.size() + 1
	var safe_command := _bb(command)
	var safe_message := _bb(message)
	var plain_line := "%03d · %s · %s: %s" % [sequence, status_text, command, message]
	_history.append(plain_line)
	_history_cursor = _history.size()

	_history_view.append_text("[color=%s][b]%03d[/b][/color]  [color=%s][b]%s[/b][/color]\n" % [COLOR_MUTED, sequence, status_color, status_text])
	_history_view.append_text("[color=%s][b]%s[/b][/color]\n" % [COLOR_TEXT, safe_command])
	_history_view.append_text("[color=%s]%s[/color]\n" % [COLOR_TEXT if ok else COLOR_ERROR, safe_message])
	if not changes.is_empty():
		_history_view.append_text("[color=%s]Изменения состояния:[/color]\n" % COLOR_ACCENT_SOFT)
		for change in changes:
			var change_color := COLOR_OK if change.begins_with("+") else (COLOR_WARN if change.begins_with("~") else COLOR_ERROR)
			_history_view.append_text("  [color=%s]%s[/color]\n" % [change_color, _bb(change)])
	elif ok:
		_history_view.append_text("[color=%s]Состояние не изменилось.[/color]\n" % COLOR_MUTED)
	if _is_goal_complete() and not _finished:
		_history_view.append_text("[color=%s][b]ЦЕЛЬ ДОСТИГНУТА · СЕССИЯ ЗАВЕРШЕНА[/b][/color]\n" % COLOR_OK)
		_finished = true
	_history_view.append_text("\n")
	_history_view.scroll_to_line(maxi(0, _history_view.get_line_count() - 1))

func _record_event(value: String) -> void:
	_history_view.append_text("[color=%s]• %s[/color]\n" % [COLOR_ACCENT, _bb(value)])
	_history_view.scroll_to_line(maxi(0, _history_view.get_line_count() - 1))

func _append_notice(value: String) -> void:
	_history_view.append_text("[color=%s][b]ВНИМАНИЕ[/b][/color]  [color=%s]%s[/color]\n" % [COLOR_WARN, COLOR_TEXT, _bb(value)])
	_history_view.scroll_to_line(maxi(0, _history_view.get_line_count() - 1))

func _validate_model() -> void:
	if _model == null or _validation_running:
		return
	var fixture_index := clampi(_fixture_picker.selected, 0, FIXTURES.size() - 1)
	var fixture: Dictionary = FIXTURES[fixture_index]
	var path := str(fixture["path"])
	if not FileAccess.file_exists(path):
		_append_notice("Не найден файл сценария: %s" % path)
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(parsed) != TYPE_DICTIONARY:
		_append_notice("Некорректный JSON: %s" % path)
		return
	_validation_running = true
	_validation_cancel_requested = false
	_validation_output.clear()
	_validation_output.append_text("[color=%s][b]ПРОВЕРКА ВЫПОЛНЯЕТСЯ[/b][/color]\n[color=%s]Сценарий обрабатывается в фоновом потоке…[/color]\n\n" % [COLOR_ACCENT, COLOR_MUTED])
	_set_validation_controls(true, 1, 1, "Проверка текущей модели: %s" % str(fixture["label"]))
	var result: Dictionary = await _run_fixture_validation(parsed, str(fixture["label"]))
	if _analytics_tab != null:
		var metrics_value: Variant = result.get("structure_metrics", {})
		var metrics: Dictionary = metrics_value if typeof(metrics_value) == TYPE_DICTIONARY else {}
		_analytics_tab.call("set_analysis_result", metrics, result)
	_validation_output.clear()
	_validation_output.append_text(_format_validation_result(result) + "\n")
	_record_event("Проверка модели: %s" % str(result.get("status", "ошибка")))
	_finish_validation()

func _validate_all_fixtures() -> void:
	if _validation_running:
		return
	_validation_running = true
	_validation_cancel_requested = false
	_validation_output.clear()
	var results: Array[Dictionary] = []
	var valid_count := 0
	var invalid_count := 0
	for index in range(FIXTURES.size()):
		if _validation_cancel_requested:
			break
		var fixture: Dictionary = FIXTURES[index]
		_set_validation_controls(true, index + 1, FIXTURES.size(), "Проверка %d/%d: %s" % [index + 1, FIXTURES.size(), str(fixture["label"])])
		await get_tree().process_frame
		var path := str(fixture["path"])
		var result: Dictionary
		if not FileAccess.file_exists(path):
			result = {"label": fixture["label"], "ok": false, "status": "FILE_MISSING", "issues": [], "demo_status": "не проверено", "reason": "Файл сценария не найден: %s" % path}
		else:
			var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
			if typeof(parsed) != TYPE_DICTIONARY:
				result = {"label": fixture["label"], "ok": false, "status": "INVALID_JSON", "issues": [], "demo_status": "не проверено", "reason": "Некорректный JSON."}
			else:
				result = await _run_fixture_validation(parsed, str(fixture["label"]))
		results.append(result)
		if bool(result.get("ok", false)):
			valid_count += 1
		else:
			invalid_count += 1
		_validation_output.append_text(_format_validation_result(result) + "\n")
		await get_tree().process_frame
	var cancelled := _validation_cancel_requested
	var summary_color := COLOR_OK if invalid_count == 0 and not cancelled else COLOR_WARN
	_validation_output.append_text("\n[color=%s][b]ИТОГ[/b][/color]  [color=%s]Успешно: %d[/color]   [color=%s]Проблем: %d[/color]   [color=%s]Проверено: %d/%d%s[/color]\n" % [COLOR_ACCENT, COLOR_OK, valid_count, COLOR_ERROR if invalid_count > 0 else COLOR_MUTED, invalid_count, summary_color, results.size(), FIXTURES.size(), " · отменено" if cancelled else ""])
	_record_event("Проверка набора: %d успешно, %d с проблемами" % [valid_count, invalid_count])
	_finish_validation()

func _run_fixture_validation(data: Dictionary, label: String) -> Dictionary:
	var worker := Thread.new()
	var start_error: Error = worker.start(Callable(self, "_validate_fixture_worker").bind(data.duplicate(true), label))
	if start_error != OK:
		return {"label": label, "ok": false, "status": "THREAD_START_FAILED", "issues": [], "demo_status": "не проверено", "reason": "Не удалось запустить фоновую проверку: %s" % error_string(start_error)}
	while worker.is_alive():
		await get_tree().process_frame
	var raw_result: Variant = worker.wait_to_finish()
	if typeof(raw_result) != TYPE_DICTIONARY:
		return {"label": label, "ok": false, "status": "THREAD_FAILED", "issues": [], "demo_status": "не проверено", "reason": "Фоновая проверка завершилась без корректного результата. Смотрите ошибки Godot в Output."}
	var result: Dictionary = raw_result
	return result

func _validate_fixture_worker(data: Dictionary, label: String) -> Dictionary:
	var model: LevelModel = LevelModelScript.from_dictionary(data)
	var report: Dictionary = LevelValidatorScript.validate(model, 50000)
	var routes: Array = data.get("demo_routes", []) if typeof(data.get("demo_routes", [])) == TYPE_ARRAY else []
	if routes.is_empty():
		var default_commands: Variant = data.get("demo_commands", [])
		if typeof(default_commands) == TYPE_ARRAY and not default_commands.is_empty():
			routes = [{"label": "Основной маршрут", "commands": default_commands}]
	var demo_ok := true
	var demo_error := ""
	var demo_count := 0
	for route_value: Variant in routes:
		if typeof(route_value) != TYPE_DICTIONARY:
			continue
		var route: Dictionary = route_value
		var commands: Variant = route.get("commands", [])
		if typeof(commands) != TYPE_ARRAY or commands.is_empty():
			continue
		demo_count += 1
		var test_session: TextSession = TextSessionScript.new(model)
		for command_value: Variant in commands:
			var command := str(command_value)
			var command_result: Dictionary = test_session.execute_command(command)
			if not bool(command_result.get("ok", false)):
				demo_ok = false
				demo_error = "%s / %s → %s" % [str(route.get("label", "Маршрут")), command, str(command_result.get("message", "команда отклонена"))]
				break
		if not demo_ok:
			break
		for goal_id: String in model.goal_entity_ids:
			if not bool(test_session.state.completed_tasks.get(goal_id, false)):
				demo_ok = false
				var goal: Dictionary = model.get_entity(goal_id)
				demo_error = "%s / цель не завершена: %s" % [str(route.get("label", "Маршрут")), str(goal.get("name", goal_id))]
				break
		if not demo_ok:
			break
	var has_demo := demo_count > 0
	var ok := bool(report.get("valid", false)) and (demo_ok or not has_demo)
	var reachability: Dictionary = report.get("reachability", {})
	var structure_metrics_value: Variant = report.get("structure_metrics", {})
	var structure_metrics: Dictionary = (
		structure_metrics_value
		if typeof(structure_metrics_value) == TYPE_DICTIONARY
		else {}
	)
	# Совместимость с локальными версиями LevelValidator, которые ещё
	# возвращают reachability, но не пробрасывают structure_metrics наружу.
	# В этом случае используем уже рассчитанный граф состояний и не запускаем
	# повторно сам валидатор.
	if structure_metrics.is_empty() and not reachability.is_empty():
		structure_metrics = LevelMetricsAnalyzerScript.analyze(model, reachability)
	return {
		"label": label,
		"ok": ok,
		"status": str(report.get("status", "UNKNOWN")),
		"reachability_status": str(reachability.get("status", "?")),
		"explored_states": int(reachability.get("explored_states", 0)),
		"error_count": int(report.get("error_count", 0)),
		"warning_count": int(report.get("warning_count", 0)),
		"locations": model.locations.size(),
		"entities": model.entities.size(),
		"actions": model.actions.size(),
		"demo_status": ("OK × %d" % demo_count if demo_ok else "FAIL") if has_demo else "нет маршрута",
		"demo_error": demo_error,
		"issues": report.get("issues", []),
		"structure_metrics": structure_metrics,
		"reason": ""
	}

func _format_validation_result(result: Dictionary) -> String:
	var ok := bool(result.get("ok", false))
	var label := _bb(str(result.get("label", "Сценарий")))
	var status_text := "OK" if ok else "ПРОБЛЕМА"
	var status_color := COLOR_OK if ok else COLOR_ERROR
	var line := "[color=%s][b][%s][/b][/color] [color=%s][b]%s[/b][/color]" % [status_color, status_text, COLOR_TEXT, label]
	if result.has("locations"):
		line += "\n[color=%s]Локации[/color] [color=%s]%d[/color]   [color=%s]Сущности[/color] [color=%s]%d[/color]   [color=%s]Действия[/color] [color=%s]%d[/color]" % [COLOR_MUTED, COLOR_TEXT, int(result.get("locations", 0)), COLOR_MUTED, COLOR_TEXT, int(result.get("entities", 0)), COLOR_MUTED, COLOR_TEXT, int(result.get("actions", 0))]
		var reachability := str(result.get("reachability_status", "?"))
		var reach_color := COLOR_OK if reachability == "REACHABLE" else COLOR_WARN
		var demo_status := str(result.get("demo_status", "?"))
		var demo_color := COLOR_OK if demo_status.begins_with("OK") else (COLOR_ERROR if demo_status == "FAIL" else COLOR_MUTED)
		line += "\n[color=%s]Достижимость[/color] [color=%s]%s[/color]   [color=%s]Состояний[/color] [color=%s]%d[/color]   [color=%s]Демо[/color] [color=%s]%s[/color]" % [COLOR_MUTED, reach_color, _bb(reachability), COLOR_MUTED, COLOR_TEXT, int(result.get("explored_states", 0)), COLOR_MUTED, demo_color, _bb(demo_status)]
	else:
		line += "\n[color=%s]%s[/color]" % [COLOR_MUTED, _bb(str(result.get("reason", result.get("status", "ошибка"))))]
	if not ok:
		line += "\n[color=%s]Ошибок: %d[/color]   [color=%s]Предупреждений: %d[/color]" % [COLOR_ERROR, int(result.get("error_count", 0)), COLOR_WARN, int(result.get("warning_count", 0))]
		var demo_error := str(result.get("demo_error", ""))
		if not demo_error.is_empty():
			line += "\n[color=%s]Демо: %s[/color]" % [COLOR_ERROR, _bb(demo_error)]
		var issues: Array = result.get("issues", [])
		if not issues.is_empty():
			line += "\n" + _format_issues(issues).replace("\n", "\n  ")
	return line

func _set_validation_controls(running: bool, current: int, total: int, message: String) -> void:
	_validation_progress_label.text = message
	_validation_progress.max_value = maxi(1, total)
	_validation_progress.value = current
	_cancel_validation_button.disabled = not running
	%ValidateButton.disabled = running
	%ValidateAllButton.disabled = running
	%FixturePicker.disabled = running
	%RunDemoButton.disabled = running
	%NewSessionButton.disabled = running

func _cancel_validation() -> void:
	if not _validation_running:
		return
	_validation_cancel_requested = true
	_validation_progress_label.text = "Отмена после завершения текущего сценария…"
	_cancel_validation_button.disabled = true

func _finish_validation() -> void:
	_validation_running = false
	_validation_cancel_requested = false
	_set_validation_controls(false, 0, 1, "Проверка завершена")

func _model_entity_name(model: LevelModel, entity_id: String) -> String:
	var entity: Dictionary = model.get_entity(entity_id)
	return str(entity.get("name", entity_id))

func _run_demo() -> void:
	if _session == null or _demo_routes.is_empty():
		_append_notice("Для этого сценария нет демонстрационного маршрута.")
		return
	var route_index := clampi(_route_picker.selected, 0, _demo_routes.size() - 1)
	var route_value: Variant = _demo_routes[route_index]
	if typeof(route_value) != TYPE_DICTIONARY:
		_append_notice("Некорректная запись маршрута.")
		return
	var route: Dictionary = route_value
	var commands: Variant = route.get("commands", [])
	if typeof(commands) != TYPE_ARRAY or commands.is_empty():
		_append_notice("У выбранного маршрута нет команд.")
		return
	_start_session(_fixture_picker.selected)
	_route_picker.select(route_index)
	_record_event("Запущен маршрут: %s" % str(route.get("label", "Демо")))
	for command_value: Variant in commands:
		if _finished:
			break
		var command := str(command_value)
		var before: Dictionary = _session.state.to_dictionary()
		var result: Dictionary = _session.execute_command(command)
		var changes := _describe_state_changes(before, _session.state.to_dictionary())
		_record_interaction(command, result, changes)
		if not bool(result.get("ok", false)):
			break
	_refresh_all()

func _describe_state_changes(before: Dictionary, after: Dictionary) -> Array[String]:
	var changes: Array[String] = []
	var previous_location := str(before.get("current_location", ""))
	var current_location := str(after.get("current_location", ""))
	if previous_location != current_location:
		changes.append("~ Локация: %s → %s" % [_location_name(previous_location), _location_name(current_location)])
	var fields := [
		["inventory", "Предмет"],
		["resources", "Ресурс"],
		["flags", "Флаг"],
		["opened_gates", "Замок"],
		["completed_tasks", "Цель"],
		["completed_actions", "Действие выполнено"],
		["known_entities", "Обнаружено"],
		["visited_locations", "Посещение"],
		["triggered_events", "Событие"],
		["choices", "Выбор"],
		["entity_states", "Состояние"]
	]
	for field: Array in fields:
		var field_id := str(field[0])
		var field_label := str(field[1])
		var old_values: Dictionary = before.get(field_id, {})
		var new_values: Dictionary = after.get(field_id, {})
		var keys: Array = old_values.keys()
		for key: Variant in new_values.keys():
			if not keys.has(key):
				keys.append(key)
		keys.sort()
		for key_value: Variant in keys:
			var key := str(key_value)
			var had_old := old_values.has(key_value)
			var has_new := new_values.has(key_value)
			var old_value: Variant = old_values.get(key_value)
			var new_value: Variant = new_values.get(key_value)
			if had_old and has_new and old_value == new_value:
				continue
			var item_name := _entity_name(key)
			if field_id == "resources" or field_id == "flags" or field_id == "choices" or field_id == "triggered_events":
				item_name = key
			elif field_id == "completed_actions":
				var action: Dictionary = _model.get_action(key)
				item_name = str(action.get("name", key))
			elif field_id == "visited_locations":
				item_name = _location_name(key)
			if not had_old and has_new:
				changes.append("+ %s: %s%s" % [field_label, item_name, " = %s" % _format_state_value(new_value) if typeof(new_value) != TYPE_BOOL else ""])
			elif had_old and not has_new:
				changes.append("- %s: %s" % [field_label, item_name])
			else:
				changes.append("~ %s: %s · %s → %s" % [field_label, item_name, _format_state_value(old_value), _format_state_value(new_value)])
	return changes

func _format_state_value(value: Variant) -> String:
	if typeof(value) == TYPE_BOOL:
		return "да" if bool(value) else "нет"
	return str(value)

func _bb(value: String) -> String:
	return value.replace("[", "[lb]").replace("]", "[rb]")

func _location_name(location_id: String) -> String:
	if location_id.is_empty():
		return "не задана"
	var location: Dictionary = _model.get_location(location_id)
	return str(location.get("name", location_id))

func _entity_name(entity_id: String) -> String:
	if entity_id.is_empty():
		return "не задана"
	var entity: Dictionary = _model.get_entity(entity_id)
	return str(entity.get("name", entity_id))

func _format_entity_id_list(ids: Array) -> String:
	var values: Array[String] = []
	for value: Variant in ids:
		values.append("[color=%s]•[/color] [color=%s]%s[/color]" % [COLOR_ACCENT, COLOR_TEXT, _bb(_entity_name(str(value)))])
	return "\n".join(values) if not values.is_empty() else "[color=%s]—[/color]" % COLOR_MUTED

func _format_entity_counts(values: Dictionary) -> String:
	var lines: Array[String] = []
	for key: Variant in values.keys():
		lines.append("[color=%s]•[/color] [color=%s]%s[/color]  [color=%s]× %s[/color]" % [COLOR_ACCENT, COLOR_TEXT, _bb(_entity_name(str(key))), COLOR_OK, _bb(str(values[key]))])
	return "\n".join(lines) if not lines.is_empty() else "[color=%s]Пусто[/color]" % COLOR_MUTED

func _format_plain_dictionary(values: Dictionary) -> String:
	var lines: Array[String] = []
	for key: Variant in values.keys():
		var value: Variant = values[key]
		var value_color := COLOR_OK if typeof(value) == TYPE_BOOL and bool(value) else (COLOR_WARN if typeof(value) == TYPE_BOOL else COLOR_TEXT)
		lines.append("[color=%s]•[/color] [color=%s]%s[/color]  [color=%s]%s[/color]" % [COLOR_ACCENT, COLOR_ACCENT_SOFT, _bb(str(key)), value_color, _bb(str(value))])
	return "\n".join(lines) if not lines.is_empty() else "[color=%s]—[/color]" % COLOR_MUTED

func _format_condition(value: Variant, depth: int = 0) -> String:
	if typeof(value) != TYPE_DICTIONARY or value.is_empty():
		return "[color=%s]Нет дополнительных условий.[/color]" % COLOR_MUTED
	var expression: Dictionary = value
	var op := str(expression.get("op", ""))
	match op:
		"ALL", "ANY":
			var title := "Все условия одновременно" if op == "ALL" else "Достаточно любого условия"
			var parts: Array[String] = []
			for child: Variant in expression.get("children", []):
				parts.append("[color=%s]•[/color] %s" % [COLOR_ACCENT, _format_condition(child, depth + 1)])
			return "[color=%s][b]%s[/b][/color]\n%s" % [COLOR_ACCENT_SOFT, title, "\n".join(parts)]
		"NOT": return "[color=%s]НЕ[/color] (%s)" % [COLOR_WARN, _format_condition(expression.get("child", {}), depth + 1)]
		"HAS_ITEM": return "Есть предмет: [color=%s]%s[/color]" % [COLOR_TEXT, _bb(_entity_name(str(expression.get("item_id", ""))))]
		"FLAG": return "Флаг [color=%s]%s[/color] = [color=%s]%s[/color]" % [COLOR_ACCENT_SOFT, _bb(str(expression.get("flag_id", ""))), COLOR_TEXT, _bb(str(expression.get("equals", true)))]
		"ENTITY_REVEALED": return "Обнаружена сущность: [color=%s]%s[/color]" % [COLOR_TEXT, _bb(_entity_name(str(expression.get("entity_id", ""))))]
		"TASK_COMPLETED": return "Завершена задача: [color=%s]%s[/color]" % [COLOR_TEXT, _bb(_entity_name(str(expression.get("task_id", ""))))]
		"GATE_OPEN": return "Открыт замок: [color=%s]%s[/color]" % [COLOR_TEXT, _bb(_entity_name(str(expression.get("gate_id", ""))))]
		"AT_LOCATION": return "Игрок находится: [color=%s]%s[/color]" % [COLOR_TEXT, _bb(_location_name(str(expression.get("location_id", ""))))]
		"RESOURCE_AT_LEAST": return "Ресурс [color=%s]%s[/color] ≥ [color=%s]%s[/color]" % [COLOR_ACCENT_SOFT, _bb(str(expression.get("resource_id", ""))), COLOR_TEXT, _bb(str(expression.get("amount", 0)))]
		"CHOICE": return "Выбор [color=%s]%s[/color] = [color=%s]%s[/color]" % [COLOR_ACCENT_SOFT, _bb(str(expression.get("choice_id", ""))), COLOR_TEXT, _bb(str(expression.get("value", "")))]
		"ACTION_COMPLETED": return "Выполнено действие: [color=%s]%s[/color]" % [COLOR_TEXT, _bb(str(expression.get("action_id", "")))]
		_: return "[color=%s]Неизвестное условие: %s[/color]" % [COLOR_WARN, _bb(op)]

func _format_issues(issues: Array) -> String:
	if issues.is_empty():
		return "[color=%s]Замечаний нет.[/color]" % COLOR_OK
	var lines: Array[String] = []
	for issue_value: Variant in issues:
		if typeof(issue_value) != TYPE_DICTIONARY:
			continue
		var issue: Dictionary = issue_value
		var severity := str(issue.get("severity", "INFO"))
		var color := COLOR_ERROR if severity == "ERROR" else (COLOR_WARN if severity == "WARNING" else COLOR_ACCENT_SOFT)
		lines.append("[color=%s][b]%s[/b][/color] [color=%s]%s[/color]\n[color=%s]%s[/color]" % [color, _bb(severity), COLOR_ACCENT_SOFT, _bb(str(issue.get("code", "ISSUE"))), COLOR_TEXT, _bb(str(issue.get("message", "")))])
	return "\n".join(lines)

func _format_effects(value: Variant) -> String:
	if typeof(value) != TYPE_ARRAY or value.is_empty():
		return "[color=%s]Нет эффектов.[/color]" % COLOR_MUTED
	var lines: Array[String] = []
	for effect_value: Variant in value:
		if typeof(effect_value) != TYPE_DICTIONARY:
			continue
		var effect: Dictionary = effect_value
		var op := str(effect.get("op", ""))
		var color := COLOR_OK
		var description := op
		match op:
			"REVEAL_ENTITY": description = "Раскрыть: %s" % _entity_name(str(effect.get("entity_id", "")))
			"ADD_ITEM": description = "Добавить предмет: %s" % _entity_name(str(effect.get("item_id", "")))
			"REMOVE_ITEM":
				color = COLOR_WARN
				description = "Изъять предмет: %s" % _entity_name(str(effect.get("item_id", "")))
			"ADD_RESOURCE": description = "Добавить ресурс: %s × %s" % [str(effect.get("resource_id", "")), str(effect.get("amount", 0))]
			"REMOVE_RESOURCE":
				color = COLOR_WARN
				description = "Потратить ресурс: %s × %s" % [str(effect.get("resource_id", "")), str(effect.get("amount", 0))]
			"SET_FLAG":
				color = COLOR_ACCENT
				description = "Флаг %s = %s" % [str(effect.get("flag_id", "")), str(effect.get("value", true))]
			"COMPLETE_TASK": description = "Завершить задачу: %s" % _entity_name(str(effect.get("task_id", "")))
			"OPEN_GATE":
				color = COLOR_PURPLE
				description = "Открыть замок: %s" % _entity_name(str(effect.get("gate_id", "")))
			"SET_CHOICE":
				color = COLOR_ACCENT
				description = "Зафиксировать выбор %s = %s" % [str(effect.get("choice_id", "")), str(effect.get("value", ""))]
			"SET_ENTITY_STATE":
				color = COLOR_ACCENT
				description = "Состояние %s = %s" % [_entity_name(str(effect.get("entity_id", ""))), str(effect.get("state", ""))]
			"TRIGGER_EVENT":
				color = COLOR_PURPLE
				description = "Вызвать событие: %s" % str(effect.get("event_id", ""))
		lines.append("[color=%s]• %s[/color]" % [color, _bb(description)])
	return "\n".join(lines) if not lines.is_empty() else "[color=%s]Нет эффектов.[/color]" % COLOR_MUTED
