extends RigidBody2D

signal fuel_touched(sign: Signal)

@export var size_min = 40
@export var size_max = 5

func _on_fuel_touched(sign: Signal) -> void:
	sign.emit(randf_range(size_min, size_max))
	queue_free()
