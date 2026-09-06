extends SceneTree

## 方案 A：SubViewport 离屏录制粒子爆炸，输出 256 精灵表 + SpriteFrames。
## 舰毁/导弹共用一套暖色烘焙；导弹偏蓝由 ExplosionFx.tint_for 在运行时 modulate。
## 用法：
##   Godot --path . -s res://scripts/tools/explosion_sprite_bake.gd

const EXPLOSION_SCENE: PackedScene = preload("res://scene/vfx/explosion/Explosion.tscn")
const _VariantIndexScript: Script = preload("res://scripts/vfx/explosion_variant_index.gd")

const EXPLOSION_VARIANTS := 3
const FPS := 60
const CAPTURE_SEC := 2.5

const OUT_ROOT := "res://resource/sprite/vfx/explosion/256"
const BAKE_SIZE := 256
## 火光+烟雾外沿大于 256px；256 档用大视口录再缩帧，避免边缘被裁切。
const CAPTURE_MIN_PX := 512
## GL Compatibility 下单行精灵表不得超过此宽度，否则 GPU 上传失败 → 黑块。
const MAX_SHEET_WIDTH := 8192


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_ROOT))
	await _bake_size(BAKE_SIZE)
	_print_storage_summary()
	print("explosion_sprite_bake: OK")
	quit(0)


func _bake_size(_size: int) -> void:
	var size_dir := OUT_ROOT
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(size_dir))
	print("explosion_sprite_bake: baking %d..." % BAKE_SIZE)
	var paths: Array[String] = []
	var frame_count := maxi(1, int(round(CAPTURE_SEC * FPS)))
	for variant in EXPLOSION_VARIANTS:
		var path := await _capture_variant(BAKE_SIZE, variant, CAPTURE_SEC)
		if path.is_empty():
			push_error("explosion v%d bake failed" % [variant + 1])
			continue
		paths.append(path)
	_save_frames_bundle(size_dir, "explosion", paths, frame_count, BAKE_SIZE)


func _capture_variant(size: int, variant: int, capture_sec: float) -> String:
	var frame_count := maxi(1, int(round(capture_sec * FPS)))
	var images: Array[Image] = []
	var viewport_px := maxi(size, CAPTURE_MIN_PX)
	var root := Node.new()
	root.name = "BakeRoot"
	get_root().add_child(root)
	var vp := SubViewport.new()
	vp.name = "BakeViewport"
	vp.size = Vector2i(viewport_px, viewport_px)
	vp.transparent_bg = true
	vp.disable_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.snap_2d_transforms_to_pixel = true
	vp.snap_2d_vertices_to_pixel = true
	root.add_child(vp)
	var cam := Camera2D.new()
	cam.position = Vector2(viewport_px * 0.5, viewport_px * 0.5)
	vp.add_child(cam)
	var fx := EXPLOSION_SCENE.instantiate() as Node2D
	fx.position = Vector2(viewport_px * 0.5, viewport_px * 0.5)
	vp.add_child(fx)
	_seed_particles(fx, variant)
	var anim := fx.get_node_or_null("AnimationPlayer") as AnimationPlayer
	if anim == null or not anim.has_animation(&"Explode"):
		root.queue_free()
		return ""
	anim.play(&"Explode")
	_kick_particles(fx)
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	var step := 1.0 / float(FPS)
	for i in frame_count:
		if i > 0:
			anim.advance(step)
			for node in fx.find_children("*", "GPUParticles2D", true, false):
				var particles := node as GPUParticles2D
				particles.process_mode = Node.PROCESS_MODE_ALWAYS
		for _j in 3:
			await process_frame
		await RenderingServer.frame_post_draw
		var tex := vp.get_texture()
		if tex == null:
			continue
		var img := tex.get_image()
		if img == null or img.is_empty():
			continue
		if viewport_px != size:
			img.resize(size, size, Image.INTERPOLATE_LANCZOS)
		images.append(img.duplicate())
	root.queue_free()
	if images.is_empty():
		return ""
	var sheet_path := "%s/explosion_v%02d.png" % [OUT_ROOT, variant + 1]
	var columns := _sheet_columns(images.size(), size)
	var sheet_img := _build_sheet_grid(images, columns)
	var err := sheet_img.save_png(sheet_path)
	if err != OK:
		push_error("save_png failed %s err=%s" % [sheet_path, err])
		return ""
	var tres_path := _save_sprite_frames_resource(
		sheet_path,
		sheet_img,
		images.size(),
		size,
		columns
	)
	if tres_path.is_empty():
		return ""
	return tres_path


func _seed_particles(fx: Node, variant: int) -> void:
	var seed_base := 1000 + variant * 7919
	var idx := 0
	for node in fx.find_children("*", "GPUParticles2D", true, false):
		var particles := node as GPUParticles2D
		particles.seed = seed_base + idx * 131
		idx += 1
		particles.restart()


func _kick_particles(fx: Node) -> void:
	for node in fx.find_children("*", "GPUParticles2D", true, false):
		var particles := node as GPUParticles2D
		particles.emitting = true
		particles.restart()


func _sheet_columns(frame_count: int, frame_px: int) -> int:
	return mini(frame_count, maxi(1, MAX_SHEET_WIDTH / frame_px))


func _build_sheet_grid(frames: Array[Image], columns: int) -> Image:
	var w := frames[0].get_width()
	var h := frames[0].get_height()
	var cols := maxi(1, columns)
	var rows := int(ceili(float(frames.size()) / float(cols)))
	var sheet := Image.create(w * cols, h * rows, false, Image.FORMAT_RGBA8)
	sheet.fill(Color(0, 0, 0, 0))
	for i in frames.size():
		var col := i % cols
		var row := i / cols
		sheet.blit_rect(frames[i], Rect2i(0, 0, w, h), Vector2i(col * w, row * h))
	return sheet


func _save_sprite_frames_resource(
		sheet_path: String,
		sheet_img: Image,
		frame_count: int,
		frame_px: int,
		columns: int
	) -> String:
	var tex := ImageTexture.create_from_image(sheet_img)
	tex.resource_path = sheet_path
	var sf := _build_sprite_frames(tex, frame_count, FPS, frame_px, columns)
	var tres_path := sheet_path.get_basename() + "_frames.tres"
	var save_err := ResourceSaver.save(sf, tres_path)
	if save_err != OK:
		push_error("ResourceSaver.save failed %s err=%s" % [tres_path, save_err])
		return ""
	return tres_path


func _build_sprite_frames(
		tex: Texture2D,
		frame_count: int,
		fps: float,
		frame_px: int,
		columns: int
	) -> SpriteFrames:
	var sf := SpriteFrames.new()
	if not sf.has_animation(&"default"):
		sf.add_animation(&"default")
	else:
		sf.clear(&"default")
	sf.set_animation_loop(&"default", false)
	sf.set_animation_speed(&"default", fps)
	var cols := maxi(1, columns)
	var fw := frame_px if frame_px > 0 else tex.get_width() / cols
	var fh := frame_px if frame_px > 0 else tex.get_height()
	for i in frame_count:
		var col := i % cols
		var row := i / cols
		var atlas := AtlasTexture.new()
		atlas.atlas = tex
		atlas.region = Rect2(col * fw, row * fh, fw, fh)
		sf.add_frame(&"default", atlas, 1.0)
	return sf


func _save_frames_bundle(
		dir: String,
		base_name: String,
		sheet_paths: Array[String],
		frame_count: int,
		frame_px: int
	) -> void:
	var idx_path := "%s/%s_index.tres" % [dir, base_name]
	var idx: ExplosionVariantIndex = _VariantIndexScript.new() as ExplosionVariantIndex
	idx.variant_paths = PackedStringArray(sheet_paths)
	idx.frame_count = frame_count
	idx.fps = FPS
	idx.frame_size = frame_px
	idx.sheet_columns = _sheet_columns(frame_count, frame_px)
	var err := ResourceSaver.save(idx, idx_path)
	if err != OK:
		push_error("index save failed %s err=%s" % [idx_path, err])


func _print_storage_summary() -> void:
	var dir_path := ProjectSettings.globalize_path(OUT_ROOT)
	if not DirAccess.dir_exists_absolute(dir_path):
		return
	var total := 0
	var png_count := 0
	var dir := DirAccess.open(dir_path)
	if dir:
		dir.list_dir_begin()
		var name := dir.get_next()
		while name != "":
			if not dir.current_is_dir() and name.ends_with(".png"):
				total += FileAccess.get_file_as_bytes(dir_path.path_join(name)).size()
				png_count += 1
			name = dir.get_next()
	print("256: %d png sheets, %.2f MB" % [png_count, total / 1048576.0])
