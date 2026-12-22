extends ScrollContainer

@onready var _view: RichTextLabel = $AnalyticsView

var _metrics: Dictionary = {}
var _validation_result: Dictionary = {}


func _ready() -> void:
	_view.bbcode_enabled = true
	clear_analysis()


func set_analysis_result(metrics: Dictionary, validation_result: Dictionary = {}) -> void:
	_metrics = metrics.duplicate(true)
	_validation_result = validation_result.duplicate(true)
	_render_result()


func clear_analysis(message: String = "Сначала выполните проверку уровня.") -> void:
	_metrics.clear()
	_validation_result.clear()
	if is_node_ready():
		_view.text = _muted(message)


func _render_result() -> void:
	if not is_node_ready():
		return
	if _metrics.is_empty():
		_view.text = _muted("Валидатор не вернул данные структурной аналитики.")
		return

	var metrics_status := str(_metrics.get("status", "UNKNOWN"))
	if metrics_status != "ANALYZED":
		_view.text = _section("АНАЛИТИКА НЕДОСТУПНА") + "\n" + _muted(str(_metrics.get("reason", "Не удалось построить структурную аналитику.")))
		return

	var topology_value: Variant = _metrics.get("topology", {})
	var progression_value: Variant = _metrics.get("progression", {})
	var rhythm_value: Variant = _metrics.get("rhythm", {})
	var topology: Dictionary = topology_value if typeof(topology_value) == TYPE_DICTIONARY else {}
	var progression: Dictionary = progression_value if typeof(progression_value) == TYPE_DICTIONARY else {}
	var rhythm: Dictionary = rhythm_value if typeof(rhythm_value) == TYPE_DICTIONARY else {}
	var lines: Array[String] = []

	lines.append(_muted("Описательные показатели. Это не рейтинг качества уровня."))
	lines.append("")
	lines.append(_section("ТОПОЛОГИЯ"))
	lines.append(_metric("Локаций", topology.get("location_count", 0)))
	lines.append(_metric("Переходов в описании", topology.get("directed_transition_count", 0)))
	lines.append(_metric("Уникальных связей", topology.get("undirected_edge_count", 0)))
	lines.append(_metric("Связных компонентов", topology.get("connected_component_count", 0)))
	lines.append(_metric("Ранг циклов", topology.get("cycle_rank", 0)))
	lines.append(_metric("Достижимо от старта", topology.get("start_reachable_location_count", 0)))
	lines.append(_metric("Максимальная дистанция от старта", topology.get("maximum_distance_from_start", 0)))
	lines.append(_metric("Тупиковые локации", _format_ids(topology.get("dead_end_location_ids", []))))
	lines.append(_metric("Узлы ветвления", _format_ids(topology.get("branch_location_ids", []))))
	lines.append(_metric("Недостижимые от старта", _format_ids(topology.get("unreachable_location_ids", []))))
	lines.append(_metric("Самопереходы", _format_ids(topology.get("self_loop_location_ids", []))))

	var one_way: Array = topology.get("one_way_transitions", [])
	lines.append(_subheading("Односторонние переходы"))
	if one_way.is_empty():
		lines.append(_muted("Не обнаружены."))
	else:
		for transition_value: Variant in one_way:
			if typeof(transition_value) != TYPE_DICTIONARY:
				continue
			var transition: Dictionary = transition_value
			var direction := "→" if bool(transition.get("has_forward", false)) else "←"
			lines.append("• %s %s %s" % [_bb(str(transition.get("from", ""))), direction, _bb(str(transition.get("to", "")))])

	var gates: Array = topology.get("gate_transitions", [])
	lines.append(_subheading("Переходы через замки"))
	if gates.is_empty():
		lines.append(_muted("Не обнаружены."))
	else:
		for gate_value: Variant in gates:
			if typeof(gate_value) != TYPE_DICTIONARY:
				continue
			var gate: Dictionary = gate_value
			lines.append("• %s → %s  [color=#C2A3F2](замок: %s)[/color]" % [_bb(str(gate.get("from", ""))), _bb(str(gate.get("to", ""))), _bb(str(gate.get("gate_id", "")))])

	lines.append("")
	lines.append(_section("ПРОГРЕССИЯ"))
	lines.append(_metric("Статус достижимости", progression.get("reachability_status", "UNKNOWN")))
	lines.append(_metric("Исследовано состояний", progression.get("reachable_state_count", 0)))
	lines.append(_metric("Состояний с целью", progression.get("goal_state_count", 0)))
	var shortest_steps := int(progression.get("shortest_goal_steps", -1))
	lines.append(_metric("Кратчайший путь в графе состояний", "нет найденного пути" if shortest_steps < 0 else "%d переходов" % shortest_steps))
	lines.append(_muted("Считаются переходы inspect / move / action, а не физическая длина маршрута."))
	lines.append(_metric("Рёбер графа состояний", progression.get("state_graph_edge_count", 0)))
	lines.append(_metric("Переходов действий", progression.get("action_transition_count", 0)))
	lines.append(_metric("Переходов между локациями", progression.get("move_transition_count", 0)))
	lines.append(_metric("Переходов осмотра", progression.get("inspect_transition_count", 0)))
	lines.append(_metric("Достижимых действий", progression.get("reachable_action_count", 0)))
	lines.append(_metric("Недостижимые действия", _format_ids(progression.get("unreachable_action_ids", []))))
	lines.append(_metric("Максимум доступных действий в состоянии", progression.get("available_actions_peak_per_state", 0)))
	lines.append(_metric("Среднее доступных действий", "%.2f" % float(progression.get("average_available_actions_per_nonempty_state", 0.0))))

	lines.append(_subheading("Распределение действий по сегментам"))
	var segments: Array = progression.get("action_distribution_by_segment", [])
	if segments.is_empty():
		lines.append(_muted("Нет действий с распределением по сегментам."))
	else:
		for segment_value: Variant in segments:
			if typeof(segment_value) != TYPE_DICTIONARY:
				continue
			var segment: Dictionary = segment_value
			lines.append(("• [color=#A8C8E2]%s[/color]  " + "всего: %d · достижимо: %d · недостижимо: %d") % [_bb(str(segment.get("segment_id", ""))), int(segment.get("declared_action_count", 0)), int(segment.get("reachable_action_count", 0)), int(segment.get("unreachable_action_count", 0))])

	lines.append(_subheading("Обязательные и необязательные действия"))
	if not bool(progression.get("mandatory_actions_available", false)):
		lines.append(_muted("В результатах решателя нет классификации обязательных и необязательных действий."))
	else:
		lines.append(_metric("Обязательные", _format_ids(progression.get("mandatory_action_ids", []))))
		lines.append(_metric("Необязательные", _format_ids(progression.get("optional_action_ids", []))))
		lines.append(_muted("Обязательное действие: без него в графе состояний нельзя достичь ни одной цели. Необязательное действие можно исключить, сохранив достижимость цели."))

	lines.append(_subheading("Один из кратчайших маршрутов"))
	var route_status := str(progression.get("shortest_goal_route_status", "UNKNOWN"))
	var route: Array = progression.get("shortest_goal_route", [])
	if route_status != "FOUND":
		lines.append(_muted("Маршрут до целевого состояния не восстановлен: %s." % route_status))
	elif route.is_empty():
		lines.append(_muted("Целевое состояние совпадает со стартовым. Маршрут не содержит переходов."))
	else:
		for route_index in range(route.size()):
			var edge_value: Variant = route[route_index]
			if typeof(edge_value) != TYPE_DICTIONARY:
				continue
			var edge: Dictionary = edge_value
			var kind := str(edge.get("kind", "?"))
			var action_id := str(edge.get("action_id", ""))
			var label := str(edge.get("label", ""))
			var details := label
			if kind == "action" and not action_id.is_empty():
				details = "%s [%s]" % [label if not label.is_empty() else "Действие", action_id]
			elif details.is_empty():
				details = kind
			lines.append("%02d. [color=#A8C8E2]%s[/color]  %s" % [route_index + 1, _bb(kind), _bb(details)])
		lines.append(_muted("Это один восстановленный кратчайший маршрут; равные по длине альтернативы здесь не перечислены."))

	lines.append("")
	lines.append(_section("РИТМ И INTENSITY"))
	lines.append(_metric("Декларированных beats", rhythm.get("beat_count", 0)))
	var type_counts_value: Variant = rhythm.get("beat_type_counts", {})
	var type_counts: Dictionary = type_counts_value if typeof(type_counts_value) == TYPE_DICTIONARY else {}
	if not type_counts.is_empty():
		var type_parts: Array[String] = []
		for beat_type: String in type_counts:
			type_parts.append("%s: %d" % [_bb(beat_type), int(type_counts[beat_type])])
		lines.append(_metric("Типы beats", " · ".join(type_parts)))

	lines.append(_subheading("Сводка каналов"))
	var channel_value: Variant = rhythm.get("channel_summary", {})
	var channel_summary: Dictionary = channel_value if typeof(channel_value) == TYPE_DICTIONARY else {}
	if channel_summary.is_empty():
		lines.append(_muted("Каналы intensity не заданы."))
	else:
		for channel_id: String in channel_summary:
			var channel: Dictionary = channel_summary[channel_id]
			lines.append(("• [color=#A8C8E2]%s[/color]  " + "сумма: %.2f · среднее: %.2f · пик: %.2f") % [_bb(channel_id), float(channel.get("total", 0.0)), float(channel.get("average_per_beat", 0.0)), float(channel.get("peak_single_beat", 0.0))])

	var empty_beats: Array = rhythm.get("beats_without_actions", [])
	if not empty_beats.is_empty():
		lines.append(_metric("Beats без привязанных действий", _format_ids(empty_beats)))

	lines.append(_subheading("Сопоставление beats с маршрутом"))
	var mapping_value: Variant = rhythm.get("route_mapping", {})
	var mapping: Dictionary = mapping_value if typeof(mapping_value) == TYPE_DICTIONARY else {}
	if mapping.is_empty():
		lines.append(_muted("Сопоставление маршрута с beats не построено."))
	else:
		if not bool(mapping.get("route_available", false)):
			lines.append(_muted("Нет восстановленного пути к цели. Сопоставление с конкретным маршрутом невозможно."))
		var beat_results: Array = mapping.get("beat_results", [])
		for beat_result_value: Variant in beat_results:
			if typeof(beat_result_value) != TYPE_DICTIONARY:
				continue
			var beat_result: Dictionary = beat_result_value
			var status := str(beat_result.get("status", "UNKNOWN"))
			var status_color := "#82D6A4" if status == "MATCHED" else ("#E8BD70" if status == "AMBIGUOUS" or status == "NOT_ON_SELECTED_ROUTE" else "#F08080" if status == "UNREACHABLE" else "#91A0B2")
			var position := int(beat_result.get("first_route_position", -1))
			var position_text := "шаг %d" % position if position >= 0 else "нет позиции"
			lines.append("[color=#83C8F4][b]%02d · %s[/b][/color]  [color=%s]%s[/color]  [color=#91A0B2]%s[/color]" % [int(beat_result.get("index", 0)) + 1, _bb(str(beat_result.get("beat_id", ""))), status_color, _bb(status), position_text])
			var matched := _format_ids(beat_result.get("matched_action_ids", []))
			lines.append("  [color=#91A0B2]На маршруте: %s[/color]" % matched)
			var unreachable = beat_result.get("unreachable_action_ids", [])
			if not unreachable.is_empty():
				lines.append("  [color=#F08080]Недостижимы: %s[/color]" % _format_ids(unreachable))
			var not_on_route = beat_result.get("not_on_selected_route_action_ids", [])
			if not not_on_route.is_empty():
				lines.append("  [color=#E8BD70]Достижимы, но не на выбранном маршруте: %s[/color]" % _format_ids(not_on_route))
			var ambiguous = beat_result.get("ambiguous_action_ids", [])
			if not ambiguous.is_empty():
				lines.append("  [color=#E8BD70]Неоднозначные ссылки: %s[/color]" % _format_ids(ambiguous))

		var duplicates: Array = mapping.get("duplicate_action_references", [])
		lines.append(_subheading("Повторные ссылки на действия"))
		if duplicates.is_empty():
			lines.append(_muted("Не обнаружены."))
		else:
			for duplicate_value: Variant in duplicates:
				if typeof(duplicate_value) != TYPE_DICTIONARY:
					continue
				var duplicate: Dictionary = duplicate_value
				lines.append("• [color=#E8BD70]%s[/color] используется в beats: %s" % [_bb(str(duplicate.get("action_id", ""))), _format_ids(duplicate.get("beat_indices", []))])

		var conflicts: Array = mapping.get("order_conflicts", [])
		lines.append(_subheading("Конфликты порядка beats"))
		if conflicts.is_empty():
			lines.append(_muted("Не обнаружены среди однозначно сопоставленных beats."))
		else:
			for conflict_value: Variant in conflicts:
				if typeof(conflict_value) != TYPE_DICTIONARY:
					continue
				var conflict: Dictionary = conflict_value
				lines.append("• [color=#E8BD70]%s[/color] объявлен раньше [color=#E8BD70]%s[/color], но в маршруте встречается позже (%d > %d)." % [_bb(str(conflict.get("earlier_declared_beat", ""))), _bb(str(conflict.get("later_declared_beat", ""))), int(conflict.get("earlier_route_position", -1)), int(conflict.get("later_route_position", -1))])
		lines.append(_muted(str(mapping.get("note", ""))))

	var note := str(rhythm.get("interpretation_note", ""))
	if not note.is_empty():
		lines.append("")
		lines.append(_muted(note))

	lines.append("")
	lines.append(_muted("Проверка валидатора: %s · ошибок: %d · предупреждений: %d" % [str(_validation_result.get("status", "UNKNOWN")), int(_validation_result.get("error_count", 0)), int(_validation_result.get("warning_count", 0))]))
	_view.text = "\n".join(lines)


func _section(value: String) -> String:
	return "[color=#83C8F4][b]%s[/b][/color]" % _bb(value)


func _subheading(value: String) -> String:
	return "\n[color=#A8C8E2][b]%s[/b][/color]" % _bb(value)


func _metric(label: String, value: Variant) -> String:
	return ("[color=#91A0B2]%s:[/color] " + "[color=#E4EAF2]%s[/color]") % [_bb(label), _bb(str(value))]


func _muted(value: String) -> String:
	return "[color=#91A0B2]%s[/color]" % _bb(value)


func _format_ids(value: Variant) -> String:
	if typeof(value) != TYPE_ARRAY or value.is_empty():
		return "—"
	var parts: Array[String] = []
	for item: Variant in value:
		parts.append(_bb(str(item)))
	return ", ".join(parts)


func _bb(value: String) -> String:
	return value.replace("[", "[lb]").replace("]", "[rb]")
