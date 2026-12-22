
extends ScrollContainer

const LevelValidatorScript = preload("res://abstract_level/validation/level_validator.gd")

@onready var _view: RichTextLabel = $AnalyticsView

var _analysis_thread: Thread
var _requested_model_id := 0


func _ready() -> void:
	_view.bbcode_enabled = true
	_view.text = _muted("Ожидание модели уровня…")
	set_process(true)


func _process(_delta: float) -> void:
	var scene_root := get_tree().current_scene
	if scene_root == null:
		return

	var model_value: Variant = scene_root.get("_model")
	if model_value == null:
		return

	var model := model_value as LevelModel
	if model == null:
		return

	var current_model_id := model.get_instance_id()

	if _analysis_thread != null:
		if _analysis_thread.is_alive():
			return

		var result: Variant = _analysis_thread.wait_to_finish()
		_analysis_thread = null

		if typeof(result) == TYPE_DICTIONARY:
			if int(result.get("model_id", -1)) == current_model_id:
				_render_result(result)
			else:
				_requested_model_id = 0

	if current_model_id == _requested_model_id:
		return

	_requested_model_id = current_model_id
	_view.text = _muted("Выполняется анализ структуры…")

	_analysis_thread = Thread.new()
	var error := _analysis_thread.start(
		_analyze_model.bind(model, current_model_id)
	)

	if error != OK:
		_analysis_thread = null
		_requested_model_id = 0
		_view.text = _error(
			"Не удалось запустить фоновый анализ. Код ошибки: %s" % error
		)


func _exit_tree() -> void:
	if _analysis_thread != null and _analysis_thread.is_started():
		_analysis_thread.wait_to_finish()

	_analysis_thread = null


func _analyze_model(model: LevelModel, model_id: int) -> Dictionary:
	var report: Dictionary = LevelValidatorScript.validate(model, 50000)

	return {
		"model_id": model_id,
		"status": str(report.get("status", "UNKNOWN")),
		"error_count": int(report.get("error_count", 0)),
		"warning_count": int(report.get("warning_count", 0)),
		"structure_metrics": report.get("structure_metrics", {})
	}


func _render_result(result: Dictionary) -> void:
	var metrics_value: Variant = result.get("structure_metrics", {})

	if typeof(metrics_value) != TYPE_DICTIONARY:
		_view.text = _muted(
			"Валидатор не вернул данные структурной аналитики."
		)
		return

	var metrics: Dictionary = metrics_value
	var metrics_status := str(metrics.get("status", "UNKNOWN"))

	if metrics_status != "ANALYZED":
		_view.text = (
			_section("АНАЛИТИКА НЕДОСТУПНА")
			+ "\n"
			+ _muted(str(metrics.get(
				"reason",
				"Не удалось построить структурную аналитику."
			)))
		)
		return

	var topology_value: Variant = metrics.get("topology", {})
	var progression_value: Variant = metrics.get("progression", {})
	var rhythm_value: Variant = metrics.get("rhythm", {})

	var topology: Dictionary = (
		topology_value if typeof(topology_value) == TYPE_DICTIONARY else {}
	)
	var progression: Dictionary = (
		progression_value if typeof(progression_value) == TYPE_DICTIONARY else {}
	)
	var rhythm: Dictionary = (
		rhythm_value if typeof(rhythm_value) == TYPE_DICTIONARY else {}
	)

	var lines: Array[String] = []

	lines.append(_muted(
		"Описательные показатели. Это не рейтинг качества уровня."
	))
	lines.append("")

	# ТОПОЛОГИЯ

	lines.append(_section("ТОПОЛОГИЯ"))

	lines.append(_metric("Локаций", topology.get("location_count", 0)))
	lines.append(_metric(
		"Переходов в описании",
		topology.get("directed_transition_count", 0)
	))
	lines.append(_metric(
		"Уникальных связей",
		topology.get("undirected_edge_count", 0)
	))
	lines.append(_metric(
		"Связных компонентов",
		topology.get("connected_component_count", 0)
	))
	lines.append(_metric(
		"Ранг циклов",
		topology.get("cycle_rank", 0)
	))
	lines.append(_metric(
		"Достижимо от старта",
		topology.get("start_reachable_location_count", 0)
	))
	lines.append(_metric(
		"Максимальная дистанция от старта",
		topology.get("maximum_distance_from_start", 0)
	))
	lines.append(_metric(
		"Тупиковые локации",
		_format_ids(topology.get("dead_end_location_ids", []))
	))
	lines.append(_metric(
		"Узлы ветвления",
		_format_ids(topology.get("branch_location_ids", []))
	))
	lines.append(_metric(
		"Недостижимые от старта",
		_format_ids(topology.get("unreachable_location_ids", []))
	))
	lines.append(_metric(
		"Самопереходы",
		_format_ids(topology.get("self_loop_location_ids", []))
	))

	var one_way: Array = topology.get("one_way_transitions", [])

	lines.append(_subheading("Односторонние переходы"))

	if one_way.is_empty():
		lines.append(_muted("Не обнаружены."))
	else:
		for transition_value: Variant in one_way:
			if typeof(transition_value) != TYPE_DICTIONARY:
				continue

			var transition: Dictionary = transition_value
			var from_id := str(transition.get("from", ""))
			var to_id := str(transition.get("to", ""))

			var direction := (
				"→"
				if bool(transition.get("has_forward", false))
				else "←"
			)

			lines.append(
				"• %s %s %s" % [
					_bb(from_id),
					direction,
					_bb(to_id)
				]
			)

	var gates: Array = topology.get("gate_transitions", [])

	lines.append(_subheading("Переходы через замки"))

	if gates.is_empty():
		lines.append(_muted("Не обнаружены."))
	else:
		for gate_value: Variant in gates:
			if typeof(gate_value) != TYPE_DICTIONARY:
				continue

			var gate: Dictionary = gate_value

			lines.append(
				"• %s → %s  [color=#C2A3F2](замок: %s)[/color]" % [
					_bb(str(gate.get("from", ""))),
					_bb(str(gate.get("to", ""))),
					_bb(str(gate.get("gate_id", "")))
				]
			)

	# ПРОГРЕССИЯ

	lines.append("")
	lines.append(_section("ПРОГРЕССИЯ"))

	lines.append(_metric(
		"Статус достижимости",
		progression.get("reachability_status", "UNKNOWN")
	))
	lines.append(_metric(
		"Исследовано состояний",
		progression.get("reachable_state_count", 0)
	))
	lines.append(_metric(
		"Состояний с целью",
		progression.get("goal_state_count", 0)
	))

	var shortest_steps := int(
		progression.get("shortest_goal_steps", -1)
	)

	lines.append(_metric(
		"Кратчайший путь в графе состояний",
		"нет найденного пути"
		if shortest_steps < 0
		else "%d переходов" % shortest_steps
	))

	lines.append(_muted(
		"Считаются переходы inspect / move / action, "
		+ "а не физическая длина маршрута."
	))

	lines.append(_metric(
		"Рёбер графа состояний",
		progression.get("state_graph_edge_count", 0)
	))
	lines.append(_metric(
		"Переходов действий",
		progression.get("action_transition_count", 0)
	))
	lines.append(_metric(
		"Переходов между локациями",
		progression.get("move_transition_count", 0)
	))
	lines.append(_metric(
		"Переходов осмотра",
		progression.get("inspect_transition_count", 0)
	))
	lines.append(_metric(
		"Достижимых действий",
		progression.get("reachable_action_count", 0)
	))
	lines.append(_metric(
		"Недостижимые действия",
		_format_ids(progression.get("unreachable_action_ids", []))
	))
	lines.append(_metric(
		"Максимум доступных действий в состоянии",
		progression.get("available_actions_peak_per_state", 0)
	))
	lines.append(_metric(
		"Среднее доступных действий",
		"%.2f" % float(
			progression.get(
				"average_available_actions_per_nonempty_state",
				0.0
			)
		)
	))

	lines.append(_subheading("Распределение действий по сегментам"))

	var segments: Array = progression.get(
		"action_distribution_by_segment",
		[]
	)

	if segments.is_empty():
		lines.append(_muted(
			"Нет действий с распределением по сегментам."
		))
	else:
		for segment_value: Variant in segments:
			if typeof(segment_value) != TYPE_DICTIONARY:
				continue

			var segment: Dictionary = segment_value

			lines.append(
				(
					"• [color=#A8C8E2]%s[/color]  "
					+ "всего: %d · достижимо: %d · недостижимо: %d"
				) % [
					_bb(str(segment.get("segment_id", ""))),
					int(segment.get("declared_action_count", 0)),
					int(segment.get("reachable_action_count", 0)),
					int(segment.get("unreachable_action_count", 0))
				]
			)

	# РИТМ

	lines.append("")
	lines.append(_section("РИТМ И INTENSITY"))

	lines.append(_metric(
		"Декларированных beats",
		rhythm.get("beat_count", 0)
	))

	var type_counts_value: Variant = rhythm.get(
		"beat_type_counts",
		{}
	)

	var type_counts: Dictionary = (
		type_counts_value
		if typeof(type_counts_value) == TYPE_DICTIONARY
		else {}
	)

	if not type_counts.is_empty():
		var type_parts: Array[String] = []

		for beat_type: String in type_counts:
			type_parts.append(
				"%s: %d" % [
					_bb(beat_type),
					int(type_counts[beat_type])
				]
			)

		lines.append(_metric(
			"Типы beats",
			" · ".join(type_parts)
		))

	lines.append(_subheading("Сводка каналов"))

	var channel_value: Variant = rhythm.get(
		"channel_summary",
		{}
	)

	var channel_summary: Dictionary = (
		channel_value
		if typeof(channel_value) == TYPE_DICTIONARY
		else {}
	)

	if channel_summary.is_empty():
		lines.append(_muted("Каналы intensity не заданы."))
	else:
		for channel_id: String in channel_summary:
			var channel: Dictionary = channel_summary[channel_id]

			lines.append(
				(
					"• [color=#A8C8E2]%s[/color]  "
					+ "сумма: %.2f · среднее: %.2f · пик: %.2f"
				) % [
					_bb(channel_id),
					float(channel.get("total", 0.0)),
					float(channel.get("average_per_beat", 0.0)),
					float(channel.get("peak_single_beat", 0.0))
				]
			)

	var empty_beats: Array = rhythm.get(
		"beats_without_actions",
		[]
	)

	if not empty_beats.is_empty():
		lines.append(_metric(
			"Beats без привязанных действий",
			_format_ids(empty_beats)
		))

	lines.append(_subheading("Последовательность beats"))

	var beats: Array = rhythm.get("beat_profile", [])

	if beats.is_empty():
		lines.append(_muted(
			"В сценарии нет деклараций beats."
		))
	else:
		for beat_value: Variant in beats:
			if typeof(beat_value) != TYPE_DICTIONARY:
				continue

			var beat: Dictionary = beat_value

			var beat_title := "%02d · %s · %s" % [
				int(beat.get("index", 0)) + 1,
				_bb(str(beat.get("id", ""))),
				_bb(str(beat.get("type", "")))
			]

			lines.append(
				"[color=#83C8F4][b]%s[/b][/color]" % beat_title
			)

			var purpose := str(beat.get("purpose", ""))

			if not purpose.is_empty():
				lines.append("  %s" % _bb(purpose))

			var action_ids: Array = beat.get("action_ids", [])

			lines.append(
				"  [color=#91A0B2]Действия: %s[/color]"
				% _format_ids(action_ids)
			)

			var intensity_value: Variant = beat.get(
				"intensity",
				{}
			)

			var intensity: Dictionary = (
				intensity_value
				if typeof(intensity_value) == TYPE_DICTIONARY
				else {}
			)

			if not intensity.is_empty():
				var intensity_parts: Array[String] = []

				for channel_id: String in intensity:
					intensity_parts.append(
						"%s %.2f" % [
							_bb(channel_id),
							float(intensity[channel_id])
						]
					)

				lines.append(
					"  [color=#91A0B2]Intensity: %s[/color]"
					% " · ".join(intensity_parts)
				)

	var note := str(rhythm.get("interpretation_note", ""))

	if not note.is_empty():
		lines.append("")
		lines.append(_muted(note))

	lines.append("")
	lines.append(_muted(
		"Проверка валидатора: %s · ошибок: %d · предупреждений: %d"
		% [
			str(result.get("status", "UNKNOWN")),
			int(result.get("error_count", 0)),
			int(result.get("warning_count", 0))
		]
	))

	_view.text = "\n".join(lines)


func _section(value: String) -> String:
	return "[color=#83C8F4][b]%s[/b][/color]" % _bb(value)


func _subheading(value: String) -> String:
	return (
		"\n[color=#A8C8E2][b]%s[/b][/color]"
		% _bb(value)
	)


func _metric(label: String, value: Variant) -> String:
	return (
		"[color=#91A0B2]%s:[/color] "
		+ "[color=#E4EAF2]%s[/color]"
	) % [
		_bb(label),
		_bb(str(value))
	]


func _muted(value: String) -> String:
	return "[color=#91A0B2]%s[/color]" % _bb(value)


func _error(value: String) -> String:
	return "[color=#F08080]%s[/color]" % _bb(value)


func _format_ids(value: Variant) -> String:
	if typeof(value) != TYPE_ARRAY or value.is_empty():
		return "—"

	var parts: Array[String] = []

	for item: Variant in value:
		parts.append(_bb(str(item)))

	return ", ".join(parts)


func _bb(value: String) -> String:
	return value.replace("[", "[lb]").replace("]", "[rb]")
