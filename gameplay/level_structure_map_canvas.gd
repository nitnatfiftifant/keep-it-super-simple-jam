extends Control

var workbench: Control

func _draw() -> void:
	if is_instance_valid(workbench) and workbench.has_method("draw_map"):
		workbench.call("draw_map", self)
