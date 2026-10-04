extends HomingMissileBody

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

var damage: int = 40
var damage_type: CombatDamage.Type = CombatDamage.Type.EXPLOSIVE
var blast_radius: float = 52.0
var _effect_started: bool = false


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
	team_id = new_team_id
	damage = new_damage
	speed = new_speed
	damage_type = new_damage_type
	blast_radius = new_blast_radius
	var dir := fly_dir.normalized() if fly_dir.length_squared() > 0.0001 else Vector2.RIGHT
	if not configure_motion({"origin": origin, "velocity": dir * speed, "target": new_target,
		"owner": owner_ship, "logic_optimized": OS.get_environment("COMBAT_MISSILE_LOGIC_OPTIMIZED") == "1", "life": DEFAULT_LIFETIME, "turn_rate": TURN_RATE, "padding": FUSE_PADDING}):
		push_error("native homing missile rejected setup")
		get_tree().quit(2)
		return
	# 初始化朝向取原始方向；零弹速时也保留首帧朝向，物理tick随后按velocity更新。
	rotation = dir.angle()


func _ready() -> void:
	set_physics_process(true)
	_Probe.bump(&"missile.spawn.native")
	add_to_group(&"homing_missile")
	var sprite := get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
	if sprite and not sprite.is_playing():
		sprite.play()


func _native_explode() -> void:
	if _effect_started:
		return
	_effect_started = true
	_Probe.bump(&"missile.detonate.native")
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
