class_name ExplosionFx
extends RefCounted

## 复用舰毁 Explosion.tscn。导弹只改 Fire* 粒子的色条，不动烟雾，也不叠整层 modulate。
## Compatibility 下粒子很贵：同时最多 MAX_LIVE 团；超额跳过画面，伤害仍由调用方结算。

const SCENE: PackedScene = preload("res://scene/vfx/explosion/Explosion.tscn")
const FX_GROUP := &"explosion_fx"
const MAX_LIVE := 6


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
	var fx := SCENE.instantiate() as Node2D
	fx.global_position = origin
	fx.scale = Vector2.ONE * scale
	fx.add_to_group(FX_GROUP)
	fx.set_meta("priority", priority)
	if blue:
		_recolor_fire_blue(fx)
	# 动画管发射开关，粒子 speed_scale 管烟雾寿命；两边一起加快才真的变短。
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
	return fx


static func _try_reserve(host: Node, priority: bool) -> bool:
	var tree := host.get_tree()
	if tree == null:
		return true
	var live := tree.get_nodes_in_group(FX_GROUP)
	if live.size() < MAX_LIVE:
		return true
	if not priority:
		return false
	# 舰毁优先：踢掉一团非优先（导弹）火。
	for node in live:
		if node is Node and not bool((node as Node).get_meta("priority", false)):
			(node as Node).queue_free()
			return true
	return false


static func _speed_up(fx: Node, speed: float) -> void:
	for node in fx.find_children("*", "GPUParticles2D", true, false):
		(node as GPUParticles2D).speed_scale = speed


## 暖色火光对调红蓝后再往浅青蓝靠，避免发闷的深蓝。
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
		# 复制材质，避免改到舰毁那份共享渐变。
		var copied := (mat as ParticleProcessMaterial).duplicate() as ParticleProcessMaterial
		particles.process_material = copied
		_recolor_ramp(copied)


static func _is_fire_particles(node: Node) -> bool:
	# Smoke / Sparkle 保持原色；只有 FireBurst、FireTrail 算火光。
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
