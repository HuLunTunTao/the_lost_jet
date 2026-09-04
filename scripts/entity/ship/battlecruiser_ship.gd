class_name BattlecruiserShip
extends Ship

## Kla'ed 战列巡洋舰：船体与引擎分层，引擎条带单独播放 thrust 动画。

@onready var engine_sprite: AnimatedSprite2D = $RotationNode/EngineSprite

var _engine_tick: float = 0.0


func _apply_visuals() -> void:
	super._apply_visuals()
	if engine_sprite == null:
		return
	engine_sprite.visible = false
	if engine_sprite.sprite_frames and engine_sprite.sprite_frames.has_animation(&"jet0"):
		engine_sprite.animation = &"jet0"
		engine_sprite.frame = 0


func _move(delta: float) -> void:
	super._move(delta)
	if sprite:
		sprite.frame = 0
	_update_engine_visual(is_thrusting and fuel_amount > 0.0, delta)


func _flash() -> void:
	took_hit.emit()
	if sprite == null:
		return
	var hit_color := Color(1.0, 0.45, 0.45, 1.0)
	sprite.modulate = hit_color
	if engine_sprite:
		engine_sprite.modulate = hit_color
	if _flash_tween != null and _flash_tween.is_valid():
		_flash_tween.kill()
	_flash_tween = create_tween()
	_flash_tween.tween_property(sprite, "modulate", Color.WHITE, 0.18)
	if engine_sprite:
		_flash_tween.parallel().tween_property(engine_sprite, "modulate", Color.WHITE, 0.18)


func _update_engine_visual(thrusting: bool, delta: float) -> void:
	if engine_sprite == null or engine_sprite.sprite_frames == null:
		return
	if not engine_sprite.sprite_frames.has_animation(&"jet0"):
		return
	var frame_count := engine_sprite.sprite_frames.get_frame_count(&"jet0")
	if not thrusting or frame_count <= 0:
		engine_sprite.visible = false
		engine_sprite.frame = 0
		_engine_tick = 0.0
		return
	engine_sprite.visible = true
	_engine_tick += delta
	var speed := engine_sprite.sprite_frames.get_animation_speed(&"jet0")
	if speed <= 0.0:
		speed = 12.0
	engine_sprite.frame = int(_engine_tick * speed) % frame_count
