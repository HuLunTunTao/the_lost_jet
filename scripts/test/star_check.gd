extends SceneTree

## Headless：恒星材质接到噪声纹理，并带像素化与圆形日冕参数。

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
	if mat.shader.resource_path != "res://resource/shader/space/star.gdshader":
		failures.append("star shader path %s" % mat.shader.resource_path)
	var noise: Variant = mat.get_shader_parameter("noise_texture")
	if noise == null:
		failures.append("star noise_texture is empty")
	var cells: Variant = mat.get_shader_parameter("pixel_cells")
	if cells == null or float(cells) < 8.0:
		failures.append("pixel_cells should stylize the interior")
	var core: Variant = mat.get_shader_parameter("core_radius")
	if core == null or float(core) <= 0.0 or float(core) >= 1.0:
		failures.append("core_radius should leave a corona ring")
	var glow: Variant = mat.get_shader_parameter("outer_glow_level")
	if glow == null or float(glow) <= 0.0:
		failures.append("outer_glow_level should be > 0")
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
	if absf(float(star.get("pixel_cells")) - 32.0) > 0.1:
		failures.append("pixel_cells export did not stick")
	if absf(float(star.get("animation_speed")) - 2.0) > 0.01:
		failures.append("animation_speed export did not stick")
	if absf(float(star.get("body_diameter")) - 400.0) > 0.1:
		failures.append("body_diameter export did not stick")
	var core := star.get_node_or_null("Core") as Sprite2D
	if core == null:
		failures.append("star Core missing")
		star.free()
		return failures
	if core.material != null:
		failures.append("star Core should display the cell bake, not run the shader at screen size")
	var bake := star.get_node_or_null("CellViewport/Bake") as ColorRect
	if bake == null or bake.material == null:
		failures.append("star cell bake missing shader material")
	if core.texture_filter != CanvasItem.TEXTURE_FILTER_NEAREST:
		failures.append("star Core should use nearest filter")
	if star.get_node_or_null("VfxPrewarmEntry") == null:
		failures.append("star missing VfxPrewarmEntry")
	star.free()
	return failures


func _finish() -> void:
	if _failures.is_empty():
		print("star_check: OK")
		quit(0)
	else:
		for line in _failures:
			push_error("star_check: " + line)
		quit(1)
