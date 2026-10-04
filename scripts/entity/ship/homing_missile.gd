class_name HomingMissile
extends CharacterBody2D

## 从中点飞出后按初始角前进，并只转向发射时锁住的目标。接近时引爆。
## 爆炸复用舰毁场景，只把火光改成青蓝，不叠整层染色。

const SHIP_GROUP := &"plane"
const _Probe := preload("res://scripts/debug/perf_probe.gd")
const _Roster := preload("res://scripts/ground/combat_roster.gd")
## 比舰毁小一截，否则齐射六团火会盖住战场。
const EXPLOSION_SCALE := 0.15
## 节点回收时限；真正观感靠 EXPLOSION_SPEED 把 3s 烟雾压短。
const EXPLOSION_LIFE := 1.0
const EXPLOSION_SPEED := 3.5
## 弧度/秒。太大则六枚会立刻并成一束去追同一个点。
const TURN_RATE := 5.5
## 在碰到碰撞体之前就引爆，爆炸圈才盖得住船体而不是贴皮才爆。
const FUSE_PADDING := 28.0
const DEFAULT_LIFETIME := 3.5

var team_id: int = 0
var damage: int = 40
var damage_type: CombatDamage.Type = CombatDamage.Type.EXPLOSIVE
var speed: float = 320.0
var blast_radius: float = 52.0
var target: Combatant
var lifetime: float = DEFAULT_LIFETIME
var _exploded: bool = false


func setup(
		origin: Vector2,
		fly_dir: Vector2,
		new_team_id: int,
		new_damage: int,
		new_speed: float,
		new_damage_type: CombatDamage.Type,
		new_blast_radius: float,
		new_target: Combatant,
		owner_ship: Node
	) -> void:
	global_position = origin
	team_id = new_team_id
	damage = new_damage
	speed = new_speed
	damage_type = new_damage_type
	blast_radius = new_blast_radius
	target = new_target
	var dir := fly_dir.normalized() if fly_dir.length_squared() > 0.0001 else Vector2.RIGHT
	velocity = dir * speed
	rotation = dir.angle()
	# 从船体中心飞出，不排除就会第一帧撞自己。
	if owner_ship is CollisionObject2D:
		add_collision_exception_with(owner_ship as CollisionObject2D)


func _ready() -> void:
	_Probe.bump(&"missile.spawn.script")
	add_to_group(&"homing_missile")
	var sprite := get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
	if sprite and not sprite.is_playing():
		sprite.play()


func _physics_process(delta: float) -> void:
	if _exploded:
		return
	var started := _Probe.begin()
	lifetime -= delta
	_steer(delta)
	rotation = velocity.angle()
	var collision := move_and_collide(velocity * delta)
	if collision:
		var collider := collision.get_collider()
		# 友军船体忽略，障碍和敌人都直接炸。
		if not (collider is Ship and collider.get("team_id") == team_id):
			_explode()
			_Probe.end(&"HomingMissile.physics", started)
			return
	if lifetime <= 0.0:
		_explode()
		_Probe.end(&"HomingMissile.physics", started)
		return
	_check_fuse()
	_Probe.end(&"HomingMissile.physics", started)


func _steer(delta: float) -> void:
	if Combatant.live(target) == null:
		target = null
		return
	var to := target.global_position - global_position
	if to.length_squared() < 1.0:
		return
	var current := velocity.angle()
	var want := to.angle()
	var step := TURN_RATE * delta
	var delta_a := wrapf(want - current, -PI, PI)
	velocity = Vector2.from_angle(current + clampf(delta_a, -step, step)) * speed


func _check_fuse() -> void:
	if Combatant.live(target) == null:
		return
	var reach := FUSE_PADDING + _target_radius()
	if global_position.distance_to(target.global_position) <= reach:
		_explode()


func _target_radius() -> float:
	if target is Ship:
		return (target as Ship).hull_radius()
	return 24.0


func _explode() -> void:
	if _exploded:
		return
	_exploded = true
	# 特效所有端都播，但受 ExplosionFx 并发上限；伤害只权威结算。
	if _is_damage_authority():
		_blast()
	_play_explosion()
	queue_free()


func _blast() -> void:
	if not is_inside_tree():
		return
	var started := _Probe.begin()
	var roster = _Roster.from_node(self)
	if roster:
		roster.for_each_missile_hostile_ship(global_position, team_id, blast_radius + 128.0, func(other: Ship) -> void:
			if global_position.distance_to(other.global_position) > blast_radius + other.hull_radius():
				return
			CombatDamage.apply_to(other, float(damage), damage_type)
		)
	else:
		for node in get_tree().get_nodes_in_group(SHIP_GROUP):
			if not is_instance_valid(node) or not (node is Ship):
				continue
			var other := node as Ship
			if other.is_dead or other.team_id == team_id:
				continue
			if global_position.distance_to(other.global_position) > blast_radius + other.hull_radius():
				continue
			CombatDamage.apply_to(other, float(damage), damage_type)
	_Probe.end(&"HomingMissile.blast", started)


func _play_explosion() -> void:
	if not is_inside_tree():
		return
	var host := get_tree().current_scene
	if host == null:
		host = get_tree().root
	ExplosionFx.play_at(host, global_position, EXPLOSION_SCALE, EXPLOSION_LIFE, true, EXPLOSION_SPEED)


func _is_damage_authority() -> bool:
	if not is_inside_tree():
		return true
	if multiplayer.multiplayer_peer == null:
		return true
	return is_multiplayer_authority()
