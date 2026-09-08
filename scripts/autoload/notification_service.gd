extends Node

## 全局通知入口：在当前场景挂载 NotificationHud，场景切换时自动重建。

const HUD_SCENE: PackedScene = preload("res://scene/ui/hud/notification_hud.tscn")

var _hud: CanvasLayer


func _ready() -> void:
	get_tree().scene_changed.connect(_on_scene_changed)


func show(
	title: String,
	hint: String = "",
	duration: float = 2.8,
	style: int = 0,
	replace: bool = true,
) -> void:
	var hud := _ensure_hud()
	if hud == null:
		return
	hud.call("push", title, hint, duration, style, replace)


func peek_hud() -> CanvasLayer:
	return _hud if is_instance_valid(_hud) else null


func _on_scene_changed() -> void:
	if _hud != null and is_instance_valid(_hud):
		_hud.queue_free()
	_hud = null


func _ensure_hud() -> CanvasLayer:
	var tree := get_tree()
	if tree == null:
		return null
	var host := tree.current_scene if tree.current_scene != null else tree.root
	if host == null:
		return null
	if _hud != null and is_instance_valid(_hud) and _hud.get_parent() == host:
		return _hud
	if _hud != null and is_instance_valid(_hud):
		_hud.queue_free()
		_hud = null
	_hud = HUD_SCENE.instantiate() as CanvasLayer
	host.add_child(_hud)
	return _hud
