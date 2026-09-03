@tool
extends Node2D

## 静态预览：在编辑器里调受击圈材质和箭头，不必进战斗。
## 选中 Ring 的 Shader 参数，或改本节点的 ring_radius / arrow_height_px / intensity。

const ARROW_TEXTURE: Texture2D = preload("res://resource/icon/enemy_arrow.png")
const TEXTURE_FORWARD_OFFSET := PI * 0.5

@export var ring_radius: float = 275.75:
	set(value):
		ring_radius = maxf(8.0, value)
		_refresh()

@export var arrow_radius: float = 296.0:
	set(value):
		arrow_radius = maxf(8.0, value)
		_refresh()

@export var arrow_height_px: float = 38.5:
	set(value):
		arrow_height_px = maxf(4.0, value)
		_refresh()

@export_range(0.0, 1.0, 0.01) var intensity: float = 0.12:
	set(value):
		intensity = value
		_apply_intensity()

@export_range(1, 12, 1) var arrow_count: int = 6:
	set(value):
		arrow_count = clampi(value, 1, 12)
		_refresh()

@export var arrow_color: Color = Color(0.92, 0.18, 0.16, 0.61):
	set(value):
		arrow_color = value
		_refresh()

@onready var _ring: Sprite2D = $Ring
@onready var _arrows: Node2D = $Arrows


func _ready() -> void:
	_refresh()


func _refresh() -> void:
	if not is_inside_tree():
		return
	if _ring == null or _arrows == null:
		_ring = get_node_or_null("Ring") as Sprite2D
		_arrows = get_node_or_null("Arrows") as Node2D
	if _ring == null or _arrows == null:
		return
	_layout_ring()
	_layout_arrows()
	_apply_intensity()


func _layout_ring() -> void:
	var tex := _ring.texture
	var tex_w := float(tex.get_width()) if tex else 256.0
	var s := (ring_radius * 2.0) / tex_w
	_ring.scale = Vector2(s, s)


func _layout_arrows() -> void:
	while _arrows.get_child_count() > arrow_count:
		var extra := _arrows.get_child(_arrows.get_child_count() - 1)
		_arrows.remove_child(extra)
		extra.free()
	while _arrows.get_child_count() < arrow_count:
		var arrow := Sprite2D.new()
		arrow.texture = ARROW_TEXTURE
		arrow.centered = true
		arrow.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		_arrows.add_child(arrow)
		arrow.owner = owner if owner else self
	var tex_h := float(ARROW_TEXTURE.get_height())
	var s := arrow_height_px / tex_h if tex_h > 0.0 else 0.09
	for i in _arrows.get_child_count():
		var arrow := _arrows.get_child(i) as Sprite2D
		if arrow == null:
			continue
		var angle := TAU * float(i) / float(arrow_count)
		arrow.position = Vector2.from_angle(angle) * arrow_radius
		arrow.rotation = angle + TEXTURE_FORWARD_OFFSET
		arrow.scale = Vector2(s, s)
		arrow.modulate = arrow_color
		arrow.texture = ARROW_TEXTURE


func _apply_intensity() -> void:
	if _ring == null:
		return
	var mat := _ring.material as ShaderMaterial
	if mat:
		mat.set_shader_parameter("intensity", intensity)
