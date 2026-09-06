extends Node2D

## 烘焙爆炸精灵播放：单 AnimatedSprite2D，播完回池或自毁。

const _RecolorShader := preload("res://resource/shader/fx/explosion_sprite_recolor.gdshader")

var _sprite: AnimatedSprite2D
var _recolor_material: ShaderMaterial


func _ready() -> void:
	_sprite = $AnimatedSprite2D


func setup(
		frames: SpriteFrames,
		speed_scale: float = 1.0,
		random_flip: bool = true,
		blue: bool = false,
		autoplay: bool = true
	) -> void:
	var sprite := _ensure_sprite()
	if sprite == null:
		push_error("ExplosionSprite: missing AnimatedSprite2D child")
		queue_free()
		return
	visible = true
	sprite.sprite_frames = frames
	sprite.speed_scale = speed_scale
	self_modulate = Color.WHITE
	sprite.modulate = ExplosionFx.tint_for(blue)
	_apply_recolor(sprite, blue)
	sprite.flip_h = random_flip and randf() > 0.5
	if sprite.animation_finished.is_connected(_on_animation_finished):
		sprite.animation_finished.disconnect(_on_animation_finished)
	if not autoplay:
		sprite.stop()
		sprite.frame = 0
		return
	sprite.animation_finished.connect(_on_animation_finished, CONNECT_ONE_SHOT)
	sprite.play(&"default")


func recycle() -> void:
	var sprite := _ensure_sprite()
	if sprite:
		sprite.stop()
		sprite.frame = 0
		sprite.flip_h = false
		sprite.modulate = Color.WHITE
		sprite.material = null
		_apply_recolor(sprite, false)
	self_modulate = Color.WHITE
	visible = false
	scale = Vector2.ONE
	if get_parent():
		get_parent().remove_child(self)


func _apply_recolor(sprite: AnimatedSprite2D, blue: bool) -> void:
	if blue:
		if _recolor_material == null:
			_recolor_material = ShaderMaterial.new()
			_recolor_material.shader = _RecolorShader
		sprite.material = _recolor_material
		_recolor_material.set_shader_parameter(&"blue_amount", 1.0)
	else:
		sprite.material = null


func _on_animation_finished() -> void:
	if ExplosionFx.release_sprite_to_pool(self):
		return
	queue_free()


func _ensure_sprite() -> AnimatedSprite2D:
	if _sprite == null:
		_sprite = get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
	return _sprite
