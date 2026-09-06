extends SceneTree

## Headless：弹体池 acquire/release 复用同一实例，无同时存活上限。

const _Pool := preload("res://scripts/entity/ship/projectile_pool.gd")
const BULLET_SCENE := preload("res://scene/entity/plane/component/bullet.tscn")


func _initialize() -> void:
	var failures: PackedStringArray = []
	if _Pool == null:
		failures.append("missing projectile_pool.gd")
		_finish(failures)
		return
	var pool = _Pool.new()
	pool.name = "ProjectilePool"
	root.add_child(pool)
	if pool.get("MAX_LIVE") != null:
		failures.append("ProjectilePool should not cap MAX_LIVE")
	if not pool.has_method("acquire") or not pool.has_method("release"):
		failures.append("pool missing acquire/release")
		_finish(failures)
		return
	var first = pool.acquire(BULLET_SCENE)
	if first == null:
		failures.append("acquire should return a bullet")
		_finish(failures)
		return
	root.add_child(first)
	pool.release(first)
	var second = pool.acquire(BULLET_SCENE)
	if second != first:
		failures.append("release then acquire should reuse the same bullet")
	var extras: Array = []
	for _i in 300:
		var bullet = pool.acquire(BULLET_SCENE)
		if bullet == null:
			failures.append("acquire should grow past former 256 cap")
			break
		extras.append(bullet)
	for bullet in extras:
		pool.release(bullet)
	if second:
		pool.release(second)
	_finish(failures)


func _finish(failures: PackedStringArray) -> void:
	if failures.is_empty():
		print("projectile_pool_check: OK")
		quit(0)
	else:
		for line in failures:
			push_error("projectile_pool_check: " + line)
		quit(1)
