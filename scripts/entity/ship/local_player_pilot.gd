class_name LocalPlayerPilot
extends PlayerMousePilot

## 联机本机驾驶员：测试场景的鼠标 + LMB + QWER，再加上空格打 slot 0。
## 手柄由 PlayerInputMultiplayerSynchronizer 合并进同一份 ShipCommand。


func poll_command(ship: Node2D) -> ShipCommand:
	return PlayerInputService.write_command(ship, command, true)
