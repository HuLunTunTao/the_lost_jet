class_name NpcState
extends Node

## 状态机子节点基类。tick 返回下一状态节点名，空字符串表示保持。
## pilot 实参是 NpcPilot；签名不写类型，避免与 NpcPilot 循环解析。

func state_id() -> String:
	return name


func enter(_pilot, _ship: Ship) -> void:
	pass


func exit(_pilot, _ship: Ship) -> void:
	pass


func tick(_pilot, _ship: Ship, _delta: float) -> String:
	return ""


func pick_target(pilot, _ship: Ship) -> Ship:
	if pilot.perception.primary_target != null and is_instance_valid(pilot.perception.primary_target):
		return pilot.perception.primary_target
	return null


func fill_intent(_pilot, ship: Ship, intent: NpcIntent) -> void:
	intent.mode = NpcIntent.Mode.IDLE
	intent.move_goal = ship.global_position
	intent.allow_fire = false
	intent.allow_thrust = false
