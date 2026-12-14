extends Node

## F6 快捷入口：直接启动首版太空歌剧 RPG 切片并停靠在启明综合空间站。


func _ready() -> void:
	RpgSession.start_new_session.call_deferred(true)
