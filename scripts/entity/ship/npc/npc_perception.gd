class_name NpcPerception
extends RefCounted

## 低频刷新的战场快照。各 NPC 用随机相位错开，避免同帧尖峰。

var primary_target: Ship
var enemies: Array[Ship] = []
var allies: Array[Ship] = []
var last_seen_pos: Vector2 = Vector2.ZERO
var last_seen_valid: bool = false
var flee_direction: Vector2 = Vector2.RIGHT
var nearest_enemy_distance: float = INF
var threat_near_protectee: bool = false

var _cooldown: float = 0.0
var _interval: float = 1.0 / 6.0
var _built: bool = false


func setup(decision_hz: float, rng: RandomNumberGenerator) -> void:
	_interval = 1.0 / maxf(decision_hz, 0.5)
	if rng:
		_cooldown = rng.randf() * _interval
	else:
		_cooldown = 0.0


func update(ship: Ship, profile: NpcProfile, guard_target: Node2D, home: Vector2, delta: float) -> void:
	_cooldown -= delta
	if _built and _cooldown > 0.0:
		_refresh_live_metrics(ship, profile, guard_target, home)
		return
	_cooldown = _interval
	_built = true
	_rebuild(ship, profile, guard_target, home)


func _rebuild(ship: Ship, profile: NpcProfile, guard_target: Node2D, home: Vector2) -> void:
	enemies.clear()
	allies.clear()
	if ship == null or not ship.is_inside_tree():
		primary_target = null
		return
	for node in ship.get_tree().get_nodes_in_group("plane"):
		if not (node is Ship):
			continue
		var other: Ship = node
		if other == ship or other.is_dead:
			continue
		if other.team_id == ship.team_id:
			allies.append(other)
		else:
			enemies.append(other)
	primary_target = _pick_target(ship, profile, guard_target)
	if primary_target != null and is_instance_valid(primary_target):
		last_seen_pos = primary_target.global_position
		last_seen_valid = true
	_refresh_live_metrics(ship, profile, guard_target, home)


func _refresh_live_metrics(ship: Ship, profile: NpcProfile, guard_target: Node2D, home: Vector2) -> void:
	if primary_target != null and (not is_instance_valid(primary_target) or primary_target.is_dead):
		primary_target = null
	nearest_enemy_distance = INF
	var flee_acc := Vector2.ZERO
	var live_enemies: Array[Ship] = []
	for enemy in enemies:
		if not is_instance_valid(enemy) or enemy.is_dead:
			continue
		live_enemies.append(enemy)
		var offset := ship.global_position - enemy.global_position
		var dist := offset.length()
		if dist < nearest_enemy_distance:
			nearest_enemy_distance = dist
		if dist < 1.0:
			flee_acc += Vector2.RIGHT
		else:
			flee_acc += offset / (dist * dist)
	enemies = live_enemies
	if home != ship.global_position:
		var to_home := home - ship.global_position
		if to_home.length_squared() > 1.0:
			flee_acc += to_home.normalized() * 0.35
	for ally in allies:
		if not is_instance_valid(ally) or ally.is_dead:
			continue
		var to_ally := ally.global_position - ship.global_position
		if to_ally.length_squared() > 1.0:
			flee_acc += to_ally.normalized() * 0.2
	if flee_acc.length_squared() < 0.0001:
		flee_direction = -ship.facing_direction()
	else:
		flee_direction = flee_acc.normalized()
	threat_near_protectee = false
	if guard_target != null and is_instance_valid(guard_target):
		var radius := profile.effective_engage_radius() if profile else 900.0
		for enemy in enemies:
			if enemy.global_position.distance_to(guard_target.global_position) <= radius:
				threat_near_protectee = true
				break


func _pick_target(ship: Ship, profile: NpcProfile, guard_target: Node2D) -> Ship:
	if enemies.is_empty():
		return null
	var origin := ship.global_position
	if profile and profile.duty == NpcProfile.Duty.GUARD and guard_target != null and is_instance_valid(guard_target):
		origin = guard_target.global_position
	var best: Ship = null
	var best_d := INF
	for enemy in enemies:
		if not is_instance_valid(enemy) or enemy.is_dead:
			continue
		var d := enemy.global_position.distance_squared_to(origin)
		if d < best_d:
			best_d = d
			best = enemy
	return best


func has_engageable_enemy(ship: Ship, profile: NpcProfile) -> bool:
	if ship == null or profile == null or primary_target == null:
		return false
	if not is_instance_valid(primary_target) or primary_target.is_dead:
		return false
	return ship.global_position.distance_to(primary_target.global_position) <= profile.effective_engage_radius()
