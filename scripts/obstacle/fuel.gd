extends RigidBody2D

signal fuel_touched(sign: Signal)

var size: float = 50

func _on_fuel_touched(sign: Signal) -> void:
	sign.emit(size)
	queue_free()
