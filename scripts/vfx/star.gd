@tool
class_name SpaceStar
extends Node2D

## 太空恒星：内部对流纹理改自 miwls 的 LAVA shader animated（CC0）。
## https://godotshaders.com/shader/lava-shader-animated/
## 选中本节点即可调颜色、大小、精细程度、动画速度。

const BASE_WAVE_SPEED := 1.2
const BASE_NOISE_WAVE_SPEED := 0.8
const BASE_OSCILLATION_SPEED := 1.0
const BASE_SCROLL := Vector2(0.3, 0.15)

@export_group("大小")
@export_range(64.0, 4000.0, 8.0, "or_greater", "suffix:px") var body_diameter: float = 720.0:
	set(value):
		body_diameter = maxf(value, 32.0)
		_apply_size()

@export_group("颜色")
@export var dark_color: Color = Color(1.0, 0.133, 0.0, 1.0):
	set(value):
		dark_color = value
		_apply_look()
@export var mid_color: Color = Color(1.0, 0.467, 0.0, 1.0):
	set(value):
		mid_color = value
		_apply_look()
@export var bright_color: Color = Color(1.0, 0.933, 0.0, 1.0):
	set(value):
		bright_color = value
		_apply_look()
@export var glow_color: Color = Color(1.0, 0.55, 0.12, 1.0):
	set(value):
		glow_color = value
		_apply_look()
@export var corona_color: Color = Color(1.0, 0.18, 0.02, 1.0):
	set(value):
		corona_color = value
		_apply_look()

@export_group("精细程度")
## 越大格子越细。
@export_range(8.0, 128.0, 1.0) var pixel_cells: float = 56.0:
	set(value):
		pixel_cells = clampf(value, 8.0, 128.0)
		_apply_look()
## 越大对流花纹越碎。
@export_range(0.2, 8.0, 0.05) var noise_scale: float = 1.0:
	set(value):
		noise_scale = clampf(value, 0.2, 8.0)
		_apply_look()
## 越大颜色分层越细。
@export_range(2.0, 16.0, 1.0) var color_bands: float = 6.0:
	set(value):
		color_bands = clampf(value, 2.0, 16.0)
		_apply_look()

@export_group("动画速度")
## 对流、滚动、脉动一起乘这个倍率。
@export_range(0.0, 4.0, 0.01) var animation_speed: float = 1.0:
	set(value):
		animation_speed = maxf(value, 0.0)
		_apply_look()

@onready var core: Sprite2D = $Core


func _ready() -> void:
	_apply_size()
	_apply_look()


func _apply_size() -> void:
	if core == null or core.texture == null:
		return
	var tex := core.texture.get_size()
	var span := maxf(tex.x, tex.y)
	if span <= 0.0:
		return
	var s := body_diameter / span
	core.scale = Vector2(s, s)


func _apply_look() -> void:
	var mat := _owned_material()
	if mat == null:
		return
	mat.set_shader_parameter("noise_color_1", dark_color)
	mat.set_shader_parameter("noise_color_2", mid_color)
	mat.set_shader_parameter("noise_color_3", bright_color)
	mat.set_shader_parameter("outer_glow_primary", glow_color)
	mat.set_shader_parameter("outer_glow_secondary", corona_color)
	mat.set_shader_parameter("pixel_cells", pixel_cells)
	mat.set_shader_parameter("noise_scale", noise_scale)
	mat.set_shader_parameter("color_bands", color_bands)
	mat.set_shader_parameter("wave_speed", BASE_WAVE_SPEED * animation_speed)
	mat.set_shader_parameter("noise_wave_speed", BASE_NOISE_WAVE_SPEED * animation_speed)
	mat.set_shader_parameter("oscillation_speed", BASE_OSCILLATION_SPEED * animation_speed)
	mat.set_shader_parameter("scroll_x", BASE_SCROLL.x * animation_speed)
	mat.set_shader_parameter("scroll_y", BASE_SCROLL.y * animation_speed)


func _owned_material() -> ShaderMaterial:
	if core == null:
		return null
	var mat := core.material as ShaderMaterial
	if mat == null:
		return null
	if mat.get_meta("space_star_owned", false):
		return mat
	var copy := mat.duplicate() as ShaderMaterial
	copy.set_meta("space_star_owned", true)
	core.material = copy
	return copy
