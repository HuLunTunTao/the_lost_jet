extends Node2D

## 验收：玩家开橙色船，五艘蓝护卫环绕挡弹，前方红船来袭。


func _ready() -> void:
	var player := get_node_or_null("PlayerShip")
	if player == null:
		return
	var cam := player.get_node_or_null("Camera2D") as Camera2D
	if cam:
		cam.make_current()
	var hud := get_node_or_null("PlayerHud")
	if hud is ShipAmmoHud and player is Ship:
		(hud as ShipAmmoHud).subject = player
