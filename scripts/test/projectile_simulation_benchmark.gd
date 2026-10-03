extends "res://scripts/test/automated_check_tree.gd"

## 隔离规模诊断，headless 不作为正式FPS成绩；两个后端使用相同目标、种子和delta。
const _Pool := preload("res://scripts/entity/ship/projectile_pool.gd")
var _rows: Array = []
class Fixture extends Node2D:
	var combat_roster := CombatRoster.new()
	var projectile_pool
class Target extends Combatant:
	var hits: int = 0
	func _ready() -> void:
		super._ready()
		add_to_group("station_turret")
		collision_layer = 0
	func hit(_damage, _type: CombatDamage.Type = CombatDamage.Type.UNTYPED) -> void:
		hits += 1

func _initialize() -> void:
	_run.call_deferred()
func _run() -> void:
	for count in [100, 500, 1000, 5000]:
		for repeat in 3:
			for backend in (["script", "native"] if repeat % 2 == 0 else ["native", "script"]):
				_measure(count, repeat, backend)
	var output := OS.get_environment("PROJECTILE_SCALE_OUT")
	if not output.is_empty():
		var file := FileAccess.open(output, FileAccess.WRITE)
		if file == null:
			push_error("scale output unavailable")
			finish_check(1)
			return
		file.store_string(JSON.stringify(_rows, "\t"))
		file.close()
	print("projectile_simulation_benchmark: OK rows=%s" % _rows.size())
	finish_check(0)
func _measure(count: int, repeat: int, backend: String) -> void:
	var fixture := Fixture.new()
	root.add_child(fixture)
	fixture.combat_roster.candidate_backend = "native"
	fixture.projectile_pool = _Pool.new()
	fixture.add_child(fixture.projectile_pool)
	fixture.projectile_pool.configure_draw_backend("native")
	fixture.projectile_pool.configure_simulation_backend(backend)
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261004
	var targets: Array[Target] = []
	for i in 150:
		var target := Target.new()
		fixture.add_child(target)
		target.position = Vector2(rng.randf_range(-1000, 1000), rng.randf_range(-1000, 1000))
		targets.append(target)
		fixture.combat_roster.register(target)
	for i in count:
		fixture.projectile_pool.spawn_kinetic(Vector2(rng.randf_range(-1500, 1500), rng.randf_range(-1500, 1500)), Vector2.RIGHT, 0, 1, Color.WHITE, 600, 1, null)
	var work := 0
	var start := Time.get_ticks_usec()
	for frame in 120:
		work += fixture.projectile_pool.kinetic_count()
		fixture.projectile_pool.tick(1.0 / 60.0)
	var elapsed := Time.get_ticks_usec() - start
	var hits: Array[int] = []
	for target in targets:
		hits.append(target.hits)
	_rows.append({"count": count, "repeat": repeat, "backend": backend, "microseconds": elapsed,
		"microseconds_per_tick": float(elapsed) / 120.0, "active_bullet_steps": work,
		"microseconds_per_bullet_step": float(elapsed) / maxf(work, 1),
		"live_after": fixture.projectile_pool.kinetic_count(), "hits": hits})
	fixture.free()
