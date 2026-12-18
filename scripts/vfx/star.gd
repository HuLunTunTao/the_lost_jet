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

@export_group("世界身份")
## 仅在可玩重力井中设定的实例 ID；模板留空。
@export var entity_id: StringName
## 玩家看到的正式名称。
@export var display_name: String
@export_group("知识库")
## 实例独享的可选文案。
@export var codex_notes: KnowledgeNotes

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
		_apply_size()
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
var _cell_vp: SubViewport
var _cell_rect: ColorRect
var _bake_acc: float = 0.0
const BAKE_PERIOD := 1.0 / 15.0


func _ready() -> void:
	_ensure_cell_viewport()
	_apply_size()
	_apply_look()
	set_process(not Engine.is_editor_hint())


func _process(delta: float) -> void:
	if _cell_vp == null:
		return
	_bake_acc += delta
	if _bake_acc < BAKE_PERIOD:
		return
	_bake_acc = 0.0
	_cell_vp.render_target_update_mode = SubViewport.UPDATE_ONCE


func _cell_count() -> int:
	return maxi(int(round(pixel_cells)), 8)


func _ensure_cell_viewport() -> void:
	var sprite := _sprite()
	if sprite == null:
		return
	if _cell_vp != null and is_instance_valid(_cell_vp):
		return
	var source_mat := sprite.material as ShaderMaterial
	if _is_pixel_coverage(source_mat):
		source_mat = _cell_rect.material as ShaderMaterial if _cell_rect != null else null
	_cell_vp = SubViewport.new()
	_cell_vp.name = "CellViewport"
	_cell_vp.disable_3d = true
	_cell_vp.transparent_bg = true
	_cell_vp.handle_input_locally = false
	_cell_vp.gui_disable_input = true
	_cell_vp.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	_cell_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS if Engine.is_editor_hint() else SubViewport.UPDATE_ONCE
	_cell_vp.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	_cell_rect = ColorRect.new()
	_cell_rect.name = "Bake"
	_cell_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if source_mat:
		var copy := source_mat.duplicate() as ShaderMaterial
		copy.set_meta("space_star_owned", true)
		_cell_rect.material = copy
	sprite.material = null
	_cell_vp.add_child(_cell_rect)
	add_child(_cell_vp)
	sprite.texture = _cell_vp.get_texture()
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_keep_pixel_coverage(sprite)


func _sprite() -> Sprite2D:
	if core:
		return core
	return get_node_or_null("Core") as Sprite2D


func _apply_size() -> void:
	_ensure_cell_viewport()
	var sprite := _sprite()
	if sprite == null:
		return
	var cells := _cell_count()
	if _cell_vp:
		_cell_vp.size = Vector2i(cells, cells)
	if _cell_rect:
		_cell_rect.position = Vector2.ZERO
		_cell_rect.size = Vector2(cells, cells)
	var s := body_diameter / float(cells)
	sprite.scale = Vector2(s, s)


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
	_ensure_cell_viewport()
	var host: CanvasItem = _cell_rect
	if host == null:
		host = _sprite()
	if host == null:
		return null
	var mat := host.material as ShaderMaterial
	if mat == null:
		return null
	if mat.get_meta("space_star_owned", false):
		return mat
	var copy := mat.duplicate() as ShaderMaterial
	copy.set_meta("space_star_owned", true)
	host.material = copy
	return copy


func _is_pixel_coverage(material: Material) -> bool:
	var shader_material := material as ShaderMaterial
	return shader_material != null and shader_material.shader != null and shader_material.shader.resource_path.ends_with("pixel_coverage.gdshader")


func _keep_pixel_coverage(sprite: CanvasItem) -> void:
	# 编辑器里不挂，避免运行时材质写进场景。
	if Engine.is_editor_hint() or sprite == null or not is_inside_tree():
		return
	var coverage := get_node_or_null(^"/root/PixelCoverage")
	if coverage != null and coverage.has_method(&"ensure"):
		coverage.call(&"ensure", sprite)
