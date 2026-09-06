class_name SpaceStation
extends Building

## 太空站：整栋共享 Building HP；中枢碰撞留空，飞船才能飞进出入口。
## 炮台继承 team_id；进出流程尚未做，闸门只在控制台打印。

const _Hull := preload("res://scripts/entity/ship/npc/npc_hull.gd")

@onready var _hull: Sprite2D = $Hull
@onready var _portal: Area2D = $Portal

@export var portal_print: bool = true


func _ready() -> void:
	super._ready()
	if _portal:
		if not _portal.body_entered.is_connected(_on_portal_body_entered):
			_portal.body_entered.connect(_on_portal_body_entered)
		if not _portal.body_exited.is_connected(_on_portal_body_exited):
			_portal.body_exited.connect(_on_portal_body_exited)


func notify_gate(ship: Ship, action: String) -> void:
	if ship == null or not portal_print:
		return
	print("[station] %s %s team=%d" % [action, ship.name, ship.team_id])


func _on_portal_body_entered(body: Node2D) -> void:
	if body is Ship:
		notify_gate(body as Ship, "enter")


func _on_portal_body_exited(body: Node2D) -> void:
	if body is Ship:
		notify_gate(body as Ship, "exit")


func _flash() -> void:
	if _hull == null:
		return
	if _flash_tween != null and _flash_tween.is_valid():
		_flash_tween.kill()
	_hull.modulate = Color(1.0, 0.55, 0.55, 1.0)
	_flash_tween = create_tween()
	_flash_tween.tween_property(_hull, "modulate", Color.WHITE, 0.18)


func restore() -> void:
	super.restore()
	_Hull.bump_epoch(self)
	if _portal:
		_portal.monitoring = true
		_portal.visible = true
	if _hull:
		_hull.modulate = Color.WHITE
	for child in get_children():
		if child is StationTurret:
			(child as StationTurret).restore()
		elif child.has_method("restore"):
			child.restore()


func _destroy() -> void:
	super._destroy()
	_Hull.bump_epoch(self)
	if _portal:
		_portal.monitoring = false
		_portal.visible = false
	if _hull:
		_hull.modulate = debris_modulate
	for child in get_children():
		if child.has_method("wreck"):
			child.wreck()
