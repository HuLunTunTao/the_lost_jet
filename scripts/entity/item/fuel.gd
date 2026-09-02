extends "res://scripts/entity/item/base_item.gd"

@export var size_min = 40
@export var size_max = 5

func player_touch(player:CharacterBody2D):
	player.add_fuel_value(randf_range(size_min, size_max))
	queue_free()
