class_name Pilot
extends Node

## 把输入写成 ShipCommand。玩家 / NPC 各自覆盖 poll_command。
var command: ShipCommand = ShipCommand.new()


func poll_command(_ship: Node2D) -> ShipCommand:
	return command
