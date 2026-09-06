extends Ground

## 3 进攻型 vs 1 普通型验收场。镜头跟战斗，无玩家驾驶员。

@onready var _cam: Camera2D = $Camera2D
@onready var _normal: Ship = $NormalNpc


func _ready() -> void:
	super._ready()
	if _cam:
		_cam.make_current()


func _process(_delta: float) -> void:
	super._process(_delta)
	if _cam == null:
		return
	if is_instance_valid(_normal) and not _normal.is_dead:
		_cam.global_position = _normal.global_position
		return
	if not is_inside_tree():
		return
	var acc := Vector2.ZERO
	var n := 0
	for node in get_tree().get_nodes_in_group("plane"):
		if node is Ship and not (node as Ship).is_dead:
			acc += (node as Ship).global_position
			n += 1
	if n > 0:
		_cam.global_position = acc / float(n)
