extends "res://scripts/obstacle/black_hole.gd"

signal add_score_signal(team_id,value)

func _on_body_entered(body:Node2D) -> void:
	if body.is_in_group("veg"):
		add_score_signal.emit(body.team_id,1)


