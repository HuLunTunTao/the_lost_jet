class_name SpaceBackground
extends ColorRect

## 星空着色跑在较低分辨率的 SubViewport 上，再拉伸到全屏。星点仍按设计分辨率采样。

@export var bake_divisor: int = 2

var _vp: SubViewport
var _inner: ColorRect
var _view: TextureRect
var _bake_acc: float = 0.0
const BAKE_PERIOD := 1.0 / 30.0


func _ready() -> void:
	_ensure_bake()
	call_deferred("_sync_sizes")
	set_process(true)


func _process(delta: float) -> void:
	if _vp == null:
		return
	_bake_acc += delta
	if _bake_acc < BAKE_PERIOD:
		return
	_bake_acc = 0.0
	_vp.render_target_update_mode = SubViewport.UPDATE_ONCE


func shader_material() -> ShaderMaterial:
	_ensure_bake()
	if _inner and _inner.material is ShaderMaterial:
		return _inner.material as ShaderMaterial
	return material as ShaderMaterial


func _ensure_bake() -> void:
	if _vp != null and is_instance_valid(_vp):
		return
	var source := material as ShaderMaterial
	if source == null:
		return
	material = null
	color = Color(0, 0, 0, 0)
	_vp = SubViewport.new()
	_vp.name = "StarfieldViewport"
	_vp.disable_3d = true
	_vp.transparent_bg = false
	_vp.handle_input_locally = false
	_vp.gui_disable_input = true
	_vp.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	_inner = ColorRect.new()
	_inner.name = "Bake"
	_inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_inner.material = source
	_vp.add_child(_inner)
	add_child(_vp)
	_view = TextureRect.new()
	_view.name = "StarfieldView"
	_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_view.set_anchors_preset(Control.PRESET_FULL_RECT)
	_view.offset_left = 0.0
	_view.offset_top = 0.0
	_view.offset_right = 0.0
	_view.offset_bottom = 0.0
	_view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_view.stretch_mode = TextureRect.STRETCH_SCALE
	_view.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_view.texture = _vp.get_texture()
	add_child(_view)
	_sync_sizes()


func _sync_sizes() -> void:
	if _vp == null:
		return
	var px := Vector2i(int(round(size.x)), int(round(size.y)))
	if px.x < 64 or px.y < 36:
		var vis := get_viewport().get_visible_rect().size if get_viewport() else Vector2(2200, 1200)
		px = Vector2i(maxi(int(round(vis.x)), 64), maxi(int(round(vis.y)), 36))
	var div := maxi(bake_divisor, 1)
	var bake := Vector2i(maxi(px.x / div, 32), maxi(px.y / div, 18))
	_vp.size = bake
	if _inner:
		_inner.position = Vector2.ZERO
		_inner.size = Vector2(bake)
		var mat := _inner.material as ShaderMaterial
		if mat:
			mat.set_shader_parameter("screen_size", Vector2(px))
