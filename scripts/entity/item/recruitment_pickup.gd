class_name RecruitmentPickup
extends Area2D

enum Kind { HEAL, ATTACK }

const HEART_ICON: Texture2D = preload("res://resource/icon/icon_heart.png")
const ATTACK_ICON: Texture2D = preload("res://resource/icon/Missile.png")
const LIFETIME_SECONDS: float = 18.0

signal picked(kind: Kind, amount: float)

var kind: Kind = Kind.HEAL
var amount: float = 40.0
var _age: float = 0.0
var _claimed: bool = false

@onready var _sprite: Sprite2D = $Sprite2D


func _ready() -> void:
	_sprite.texture = HEART_ICON if kind == Kind.HEAL else ATTACK_ICON
	_sprite.modulate = Color(0.38, 1.0, 0.65) if kind == Kind.HEAL else Color(1.0, 0.76, 0.28)
	_sprite.scale = Vector2.ONE * (2.7 if kind == Kind.HEAL else 0.08)
	body_entered.connect(_on_body_entered)


func _process(delta: float) -> void:
	_age += delta
	if _age >= LIFETIME_SECONDS:
		queue_free()
		return
	_sprite.position.y = sin(_age * 3.0) * 5.0
	if _age > LIFETIME_SECONDS - 3.0:
		_sprite.modulate.a = 0.4 + 0.6 * absf(sin(_age * 8.0))


func _on_body_entered(body: Node2D) -> void:
	if _claimed or not (body is Ship) or not (body as Ship).use_player_pilot:
		return
	_claimed = true
	picked.emit(kind, amount)
	queue_free()
