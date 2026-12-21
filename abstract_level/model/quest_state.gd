extends "res://abstract_level/model/world_state.gd"
class_name QuestState

func initialize_for_level(model: QuestModel) -> void:
	if model.is_spatialized():
		enter_location(model.start_location_id, model)
