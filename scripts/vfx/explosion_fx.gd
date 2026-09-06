class_name ExplosionFx
extends RefCounted

const _Probe := preload("res://scripts/debug/perf_probe.gd")

## 复用舰毁 Explosion.tscn。导弹只改 Fire* 粒子的色条，不动烟雾，也不叠整层 modulate。
## Compatibility 下粒子很贵：同时最多 MAX_LIVE 团；超额跳过画面，伤害仍由调用方结算。

const SCENE: PackedScene = preload("res://scene/vfx/explosion/Explosion.tscn")
const FX_GROUP := &"explosion_fx"
const MAX_LIVE := 6
## 低于此缩放走导弹轻量路径：关拖尾、减粒子数。
const LIGHT_SCALE := 0.35

static var _blue_material_cache: Dictionary = {}


static func play_at(
		host: Node,
		origin: Vector2,
		scale: float,
		life: float,
		blue: bool,
		playback_speed: float = 1.0,
		priority: bool = false
	) -> Node2D:
	if host == null:
		return null
	if not _try_reserve(host, priority):
		return null
	var started := _Probe.begin()
	var fx := SCENE.instantiate() as Node2D
	fx.global_position = origin
	fx.scale = Vector2.ONE * scale
	fx.add_to_group(FX_GROUP)
	fx.set_meta("priority", priority)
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
	var tree := fx.get_tree()
	if tree:
		tree.create_timer(life).timeout.connect(fx.queue_free)
	_Probe.end(&"ExplosionFx.play_at", started)
	return fx


## 供 VfxPrewarm 调用：暖色 + 导弹轻量 + 青蓝，避免首枚导弹才编译/染色。
static func prepare_for_prewarm(fx: Node, blue: bool = true, light: bool = true) -> void:
	if blue:
		_recolor_fire_blue(fx)
	if light:
		_apply_missile_light(fx)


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


## 导弹专用：FireTrails 带 trail 在 Compatibility 下最贵，小爆炸直接关掉。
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
