extends RefCounted
class_name LevelValidator

static func validate(model: LevelModel, max_states: int = 10000) -> Dictionary:
	var issues: Array = model.validate_structure()
	_check_reveal_before_key(model, issues)

	var has_structural_error := false
	for issue: Dictionary in issues:
		if str(issue.get("severity", "")) == "ERROR":
			has_structural_error = true
			break
	var reachability: Dictionary
	if has_structural_error:
		reachability = {"status": "SKIPPED_INVALID_MODEL", "explored_states": 0, "reason": "Reachability was skipped because structural errors must be fixed first."}
	else:
		reachability = ReachabilitySolver.solve(model, max_states)
	match str(reachability.get("status", "")):
		"NO_GOAL":
			issues.append(_issue("ERROR", "GOAL_NOT_DEFINED", str(reachability.get("reason", "No goal is configured.")), []))
		"UNREACHABLE":
			issues.append(_issue("ERROR", "GOAL_UNREACHABLE", str(reachability.get("reason", "The goal cannot be reached.")), model.goal_entity_ids))
		"INCONCLUSIVE":
			issues.append(_issue("WARNING", "REACHABILITY_INCONCLUSIVE", str(reachability.get("reason", "Reachability was not fully explored.")), []))

	var error_count := 0
	var warning_count := 0
	for issue: Dictionary in issues:
		if str(issue.get("severity", "")) == "ERROR":
			error_count += 1
		elif str(issue.get("severity", "")) == "WARNING":
			warning_count += 1

	return {
		"valid": error_count == 0,
		"error_count": error_count,
		"warning_count": warning_count,
		"issues": issues,
		"reachability": reachability
	}

static func _check_reveal_before_key(model: LevelModel, issues: Array) -> void:
	for raw_relation: Variant in model.relations:
		if typeof(raw_relation) != TYPE_DICTIONARY:
			continue
		var relation: Dictionary = raw_relation
		if str(relation.get("type", "")) != "unlocks":
			continue
		var key_id := str(relation.get("source", ""))
		var gate_id := str(relation.get("target", ""))
		var key: Dictionary = model.get_entity(key_id)
		var gate: Dictionary = model.get_entity(gate_id)
		if str(key.get("type", "")) != "item_key" or str(gate.get("type", "")) != "gate":
			continue
		var policy := str(gate.get("reveal_policy", "STRICT"))
		if policy == "EXEMPT":
			continue
		if policy != "STRICT":
			issues.append(_issue("WARNING", "REVEAL_POLICY_NOT_IMPLEMENTED", "Gate %s uses reveal policy %s, which is not yet validated." % [gate_id, policy], [key_id, gate_id]))
			continue

		var has_reveal_prerequisite := false
		for action: Dictionary in model.actions.values():
			if str(action.get("verb", "")) != "take" or str(action.get("target_id", "")) != key_id:
				continue
			if _condition_contains_reveal(action.get("prerequisite", {}), gate_id):
				has_reveal_prerequisite = true
				break
		if not has_reveal_prerequisite:
			issues.append(_issue("WARNING", "D01_REVEAL_BEFORE_KEY", "Key %s can be acquired without first discovering gate %s." % [key_id, gate_id], [key_id, gate_id]))

static func _condition_contains_reveal(condition: Variant, entity_id: String) -> bool:
	if typeof(condition) != TYPE_DICTIONARY:
		return false
	var expr: Dictionary = condition
	var op := str(expr.get("op", ""))
	if op == "ENTITY_REVEALED":
		return str(expr.get("entity_id", "")) == entity_id
	if op == "ALL":
		for child: Variant in expr.get("children", []):
			if _condition_contains_reveal(child, entity_id):
				return true
		return false
	if op == "ANY":
		var children: Array = expr.get("children", [])
		if children.is_empty():
			return false
		for child: Variant in children:
			if not _condition_contains_reveal(child, entity_id):
				return false
		return true
	return false

static func _issue(severity: String, code: String, message: String, entity_ids: Array) -> Dictionary:
	return {"severity": severity, "code": code, "message": message, "entity_ids": entity_ids}
