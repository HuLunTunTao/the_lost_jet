class_name NpcPerception
extends RefCounted

const _Roster := preload("res://scripts/ground/combat_roster.gd")
const _Probe := preload("res://scripts/debug/perf_probe.gd")

## 低频刷新的战场快照。各 NPC 用随机相位错开，避免同帧尖峰。

var primary_target: Combatant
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
var _roster = null


## 未类型化入参：已 queue_free 的 Object 不能传给 `Ship` / `Node2D` 形参。
static func live_ship(node) -> Ship:
	if not is_instance_valid(node) or not (node is Ship):
		return null
	var ship: Ship = node
	if ship.is_dead:
		return null
	return ship


static func live_node2d(node) -> Node2D:
	if not is_instance_valid(node):
		return null
	return node as Node2D


static func live_combatant(node) -> Combatant:
	return Combatant.live(node)


func setup(decision_hz: float, rng: RandomNumberGenerator) -> void:
	_interval = 1.0 / maxf(decision_hz, 0.5)
	if rng:
		_cooldown = rng.randf() * _interval
	else:
		_cooldown = 0.0


func update(ship: Ship, profile: NpcProfile, guard_target, home: Vector2, delta: float) -> void:
	guard_target = live_node2d(guard_target)
	_cooldown -= delta
	if _built and _cooldown > 0.0:
		_refresh_primary_distance(ship)
		return
	_cooldown = _interval
	_built = true
	_rebuild(ship, profile, guard_target, home)


func _rebuild(ship: Ship, profile: NpcProfile, guard_target, home: Vector2) -> void:
	var started := _Probe.begin()
	enemies.clear()
	allies.clear()
	if not is_instance_valid(ship) or not ship.is_inside_tree():
		primary_target = null
		_Probe.end(&"NpcPerception.rebuild", started)
		return
	var roster = _cached_roster(ship)
	if roster == null:
		for node in ship.get_tree().get_nodes_in_group("plane"):
			var other := live_ship(node)
			if other == null or other == ship:
				continue
			if other.team_id == ship.team_id:
				allies.append(other)
			else:
				enemies.append(other)
	primary_target = _pick_target(ship, profile, guard_target)
	if primary_target != null:
		last_seen_pos = primary_target.global_position
		last_seen_valid = true
	_refresh_live_metrics(ship, profile, guard_target, home)
	_Probe.end(&"NpcPerception.rebuild", started)


func _refresh_primary_distance(ship: Ship) -> void:
	primary_target = live_combatant(primary_target)
	if primary_target == null or not is_instance_valid(ship):
		nearest_enemy_distance = INF
		return
	nearest_enemy_distance = ship.global_position.distance_to(primary_target.global_position)


func _refresh_live_metrics(ship: Ship, profile: NpcProfile, guard_target, home: Vector2) -> void:
	primary_target = live_combatant(primary_target)
	nearest_enemy_distance = INF
	var flee_acc := Vector2.ZERO
	if not is_instance_valid(ship):
		return
	if primary_target != null:
		var offset := ship.global_position - primary_target.global_position
		var dist_sq := offset.length_squared()
		nearest_enemy_distance = sqrt(dist_sq) if dist_sq > 0.0 else 0.0
		if dist_sq < 1.0:
			flee_acc += Vector2.RIGHT
		else:
			flee_acc += offset / dist_sq
	var roster = _cached_roster(ship)
	if roster == null:
		_prune_ships_inplace(enemies)
		_prune_ships_inplace(allies)
		if primary_target == null:
			flee_acc = _add_hostile_metrics(ship, enemies, flee_acc)
		for ally in allies:
			var to_ally := ally.global_position - ship.global_position
			if to_ally.length_squared() > 1.0:
				flee_acc += to_ally.normalized() * 0.2
	else:
		var allies_started := _Probe.begin()
		var allies_bucket: Array = roster.ships_by_team.get(ship.team_id, [])
		for other in allies_bucket:
			var live := live_ship(other)
			if live == null or live == ship:
				continue
			var to_ally := live.global_position - ship.global_position
			if to_ally.length_squared() > 1.0:
				flee_acc += to_ally.normalized() * 0.2
		_Probe.end(&"NpcPerception.allies", allies_started)
	if home != ship.global_position:
		var to_home := home - ship.global_position
		if to_home.length_squared() > 1.0:
			flee_acc += to_home.normalized() * 0.35
	if flee_acc.length_squared() < 0.0001:
		flee_direction = -ship.facing_direction()
	else:
		flee_direction = flee_acc.normalized()
	threat_near_protectee = false
	var protectee := live_node2d(guard_target)
	if protectee == null or roster == null:
		return
	var radius := profile.effective_engage_radius() if profile else 900.0
	var threat: Combatant = roster.nearest_hostile_combatant(protectee.global_position, ship.team_id, ship) as Combatant
	if threat != null and threat.global_position.distance_squared_to(protectee.global_position) <= radius * radius:
		threat_near_protectee = true


func _add_hostile_metrics(ship: Ship, others: Array, flee_acc: Vector2) -> Vector2:
	for other in others:
		var live := live_ship(other)
		if live == null or live == ship or live.team_id == ship.team_id:
			continue
		var offset := ship.global_position - live.global_position
		var dist_sq := offset.length_squared()
		if dist_sq < nearest_enemy_distance * nearest_enemy_distance:
			nearest_enemy_distance = sqrt(dist_sq) if dist_sq > 0.0 else 0.0
		if dist_sq < 1.0:
			flee_acc += Vector2.RIGHT
		else:
			flee_acc += offset / dist_sq
	return flee_acc


func _pick_target(ship: Ship, profile: NpcProfile, guard_target) -> Combatant:
	if not is_instance_valid(ship) or not ship.is_inside_tree():
		return null
	var origin := ship.global_position
	var protectee := live_node2d(guard_target)
	if profile and profile.duty == NpcProfile.Duty.GUARD and protectee != null:
		origin = protectee.global_position
	var roster = _cached_roster(ship)
	if roster:
		return roster.nearest_hostile_combatant(origin, ship.team_id, ship)
	var best: Combatant = null
	var best_d := INF
	for node in ship.get_tree().get_nodes_in_group(Combatant.GROUP):
		var other := live_combatant(node)
		if other == null or other == ship:
			continue
		if other.team_id == ship.team_id:
			continue
		var d := other.global_position.distance_squared_to(origin)
		if d < best_d:
			best_d = d
			best = other
	return best


func _cached_roster(ship: Ship):
	if _roster != null:
		return _roster
	if ship == null:
		return null
	_roster = _Roster.from_node(ship)
	return _roster


func _prune_ships_inplace(ships: Array) -> void:
	var write := 0
	for i in ships.size():
		var live := live_ship(ships[i])
		if live == null:
			continue
		ships[write] = live
		write += 1
	ships.resize(write)


func has_engageable_enemy(ship: Ship, profile: NpcProfile) -> bool:
	var target := live_combatant(primary_target)
	primary_target = target
	if not is_instance_valid(ship) or profile == null or target == null:
		return false
	return ship.global_position.distance_to(target.global_position) <= profile.effective_engage_radius()
