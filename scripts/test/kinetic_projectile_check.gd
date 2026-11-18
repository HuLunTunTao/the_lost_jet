extends "res://scripts/test/automated_check_tree.gd"

## Headless：数组动能弹会位移、打伤敌舰、不伤同队；友军接触会穿过而不是卡住。

const _Assert := preload("res://scripts/test/check_assert.gd")

const SHIP_SCENE := preload("res://scene/entity/ship/ship.tscn")
const _Pool := preload("res://scripts/entity/ship/projectile_pool.gd")
const _Roster := preload("res://scripts/ground/combat_roster.gd")


class Fixture extends Node2D:
	var combat_roster
	var projectile_pool


func _initialize() -> void:
	var failures: PackedStringArray = []
	var ground := Fixture.new()
	ground.name = "Ground"
	ground.combat_roster = _Roster.new()
	ground.projectile_pool = _Pool.new()
	ground.projectile_pool.name = "ProjectilePool"
	root.add_child(ground)
	ground.add_to_group(&"ground")
	ground.add_child(ground.projectile_pool)
	var shooter: Ship = SHIP_SCENE.instantiate()
	shooter.team_id = 0
	shooter.npc_profile = null
	shooter.use_player_pilot = false
	shooter.process_mode = Node.PROCESS_MODE_DISABLED
	ground.add_child(shooter)
	shooter.global_position = Vector2(0, 0)
	var enemy: Ship = SHIP_SCENE.instantiate()
	enemy.team_id = 1
	enemy.npc_profile = null
	enemy.use_player_pilot = false
	enemy.process_mode = Node.PROCESS_MODE_DISABLED
	ground.add_child(enemy)
	enemy.global_position = Vector2(180, 0)
	var ally: Ship = SHIP_SCENE.instantiate()
	ally.team_id = 0
	ally.npc_profile = null
	ally.use_player_pilot = false
	ally.process_mode = Node.PROCESS_MODE_DISABLED
	ground.add_child(ally)
	ally.global_position = Vector2(0, 180)
	process_frame.connect(func() -> void:
		ground.combat_roster.rebuild(self)
		_Assert.keep(not (ground.combat_roster.ships.size() < 3), "roster ships %s, expected 3" % ground.combat_roster.ships.size(), failures)
		var pool = ground.projectile_pool
		var enemy_hp := enemy.hp
		var enemy_shield := enemy.shield
		pool.spawn_kinetic(Vector2(40, 0), Vector2.RIGHT, 0, 30, Color.WHITE, 600, int(CombatDamage.Type.KINETIC), shooter)
		_Assert.keep(not (pool.kinetic_count() < 1), "spawn_kinetic did not add a live slot", failures)
		var start_pos: Vector2 = pool.kinetic_position(0)
		for _i in 40:
			pool.tick(1.0 / 60.0)
		_Assert.keep(not (enemy.hp >= enemy_hp and enemy.shield >= enemy_shield), "enemy hull/shield stayed hp=%s shield=%s (start_pos=%s)" % [enemy.hp, enemy.shield, start_pos], failures)
		_Assert.keep(not (pool.kinetic_count() != 0), "bullet should retire after hitting enemy, live=%s" % pool.kinetic_count(), failures)
		var ally_hp := ally.hp
		var ally_shield := ally.shield
		pool.spawn_kinetic(Vector2(0, 40), Vector2.DOWN, 0, 30, Color.WHITE, 600, int(CombatDamage.Type.KINETIC), shooter)
		for _j in 40:
			pool.tick(1.0 / 60.0)
		_Assert.keep(not (ally.hp != ally_hp or not is_equal_approx(ally.shield, ally_shield)), "same-team ship took damage hp %s->%s shield %s->%s" % [ally_hp, ally.hp, ally_shield, ally.shield], failures)
		_Assert.keep(not (pool.kinetic_count() < 1), "friendly pass-through should keep the bullet alive", failures)
		var after_friend: Vector2 = pool.kinetic_position(0)
		_Assert.keep(not (after_friend.y < 80.0), "bullet should pass through ally, pos=%s" % after_friend, failures)
		_finish(failures)
	, CONNECT_ONE_SHOT)


func _finish(failures: PackedStringArray) -> void:
	if failures.is_empty():
		print("kinetic_projectile_check: OK")
		finish_check(0)
	else:
		for line in failures:
			push_error("kinetic_projectile_check: " + line)
		finish_check(1)
