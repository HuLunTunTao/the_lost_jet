extends SceneTree

## Headless：像素行星接到调色盘，并带大小 / 精细程度 / 动画速度导出。

const _Assert := preload("res://scripts/test/check_assert.gd")

var _failures: PackedStringArray = []


func _initialize() -> void:
	_failures.append_array(_check_shader())
	_failures.append_array(_check_scene())
	_finish()


func _check_shader() -> PackedStringArray:
	var failures: PackedStringArray = []
	var mat := load("res://resource/shader/space/planet_material.tres") as ShaderMaterial
	if mat == null or mat.shader == null:
		failures.append("missing planet_material")
		return failures
	_Assert.keep(not (mat.shader.resource_path != "res://resource/shader/space/planet.gdshader"), "planet shader path %s" % mat.shader.resource_path, failures)
	var scale: Variant = mat.get_shader_parameter("pixel_scale")
	_Assert.keep(not (scale == null or float(scale) < 8.0), "pixel_scale should stylize the surface", failures)
	var radius: Variant = mat.get_shader_parameter("surface_radius")
	_Assert.keep(not (radius == null or float(radius) <= 0.0 or float(radius) >= 0.5), "surface_radius should leave room for atmosphere", failures)
	return failures


func _check_scene() -> PackedStringArray:
	var failures: PackedStringArray = []
	var packed := load("res://scene/vfx/planet.tscn") as PackedScene
	if packed == null:
		failures.append("missing planet.tscn")
		return failures
	var planet := packed.instantiate()
	if planet == null or planet.get_script() == null or planet.get_script().resource_path != "res://scripts/vfx/planet.gd":
		failures.append("planet.tscn root is not SpacePlanet")
		return failures
	root.add_child(planet)
	planet.set("body_diameter", 400.0)
	planet.set("pixel_cells", 48.0)
	planet.set("animation_speed", 2.0)
	planet.set("ocean_color", Color(0.05, 0.2, 0.55, 1.0))
	_Assert.keep(not (absf(float(planet.get("pixel_cells")) - 48.0) > 0.1), "pixel_cells export did not stick", failures)
	_Assert.keep(not (absf(float(planet.get("animation_speed")) - 2.0) > 0.01), "animation_speed export did not stick", failures)
	_Assert.keep(not (absf(float(planet.get("body_diameter")) - 400.0) > 0.1), "body_diameter export did not stick", failures)
	var core := planet.get_node_or_null("Core") as Sprite2D
	if core == null:
		failures.append("planet Core missing")
		planet.free()
		return failures
	_Assert.keep(not (core.texture_filter != CanvasItem.TEXTURE_FILTER_NEAREST), "planet Core should use nearest filter", failures)
	_Assert.keep(_shader_path(core.material).ends_with("pixel_coverage.gdshader"), "planet Core should sample the bake with coverage, got '%s'" % _shader_path(core.material), failures)
	var bake := planet.get_node_or_null("CellViewport/Bake") as ColorRect
	_Assert.keep(not (bake == null or bake.material == null), "planet cell bake missing shader material", failures)
	_Assert.keep(_shader_path(bake.material if bake else null).ends_with("planet.gdshader"), "planet cell bake should keep the surface shader, got '%s'" % _shader_path(bake.material if bake else null), failures)
	var vp := planet.get_node_or_null("CellViewport") as SubViewport
	if vp == null or vp.size.x < 16:
		failures.append("planet CellViewport should match pixel_cells")
	elif absf(float(vp.size.x) - 49.0) > 0.5:
		failures.append("pixel_cells should resize CellViewport to odd bake size, got %s" % vp.size)
	_Assert.keep(not (planet.get_node_or_null("VfxPrewarmEntry") == null), "planet missing VfxPrewarmEntry", failures)
	_Assert.keep(not (absf(core.scale.x - 400.0 / 49.0) > 0.05), "body_diameter did not scale Core from cell bake", failures)
	planet.free()
	return failures


func _shader_path(material: Material) -> String:
	var shader_material := material as ShaderMaterial
	if shader_material == null or shader_material.shader == null:
		return ""
	return shader_material.shader.resource_path


func _finish() -> void:
	if _failures.is_empty():
		print("planet_check: OK")
		quit(0)
	else:
		for line in _failures:
			push_error("planet_check: " + line)
		quit(1)
