class_name ShipCommand
extends RefCounted

## 本帧对舰船的输入意图。Pilot 写入，Ship 读取。
var aim_direction: Vector2 = Vector2.RIGHT
var thrusting: bool = false
var fire_slots: Array[bool]


func _init() -> void:
	fire_slots = [false, false, false, false]
