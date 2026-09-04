extends Node2D

## 验收：三艘 NPC 编队绕过场景里手摆的岩石与建筑抵达目的地。

@onready var _cam: Camera2D = $Camera2D
@onready var _formation: NpcFormation = $Formation
@onready var _status: Label = $HudLayer/StatusLabel

var _started_msec: int = 0


func _ready() -> void:
	_started_msec = Time.get_ticks_msec()
	if _cam:
		_cam.make_current()
	if _formation:
		_formation.arrived.connect(_on_arrived)


func _process(_delta: float) -> void:
	if _cam == null or _formation == null:
		return
	_cam.global_position = _cam.global_position.lerp(_formation.anchor_position, 0.12)


func _on_arrived() -> void:
	var sec := (Time.get_ticks_msec() - _started_msec) / 1000.0
	if _status:
		_status.text = "ARRIVED  %.1fs" % sec
