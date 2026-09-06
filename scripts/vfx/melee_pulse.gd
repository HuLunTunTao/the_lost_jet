@tool
extends Node2D

const _Probe := preload("res://scripts/debug/perf_probe.gd")

## 近战脉冲圈：外沿对齐伤害半径。场景里看到的就是开火峰值，然后淡出。

const TEX_SIZE := 64.0
const DEFAULT_RADIUS := 160.0

@export var duration: float = 0.16
@export var preview_radius: float = DEFAULT_RADIUS:
	set(value):
		preview_radius = maxf(1.0, value)
		if Engine.is_editor_hint():
			_layout(preview_radius)

var _sprite: Sprite2D
var _material: ShaderMaterial
var _age: float = 0.0
var _playing: bool = false
var _peak_intensity: float = 1.0


func _ready() -> void:
	_ensure_ring()
	_layout(preview_radius)
	visible = true
	if Engine.is_editor_hint():
		set_process(false)


func play(radius: float, color: Color) -> void:
	_ensure_ring()
	_layout(radius)
	if _material:
		_material.set_shader_parameter("flash_color", color)
		_peak_intensity = float(_material.get_shader_parameter("intensity"))
		_material.set_shader_parameter("intensity", _peak_intensity)
	visible = true
	_age = 0.0
	_playing = true
	set_process(true)


func _process(delta: float) -> void:
	if Engine.is_editor_hint() or not _playing:
		return
	var started := _Probe.begin()
	_age += delta
	var t := clampf(_age / maxf(duration, 0.001), 0.0, 1.0)
	var env := 1.0 if t < 0.55 else 1.0 - ((t - 0.55) / 0.45)
	if _material:
		_material.set_shader_parameter("intensity", _peak_intensity * env)
	if t >= 1.0:
		queue_free()
	_Probe.end(&"MeleePulse.process", started)


func _ensure_ring() -> void:
	if _sprite != null:
		return
	_sprite = get_node_or_null("Ring") as Sprite2D
	if _sprite == null:
		_sprite = Sprite2D.new()
		_sprite.name = "Ring"
		_sprite.centered = true
		add_child(_sprite)
	if _sprite.texture == null:
		_sprite.texture = _white_square()
	var mat := _sprite.material as ShaderMaterial
	if mat == null:
		mat = load("res://resource/shader/fx/melee_pulse_ring_material.tres") as ShaderMaterial
	if Engine.is_editor_hint():
		_material = mat
	else:
		_material = mat.duplicate() as ShaderMaterial if mat else ShaderMaterial.new()
	if _material == null:
		_material = ShaderMaterial.new()
	if _material.shader == null:
		_material.shader = load("res://resource/shader/fx/melee_pulse_ring.gdshader")
	_sprite.material = _material
	z_index = 20


func _layout(radius: float) -> void:
	if _sprite == null:
		_sprite = get_node_or_null("Ring") as Sprite2D
	if _sprite == null or _sprite.texture == null:
		return
	var size := _sprite.texture.get_size().x
	if size <= 0.0:
		size = TEX_SIZE
	_sprite.scale = Vector2.ONE * ((maxf(radius, 1.0) * 2.0) / size)


func _white_square() -> ImageTexture:
	var image := Image.create(int(TEX_SIZE), int(TEX_SIZE), false, Image.FORMAT_RGBA8)
	image.fill(Color.WHITE)
	return ImageTexture.create_from_image(image)
