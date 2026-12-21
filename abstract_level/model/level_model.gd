extends "res://abstract_level/model/quest_model.gd"
class_name LevelModel

const SurvivalModelScript = preload("res://abstract_level/model/survival_model.gd")
var survival: SurvivalModel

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
	return model
