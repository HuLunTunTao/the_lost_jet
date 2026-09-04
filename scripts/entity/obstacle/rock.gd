extends RigidBody2D

## 关卡里直接拖 scene/entity/obstacle/rock.tscn。anchored 默认冻住，当静态障碍摆放。

@export var anchored: bool = true
var max_impact_speed : float = 100 #最大撞击速率

func _ready():
	add_to_group("obstacle")
	if anchored:
		freeze = true
		freeze_mode = RigidBody2D.FREEZE_MODE_STATIC
	if multiplayer.get_unique_id()!=1: # 非主机时 不处理物理
		process_mode=PROCESS_MODE_DISABLED



func _physics_process(delta: float) -> void:
	if Input.is_action_pressed("boom"):
		queue_free()



#速率超过最大撞击速率，则飞机爆炸
func _on_body_entered(body: Node2D) -> void:
	if body.is_in_group("plane"):
		if body.has_method("speed") and body.speed()>max_impact_speed:
			var host := get_tree().current_scene
			if host and host.has_method("lose"):
				host.lose()
