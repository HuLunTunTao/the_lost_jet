class_name LocalPlayerPilot
extends PlayerMousePilot

## 联机本机驾驶员：测试场景的鼠标 + LMB + QWER，再加上空格打 slot 0。
## 手柄由 PlayerInputMultiplayerSynchronizer 合并进同一份 ShipCommand。


func poll_command(ship: Node2D) -> ShipCommand:
	super.poll_command(ship)
	if ship.get_window().has_focus() and Input.is_action_just_pressed("fire"):
		command.fire_slots[0] = true
	return command
