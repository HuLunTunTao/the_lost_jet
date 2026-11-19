extends Ground

## 验收：玩家操控 Kla'ed 战列巡洋舰，三艘僚舰护卫，三艘敌舰来袭。
## 复用 Ground 的弹池和 HUD 绑定，相机仍跟玩家船上的 Camera2D。


func _ready() -> void:
	super._ready()
	var player := get_node_or_null("PlayerShip")
	if player == null:
		return
	var cam := player.get_node_or_null("Camera2D") as Camera2D
	if cam:
		cam.make_current()
