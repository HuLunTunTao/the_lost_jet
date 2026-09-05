extends SceneTree

## Headless：像素行星接到调色盘，并带大小 / 精细程度 / 动画速度导出。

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
	if mat.shader.resource_path != "res://resource/shader/space/planet.gdshader":
		failures.append("planet shader path %s" % mat.shader.resource_path)
	var scale: Variant = mat.get_shader_parameter("pixel_scale")
	if scale == null or float(scale) < 8.0:
		failures.append("pixel_scale should stylize the surface")
	var radius: Variant = mat.get_shader_parameter("surface_radius")
	if radius == null or float(radius) <= 0.0 or float(radius) >= 0.5:
		failures.append("surface_radius should leave room for atmosphere")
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
	if absf(float(planet.get("pixel_cells")) - 48.0) > 0.1:
		failures.append("pixel_cells export did not stick")
	if absf(float(planet.get("animation_speed")) - 2.0) > 0.01:
		failures.append("animation_speed export did not stick")
	if absf(float(planet.get("body_diameter")) - 400.0) > 0.1:
		failures.append("body_diameter export did not stick")
	var core := planet.get_node_or_null("Core") as Sprite2D
	if core == null or core.material == null:
		failures.append("planet Core missing shader material")
		planet.free()
		return failures
	if core.texture_filter != CanvasItem.TEXTURE_FILTER_NEAREST:
		failures.append("planet Core should use nearest filter")
	if planet.get_node_or_null("VfxPrewarmEntry") == null:
		failures.append("planet missing VfxPrewarmEntry")
	var tex_span := 512.0
	if core.texture != null:
		var sz := core.texture.get_size()
		if maxf(sz.x, sz.y) > 0.0:
			tex_span = maxf(sz.x, sz.y)
	if absf(core.scale.x - 400.0 / tex_span) > 0.01:
		failures.append("body_diameter did not scale Core")
	planet.free()
	return failures


func _finish() -> void:
	if _failures.is_empty():
		print("planet_check: OK")
		quit(0)
	else:
		for line in _failures:
			push_error("planet_check: " + line)
		quit(1)
