extends SceneTree

## Headless：恒星材质接到噪声纹理，并带像素化与圆形日冕参数。

const _Assert := preload("res://scripts/test/check_assert.gd")

var _failures: PackedStringArray = []

func _initialize() -> void:
	_failures.append_array(_check_shader())
	_failures.append_array(_check_scene())
	_finish()


func _check_shader() -> PackedStringArray:
	var failures: PackedStringArray = []
	var mat := load("res://resource/shader/space/star_material.tres") as ShaderMaterial
	if mat == null or mat.shader == null:
		failures.append("missing star_material")
		return failures
	_Assert.keep(not (mat.shader.resource_path != "res://resource/shader/space/star.gdshader"), "star shader path %s" % mat.shader.resource_path, failures)
	var noise: Variant = mat.get_shader_parameter("noise_texture")
	_Assert.keep(not (noise == null), "star noise_texture is empty", failures)
	var cells: Variant = mat.get_shader_parameter("pixel_cells")
	_Assert.keep(not (cells == null or float(cells) < 8.0), "pixel_cells should stylize the interior", failures)
	var core: Variant = mat.get_shader_parameter("core_radius")
	_Assert.keep(not (core == null or float(core) <= 0.0 or float(core) >= 1.0), "core_radius should leave a corona ring", failures)
	var glow: Variant = mat.get_shader_parameter("outer_glow_level")
	_Assert.keep(not (glow == null or float(glow) <= 0.0), "outer_glow_level should be > 0", failures)
	return failures


func _check_scene() -> PackedStringArray:
	var failures: PackedStringArray = []
	var packed := load("res://scene/vfx/star.tscn") as PackedScene
	if packed == null:
		failures.append("missing star.tscn")
		return failures
	var star := packed.instantiate()
	if star == null or star.get_script() == null or star.get_script().resource_path != "res://scripts/vfx/star.gd":
		failures.append("star.tscn root is not SpaceStar")
		return failures
	root.add_child(star)
	star.set("body_diameter", 400.0)
	star.set("pixel_cells", 32.0)
	star.set("animation_speed", 2.0)
	star.set("dark_color", Color(0.9, 0.05, 0.0, 1.0))
	_Assert.keep(not (absf(float(star.get("pixel_cells")) - 32.0) > 0.1), "pixel_cells export did not stick", failures)
	_Assert.keep(not (absf(float(star.get("animation_speed")) - 2.0) > 0.01), "animation_speed export did not stick", failures)
	_Assert.keep(not (absf(float(star.get("body_diameter")) - 400.0) > 0.1), "body_diameter export did not stick", failures)
	var core := star.get_node_or_null("Core") as Sprite2D
	if core == null:
		failures.append("star Core missing")
		star.free()
		return failures
	_Assert.keep(_shader_path(core.material).ends_with("pixel_coverage.gdshader"), "star Core should sample the bake with coverage, got '%s'" % _shader_path(core.material), failures)
	var bake := star.get_node_or_null("CellViewport/Bake") as ColorRect
	_Assert.keep(not (bake == null or bake.material == null), "star cell bake missing shader material", failures)
	_Assert.keep(_shader_path(bake.material if bake else null).ends_with("star.gdshader"), "star cell bake should keep the surface shader, got '%s'" % _shader_path(bake.material if bake else null), failures)
	_Assert.keep(not (core.texture_filter != CanvasItem.TEXTURE_FILTER_NEAREST), "star Core should use nearest filter", failures)
	_Assert.keep(not (star.get_node_or_null("VfxPrewarmEntry") == null), "star missing VfxPrewarmEntry", failures)
	star.free()
	return failures


func _shader_path(material: Material) -> String:
	var shader_material := material as ShaderMaterial
	if shader_material == null or shader_material.shader == null:
		return ""
	return shader_material.shader.resource_path


func _finish() -> void:
	if _failures.is_empty():
		print("star_check: OK")
		quit(0)
	else:
		for line in _failures:
			push_error("star_check: " + line)
		quit(1)
