extends "res://scripts/test/automated_check_tree.gd"

const SHIP_SCENE := preload("res://scene/entity/ship/ship.tscn")
var roster := CombatRoster.new()
var failures: PackedStringArray = []
var holder: Node2D
class Fixture extends Node2D:
	var combat_roster: CombatRoster


func _initialize() -> void:
	call_deferred("_run")


func _ship(pos: Vector2, team: int) -> Ship:
	var ship: Ship = SHIP_SCENE.instantiate()
	ship.disable_mode = CollisionObject2D.DISABLE_MODE_KEEP_ACTIVE
	ship.process_mode = Node.PROCESS_MODE_DISABLED
	ship.npc_profile = null
	ship.use_player_pilot = false
	ship.team_id = team
	holder.add_child(ship)
	ship.global_position = pos
	roster.register(ship)
	return ship


func _expect(ok: bool, label: String) -> void:
	if not ok:
		failures.append(label)


func _run() -> void:
	holder = Fixture.new()
	holder.combat_roster = roster
	root.add_child(holder)
	holder.add_to_group("ground")
	roster.rebuild(self)
	roster.force_spatial_queries = true
	roster.detailed_stats_enabled = true
	var a := _ship(Vector2(10, 10), 1)
	var b := _ship(Vector2(300, 10), 1)
	_expect(roster.nearest_hostile_ship(Vector2.ZERO, 0, INF) == a, "initial")
	a.position = Vector2(20000, -20000)
	await process_frame
	_expect(roster.nearest_hostile_ship(a.global_position, 0, 1) == a, "automatic teleport notification")
	await physics_frame
	a.velocity = Vector2(30000, 0)
	var old_position := a.global_position
	a.move_and_slide()
	await process_frame
	_expect(a.global_position != old_position, "ordinary movement occurred")
	_expect(roster.nearest_hostile_ship(a.global_position, 0, 1) == a, "automatic ordinary movement")
	holder.position = Vector2(-40000, 40000)
	await physics_frame
	await process_frame
	_expect(roster.nearest_hostile_ship(a.global_position, 0, 1) == a, "automatic parent notification")
	a.position = Vector2(10, 10)
	await process_frame
	roster.nearest_hostile_ship(a.global_position, 0, INF)
	var before: int = roster.query_stats.cache_hits
	a.position += Vector2.ONE
	await process_frame
	roster.nearest_hostile_ship(a.global_position, 0, INF)
	_expect(roster.query_stats.cache_hits > before, "same cell cache reuse")
	# 两个桶都有同阵营留守成员，迁移不会改变敌方非空桶集合。
	var keep_a := _ship(a.global_position + Vector2(5, 0), 1)
	var keep_b := _ship(b.global_position + Vector2(5, 0), 1)
	var query_origin := a.global_position
	roster.nearest_hostile_ship(query_origin, 0, INF)
	before = roster.query_stats.cache_hits
	a.global_position = b.global_position + Vector2.ONE
	await process_frame
	roster.nearest_hostile_ship(query_origin, 0, INF)
	_expect(roster.query_stats.cache_hits > before, "occupied bucket migration reuses order")
	keep_a.free()
	keep_b.free()
	a.team_id = 2
	a.team_id = 0
	roster.tick(self)
	_expect(not roster.ships_by_team.get(1, []).has(a), "old team removed")
	_expect(roster.ships_by_team.get(0, []).count(a) == 1, "new team unique")
	a.team_id = 2
	a.is_dead = true
	a._notify_combat_state_changed()
	roster.tick(self)
	_expect(not roster.ships.has(a), "team then death")
	for bucket in roster.ships_by_team.values():
		_expect(not bucket.has(a), "dead absent from all teams")
	a.is_dead = false
	a._notify_combat_state_changed()
	roster.tick(self)
	_expect(roster.ships.count(a) == 1, "restore")
	# 删除队列必须通过生命周期退出移除成员。
	b.queue_free()
	await process_frame
	await process_frame
	_expect(roster.ships.size() == 1, "release")
	var c := _ship(a.global_position + Vector2(20, 0), 2)
	var d := _ship(a.global_position - Vector2(20, 0), 2)
	var origin := a.global_position
	a.free()
	for mode in 3:
		roster.force_linear_queries = mode == 0
		roster.force_spatial_queries = mode != 0
		roster.enable_bucket_cache = mode == 2
		_expect(roster.nearest_hostile_ship(origin, 0, INF) == c, "stable tie after swap deletion")
		_expect(roster.nearest_hostile_ship(origin + Vector2.ONE, 0, INF) == c, "same cell query right")
		_expect(roster.nearest_hostile_ship(origin - Vector2.ONE, 0, INF) == d, "same cell query left")
	var station := Combatant.new()
	holder.add_child(station)
	station.global_position = origin
	station.team_id = 1
	roster.register(station)
	_expect(roster.nearest_hostile_combatant(origin, 0, null) == station, "protectee origin")
	_expect(roster.nearest_hostile_ship(origin, 0, INF) == c, "ship only")
	for i in 300:
		roster.nearest_hostile_ship(Vector2(i * 256, -i * 256), 0, INF)
	_expect(roster._bucket_cache.size() <= 256, "bounded LRU")
	# 真实炮塔的恢复通知由既有站体验收覆盖。
	c.free()
	d.free()
	station.free()
	_expect(roster.combatants.is_empty(), "empty roster")
	_expect(roster.nearest_hostile_combatant(origin, 0, null) == null, "empty query")
	print("notification_stats=", roster.get_query_stats())
	holder.free()
	roster = null
	await process_frame
	for failure in failures:
		push_error(failure)
	print("combat_roster_lifecycle_check: ", "OK" if failures.is_empty() else "FAILED")
	finish_check(0 if failures.is_empty() else 1)
