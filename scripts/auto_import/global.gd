extends Node

# 历史上保留的轻量全局数据（多人相关字段已迁到 Session）
var pre_path: String = "./"

var mode_dic: Dictionary = {
	0: "普通模式",
	1: "陨石模式",
}

# 游戏结算覆盖层（单机 / 多人都复用）
var game_result_overlay_scene: PackedScene = preload("res://scene/ui_component/game_result_overlay.tscn")


# 单机场景用这个方法把结算覆盖层挂进去；多人路径在 in_game_page 里直接实例化
func win_or_lose(_is_win: bool) -> void:
	var overlay = game_result_overlay_scene.instantiate()
	get_tree().current_scene.add_child(overlay)
