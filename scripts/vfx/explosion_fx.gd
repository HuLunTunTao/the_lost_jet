class_name ExplosionFx
extends RefCounted

const _Probe := preload("res://scripts/debug/perf_probe.gd")
const _Rng := preload("res://scripts/debug/sim_rng.gd")

## 舰毁/导弹爆炸：256 烘焙 AnimatedSprite2D + 对象池；粒子源保留供 rebake。

const PARTICLE_SCENE: PackedScene = preload("res://scene/vfx/explosion/Explosion.tscn")
const SPRITE_SCENE: PackedScene = preload("res://scene/vfx/explosion/explosion_sprite.tscn")
const FX_GROUP := &"explosion_fx"
const MAX_LIVE := 12
const POOL_SIZE := 12
const LIGHT_SCALE := 0.35
const BAKE_SIZE := 256
const BAKE_ROOT := "res://resource/sprite/vfx/explosion/256"
const EXPLOSION_INDEX := "%s/explosion_index.tres" % BAKE_ROOT
## 256 帧放大到与旧粒子/512 烘焙相近的世界尺度。
const SHIP_DISPLAY_PX := 512.0
## 统一烘焙后导弹的世界尺度（舰毁约 512px；旧版导弹 bake 约等于 scale 1.0 显示）。
const MISSILE_DISPLAY_PX := 256.0
## 舰毁暖色 modulate；导弹走 shader 火光换色 + 更强青蓝 boost。
const TINT_WARM := Color(1.18, 1.04, 0.88, 1.0)
const TINT_MISSILE := Color(0.62, 0.95, 1.65, 1.0)

static var use_baked_sprites: bool = true

static var _blue_material_cache: Dictionary = {}
static var _variants: Array[SpriteFrames] = []
static var _sheet_frames_cache: Dictionary = {}
static var _sprite_pool: Array[Node2D] = []
static var _assets_ready: bool = false
static var _pool_ready: bool = false
static var _shutting_down: bool = false
static var _pool_generation: int = 0


static func ensure_assets_loaded() -> void:
	if _shutting_down or _assets_ready:
		return
	_variants.clear()
	if not use_baked_sprites:
		_assets_ready = true
		return
	_variants = _load_variant_pool(EXPLOSION_INDEX)
	_assets_ready = true


static func warm_sprite_pool() -> void:
	if _shutting_down:
		return
	ensure_assets_loaded()
	while _sprite_pool.size() < POOL_SIZE:
		var fx := SPRITE_SCENE.instantiate() as Node2D
		fx.set_meta(&"pooled", true)
		fx.set_meta(&"pool_generation", _pool_generation)
		_sprite_pool.append(fx)
	_pool_ready = true


static func collect_prewarm_frames() -> Array[SpriteFrames]:
	ensure_assets_loaded()
	return _variants.duplicate()


static func acquire_sprite() -> Node2D:
	if _shutting_down:
		return null
	if not _pool_ready:
		warm_sprite_pool()
	while not _sprite_pool.is_empty():
		var raw: Variant = _sprite_pool.pop_back()
		if not is_instance_valid(raw):
			continue
		return raw as Node2D
	var fx := SPRITE_SCENE.instantiate() as Node2D
	fx.set_meta(&"pooled", true)
	fx.set_meta(&"pool_generation", _pool_generation)
	return fx


static func release_sprite_to_pool(fx: Node2D) -> bool:
	if fx == null or not is_instance_valid(fx):
		return false
	if not bool(fx.get_meta(&"pooled", false)):
		return false
	# 重载前仍在播放的实例不能把旧资源带回新池；退出时也不能复活池。
	if _shutting_down or int(fx.get_meta(&"pool_generation", -1)) != _pool_generation:
		fx.queue_free()
		return true
	if fx.has_method(&"recycle"):
		fx.call(&"recycle")
	if _sprite_pool.size() < POOL_SIZE:
		_sprite_pool.append(fx)
		_Probe.bump(&"explosion.release")
		_Probe.note_peak(&"explosion.idle", float(_sprite_pool.size()))
		return true
	fx.queue_free()
	return true


static func _free_idle_sprites() -> void:
	# 空闲 Node 已脱离场景树，数组 clear 不会销毁它们，必须由池逐个释放。
	_pool_generation += 1
	for fx in _sprite_pool:
		if is_instance_valid(fx):
			fx.free()
	_sprite_pool.clear()
	_pool_ready = false


static func shutdown() -> void:
	_shutting_down = true
	_free_idle_sprites()
	_variants.clear()
	_sheet_frames_cache.clear()
	_blue_material_cache.clear()
	_assets_ready = false


static func begin_session() -> void:
	# 只有应用生命周期入口能重新启用，普通 acquire/预热不能撤销退出状态。
	_shutting_down = false


static func reload_baked_assets() -> void:
	_free_idle_sprites()
	_variants.clear()
	_sheet_frames_cache.clear()
	_blue_material_cache.clear()
	_assets_ready = false
	if _shutting_down or not use_baked_sprites:
		return
	ensure_assets_loaded()


static func play_at(
		host: Node,
		origin: Vector2,
		scale: float,
		life: float,
		blue: bool,
		playback_speed: float = 1.0,
		priority: bool = false
	) -> Node2D:
	if _shutting_down or host == null:
		return null
	if not _try_reserve(host, priority):
		return null
	var started := _Probe.begin()
	var fx: Node2D
	if use_baked_sprites:
		fx = _play_sprite(host, origin, scale, blue, playback_speed)
	else:
		fx = _play_particle(host, origin, scale, blue, playback_speed)
		if fx != null:
			var tree := fx.get_tree()
			if tree:
				tree.create_timer(life).timeout.connect(fx.queue_free)
	if fx == null:
		_Probe.end(&"ExplosionFx.play_at", started)
		return null
	fx.add_to_group(FX_GROUP)
	fx.set_meta("priority", priority)
	_Probe.bump(&"explosion.play")
	_Probe.note_peak(&"explosion.idle", float(_sprite_pool.size()))
	_Probe.end(&"ExplosionFx.play_at", started)
	return fx


static func tint_for(blue: bool) -> Color:
	if blue:
		return TINT_MISSILE
	return TINT_WARM


static func _play_sprite(
		host: Node,
		origin: Vector2,
		scale: float,
		blue: bool,
		playback_speed: float
	) -> Node2D:
	var light := scale < LIGHT_SCALE
	ensure_assets_loaded()
	if _variants.is_empty():
		return _play_particle(host, origin, scale, blue, playback_speed)
	var frames := _variants[_Rng.stream("vfx_explosion").randi() % _variants.size()]
	var fx := acquire_sprite()
	if fx == null:
		return null
	fx.set_meta(&"pooled", true)
	fx.global_position = origin
	var display_scale: float
	if light:
		display_scale = MISSILE_DISPLAY_PX / float(BAKE_SIZE)
	else:
		display_scale = scale * (SHIP_DISPLAY_PX / float(BAKE_SIZE))
	fx.scale = Vector2.ONE * display_scale
	var anim_speed := playback_speed if light else 1.0
	host.add_child(fx)
	if fx.has_method(&"setup"):
		fx.call(&"setup", frames, anim_speed, true, blue)
	return fx


static func _play_particle(
		host: Node,
		origin: Vector2,
		scale: float,
		blue: bool,
		playback_speed: float
	) -> Node2D:
	var fx := PARTICLE_SCENE.instantiate() as Node2D
	fx.global_position = origin
	fx.scale = Vector2.ONE * scale
	var light := scale < LIGHT_SCALE
	if blue:
		_recolor_fire_blue(fx)
	if light:
		_apply_missile_light(fx)
	if playback_speed > 0.001 and not is_equal_approx(playback_speed, 1.0):
		_speed_up(fx, playback_speed)
	host.add_child(fx)
	var anim := fx.get_node_or_null("AnimationPlayer") as AnimationPlayer
	if anim and anim.has_animation(&"Explode"):
		anim.speed_scale = playback_speed
		anim.play(&"Explode")
	return fx


static func prepare_for_prewarm(fx: Node, blue: bool = true, light: bool = true) -> void:
	if blue:
		_recolor_fire_blue(fx)
	if light:
		_apply_missile_light(fx)


static func _load_variant_pool(index_path: String) -> Array[SpriteFrames]:
	var out: Array[SpriteFrames] = []
	if not ResourceLoader.exists(index_path):
		return out
	var idx := load(index_path) as ExplosionVariantIndex
	if idx == null:
		return out
	for path in idx.variant_paths:
		var sf := _load_sprite_frames(path, idx)
		if sf != null:
			out.append(sf)
	return out


static func _load_sprite_frames(path: String, idx: ExplosionVariantIndex) -> SpriteFrames:
	if path.ends_with(".tres"):
		if ResourceLoader.exists(path):
			return load(path) as SpriteFrames
		return null
	var tres_path := path.get_basename() + "_frames.tres"
	if ResourceLoader.exists(tres_path):
		return load(tres_path) as SpriteFrames
	return _frames_from_sheet(
		path,
		idx.frame_count,
		idx.fps,
		idx.frame_size,
		idx.sheet_columns
	)


static func _frames_from_sheet(
		sheet_path: String,
		frame_count: int,
		fps: float,
		frame_size: int,
		sheet_columns: int
	) -> SpriteFrames:
	if frame_count <= 0:
		return null
	var cache_key := "%s|%d|%.2f|%d|%d" % [sheet_path, frame_count, fps, frame_size, sheet_columns]
	if _sheet_frames_cache.has(cache_key):
		return _sheet_frames_cache[cache_key] as SpriteFrames
	if not ResourceLoader.exists(sheet_path):
		return null
	var tex := load(sheet_path) as Texture2D
	if tex == null:
		return null
	var columns := sheet_columns if sheet_columns > 0 else frame_count
	var fw := frame_size if frame_size > 0 else tex.get_width() / maxi(1, columns)
	var fh := frame_size if frame_size > 0 else tex.get_height()
	if fw <= 0 or fh <= 0:
		return null
	var sf := SpriteFrames.new()
	if not sf.has_animation(&"default"):
		sf.add_animation(&"default")
	else:
		sf.clear(&"default")
	sf.set_animation_loop(&"default", false)
	sf.set_animation_speed(&"default", fps)
	for i in frame_count:
		var col := i % columns
		var row := i / columns
		var atlas := AtlasTexture.new()
		atlas.atlas = tex
		atlas.region = Rect2(col * fw, row * fh, fw, fh)
		sf.add_frame(&"default", atlas, 1.0)
	_sheet_frames_cache[cache_key] = sf
	return sf


static func _try_reserve(host: Node, priority: bool) -> bool:
	var tree := host.get_tree()
	if tree == null:
		return true
	var live := tree.get_nodes_in_group(FX_GROUP)
	if live.size() < MAX_LIVE:
		return true
	if not priority:
		return false
	for node in live:
		if node is Node and not bool((node as Node).get_meta("priority", false)):
			(node as Node).queue_free()
			return true
	return false


static func _speed_up(fx: Node, speed: float) -> void:
	for node in fx.find_children("*", "GPUParticles2D", true, false):
		(node as GPUParticles2D).speed_scale = speed


static func _apply_missile_light(fx: Node) -> void:
	var trails := fx.get_node_or_null("FireTrails") as Node2D
	if trails:
		trails.visible = false
		for child in trails.get_children():
			if child is GPUParticles2D:
				var trail_particles := child as GPUParticles2D
				trail_particles.emitting = false
				trail_particles.visible = false
	for node in fx.find_children("*", "GPUParticles2D", true, false):
		var particles := node as GPUParticles2D
		match String(node.name):
			"SmokeParticles2D":
				particles.amount = mini(particles.amount, 6)
			"FireBurstParticles2D":
				particles.amount = mini(particles.amount, 18)
			"SparkleParticles2D":
				particles.amount = mini(particles.amount, 10)


static func blue_from(color: Color) -> Color:
	var swapped := Color(color.b, color.g, color.r, color.a)
	return swapped.lerp(Color(0.78, 0.93, 1.0, color.a), 0.5)


static func _recolor_fire_blue(fx: Node) -> void:
	for node in fx.find_children("*", "GPUParticles2D", true, false):
		if not _is_fire_particles(node):
			continue
		var particles := node as GPUParticles2D
		var mat := particles.process_material
		if not (mat is ParticleProcessMaterial):
			continue
		var key: int = mat.get_instance_id()
		if not _blue_material_cache.has(key):
			var copied := (mat as ParticleProcessMaterial).duplicate() as ParticleProcessMaterial
			_recolor_ramp(copied)
			_blue_material_cache[key] = copied
		particles.process_material = _blue_material_cache[key]


static func _is_fire_particles(node: Node) -> bool:
	var n := String(node.name)
	return n.begins_with("Fire")


static func _recolor_ramp(mat: ParticleProcessMaterial) -> void:
	var ramp := mat.color_ramp
	if ramp is GradientTexture2D:
		var tex := (ramp as GradientTexture2D).duplicate() as GradientTexture2D
		if tex.gradient:
			tex.gradient = _blue_gradient(tex.gradient)
		mat.color_ramp = tex
	elif ramp is GradientTexture1D:
		var tex1 := (ramp as GradientTexture1D).duplicate() as GradientTexture1D
		if tex1.gradient:
			tex1.gradient = _blue_gradient(tex1.gradient)
		mat.color_ramp = tex1


static func _blue_gradient(src: Gradient) -> Gradient:
	var g := src.duplicate() as Gradient
	for i in g.get_point_count():
		g.set_color(i, blue_from(g.get_color(i)))
	return g
