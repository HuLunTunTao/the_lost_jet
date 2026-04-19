extends Node

# 服务器主场景的根节点。持有 Dashboard 子节点；真正的房间状态在 /root/NetRoot/Rooms。

func _ready() -> void:
	GameLog.info("server", "ServerRoot ready")
