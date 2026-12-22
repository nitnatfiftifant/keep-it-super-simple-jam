extends "res://abstract_level/model/quest_model.gd"
class_name LevelModel

const SurvivalModelScript = preload("res://abstract_level/model/survival_model.gd")
const LevelDesignModelScript = preload("res://abstract_level/model/level_design_model.gd")
const LevelDesignValidatorScript = preload("res://abstract_level/validation/level_design_validator.gd")

var survival: SurvivalModel
var level_design: Variant = null
var level_design_load_issues: Array = []

func _init() -> void:
	survival = SurvivalModelScript.new()

static func from_dictionary(data: Dictionary) -> LevelModel:
	var model := LevelModel.new()
	var quest_data: Variant = data.get("quest", data)
	if typeof(quest_data) != TYPE_DICTIONARY:
		model.source_issues.append({"severity": "ERROR", "code": "QUEST_LAYER_INVALID", "message": "Поле quest должно быть словарём квестового слоя."})
		quest_data = {}
	model.load_from_dictionary(quest_data)

	var survival_data: Variant = data.get("survival", {})
	if typeof(survival_data) != TYPE_DICTIONARY:
		model.source_issues.append({"severity": "ERROR", "code": "SURVIVAL_LAYER_INVALID", "message": "Поле survival должно быть словарём survival-слоя."})
		survival_data = {}
	model.survival = SurvivalModelScript.from_dictionary(survival_data)

	var design_data: Variant = data.get("level_design", null)
	if design_data != null:
		if typeof(design_data) != TYPE_DICTIONARY:
			model.level_design_load_issues.append({"severity": "ERROR", "code": "LEVEL_DESIGN_LAYER_INVALID", "message": "Поле level_design должно быть словарём.", "entity_ids": []})
		else:
			model.level_design = LevelDesignModelScript.from_dictionary(design_data)
	return model

func validate_level_design() -> Array:
	var issues: Array = level_design_load_issues.duplicate(true)
	if level_design != null:
		issues.append_array(LevelDesignValidatorScript.validate(self, level_design))
	return issues

func set_level_design_from_dictionary(data: Dictionary) -> void:
	level_design_load_issues.clear()
	level_design = LevelDesignModelScript.from_dictionary(data)
