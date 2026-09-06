@tool
class_name SpacePlanet
extends Node2D

## 太空行星：改自 HyperlinkYourHeart 的 Animated Pixel Art Planet（CC0）。
## https://godotshaders.com/shader/animated-pixel-art-planet/
## 选中本节点即可调颜色、大小、精细程度、动画速度。

const BASE_SURFACE_ROTATION := 0.04
const BASE_CLOUD_ROTATION := 0.03
const BASE_CLOUD_FLUCTUATION := 0.03

@export_group("大小")
@export_range(64.0, 4000.0, 8.0, "or_greater", "suffix:px") var body_diameter: float = 720.0:
	set(value):
		body_diameter = maxf(value, 32.0)
		_apply_size()

@export_group("颜色")
@export var abyss_color: Color = Color(0.02, 0.05, 0.16, 1.0):
	set(value):
		abyss_color = value
		_apply_look()
@export var ocean_color: Color = Color(0.07, 0.22, 0.48, 1.0):
	set(value):
		ocean_color = value
		_apply_look()
@export var coast_color: Color = Color(0.14, 0.48, 0.42, 1.0):
	set(value):
		coast_color = value
		_apply_look()
@export var land_color: Color = Color(0.25, 0.52, 0.22, 1.0):
	set(value):
		land_color = value
		_apply_look()
@export var highland_color: Color = Color(0.55, 0.50, 0.32, 1.0):
	set(value):
		highland_color = value
		_apply_look()
@export var ice_color: Color = Color(0.86, 0.89, 0.92, 1.0):
	set(value):
		ice_color = value
		_apply_look()
@export var cloud_dark_color: Color = Color(0.72, 0.76, 0.84, 1.0):
	set(value):
		cloud_dark_color = value
		_apply_look()
@export var cloud_bright_color: Color = Color(0.93, 0.95, 0.98, 1.0):
	set(value):
		cloud_bright_color = value
		_apply_look()
@export var atmosphere_inner_color: Color = Color(0.35, 0.55, 0.95, 0.85):
	set(value):
		atmosphere_inner_color = value
		_apply_look()
@export var atmosphere_outer_color: Color = Color(0.75, 0.88, 1.0, 0.2):
	set(value):
		atmosphere_outer_color = value
		_apply_look()

@export_group("云层")
@export_range(0.0, 1.0, 0.01) var cloud_cover: float = 0.3:
	set(value):
		cloud_cover = clampf(value, 0.0, 1.0)
		_apply_look()
@export var cloud_shadows: bool = true:
	set(value):
		cloud_shadows = value
		_apply_look()

@export_group("精细程度")
## 越大格子越细。
@export_range(16.0, 1000.0, 1.0) var pixel_cells: float = 96.0:
	set(value):
		pixel_cells = clampf(value, 16.0, 1000.0)
		_apply_look()
## 越大地表噪声越碎。
@export_range(4, 48, 1) var surface_cells: int = 10:
	set(value):
		surface_cells = clampi(value, 4, 48)
		_apply_look()
## 关闭第二层噪声可明显降低 Compatibility 下的填充成本。
@export var surface_secondary: bool = true:
	set(value):
		surface_secondary = value
		_apply_look()

@export_group("动画速度")
## 自转、云层移动、云形变化一起乘这个倍率。
@export_range(0.0, 4.0, 0.01) var animation_speed: float = 1.0:
	set(value):
		animation_speed = maxf(value, 0.0)
		_apply_look()

@export_group("光照")
@export var sun_direction: Vector3 = Vector3(1.0, 0.2, -0.3):
	set(value):
		sun_direction = value
		_apply_look()


func _ready() -> void:
	_apply_size()
	_apply_look()


func _apply_size() -> void:
	var sprite := _core()
	if sprite == null:
		return
	var span := 512.0
	if sprite.texture != null:
		var tex := sprite.texture.get_size()
		span = maxf(tex.x, tex.y)
	if span <= 0.0:
		span = 512.0
	var s := body_diameter / span
	sprite.scale = Vector2(s, s)


func _apply_look() -> void:
	var mat := _owned_material()
	if mat == null:
		return
	mat.set_shader_parameter("surface_palette", _row_palette([
		abyss_color, ocean_color, coast_color, land_color, highland_color, ice_color
	]))
	mat.set_shader_parameter("cloud_1_palette", _row_palette([
		cloud_dark_color, cloud_bright_color
	]))
	mat.set_shader_parameter("cloud_2_palette", _row_palette([
		cloud_dark_color, cloud_bright_color
	]))
	mat.set_shader_parameter("atmosphere_palette", _row_palette([
		atmosphere_inner_color, atmosphere_outer_color
	]))
	mat.set_shader_parameter("pixel_scale", pixel_cells)
	mat.set_shader_parameter("cloud_1_cover", cloud_cover)
	mat.set_shader_parameter("display_cloud_shadows", cloud_shadows)
	mat.set_shader_parameter("surface_secondary_enabled", surface_secondary)
	mat.set_shader_parameter("surface_primary_cell_amount", surface_cells)
	mat.set_shader_parameter("surface_secondary_cell_amount", surface_cells * 2)
	mat.set_shader_parameter("cloud_1_cell_amount", surface_cells)
	mat.set_shader_parameter("surface_rotation_speed", BASE_SURFACE_ROTATION * animation_speed)
	mat.set_shader_parameter("cloud_1_rotation_speed", BASE_CLOUD_ROTATION * animation_speed)
	mat.set_shader_parameter("cloud_1_fluctuation_speed", BASE_CLOUD_FLUCTUATION * animation_speed)
	mat.set_shader_parameter("sun_direction", sun_direction)


func _row_palette(colors: Array) -> ImageTexture:
	var n := maxi(colors.size(), 1)
	var img := Image.create(n, 1, false, Image.FORMAT_RGBA8)
	for i in n:
		var c: Color = colors[i] if i < colors.size() else Color.WHITE
		img.set_pixel(i, 0, c)
	return ImageTexture.create_from_image(img)


func _core() -> Sprite2D:
	return get_node_or_null("Core") as Sprite2D


func _owned_material() -> ShaderMaterial:
	var sprite := _core()
	if sprite == null:
		return null
	var mat := sprite.material as ShaderMaterial
	if mat == null:
		return null
	if mat.get_meta("space_planet_owned", false):
		return mat
	var copy := mat.duplicate() as ShaderMaterial
	copy.set_meta("space_planet_owned", true)
	sprite.material = copy
	return copy
