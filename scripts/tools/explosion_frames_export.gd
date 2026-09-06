extends SceneTree

## 从已有 256 PNG 精灵表导出 SpriteFrames .tres。
##   Godot --headless --path . -s res://scripts/tools/explosion_frames_export.gd

const BAKE_ROOT := "res://resource/sprite/vfx/explosion/256"
const _VariantIndexScript: Script = preload("res://scripts/vfx/explosion_variant_index.gd")


func _initialize() -> void:
	_export_dir(BAKE_ROOT, "explosion_index.tres")
	print("explosion_frames_export: OK")
	quit(0)


func _export_dir(dir: String, index_name: String) -> void:
	var index_path := "%s/%s" % [dir, index_name]
	if not ResourceLoader.exists(index_path):
		return
	var idx := load(index_path) as ExplosionVariantIndex
	if idx == null:
		return
	var tres_paths: Array[String] = []
	for png_path in idx.variant_paths:
		var path := String(png_path)
		if path.ends_with(".tres"):
			tres_paths.append(path)
			continue
		if not path.ends_with(".png"):
			continue
		var tex := load(path) as Texture2D
		if tex == null:
			push_error("missing texture %s" % path)
			continue
		var sf := _build_sprite_frames(
			tex,
			idx.frame_count,
			idx.fps,
			idx.frame_size,
			idx.sheet_columns
		)
		var tres_path := path.get_basename() + "_frames.tres"
		var err := ResourceSaver.save(sf, tres_path)
		if err != OK:
			push_error("save failed %s" % tres_path)
			continue
		tres_paths.append(tres_path)
	idx.variant_paths = PackedStringArray(tres_paths)
	ResourceSaver.save(idx, index_path)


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
	var cols := columns if columns > 0 else frame_count
	var fw := frame_px if frame_px > 0 else tex.get_width() / maxi(1, cols)
	var fh := frame_px if frame_px > 0 else tex.get_height()
	for i in frame_count:
		var col := i % cols
		var row := i / cols
		var atlas := AtlasTexture.new()
		atlas.atlas = tex
		atlas.region = Rect2(col * fw, row * fh, fw, fh)
		sf.add_frame(&"default", atlas, 1.0)
	return sf
