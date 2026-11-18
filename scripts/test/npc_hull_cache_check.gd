extends SceneTree

## Headless：几何缓存与未缓存对 closest/normal/sdf 等价；失效后重扫。

const _Assert := preload("res://scripts/test/check_assert.gd")

const _Hull := preload("res://scripts/entity/ship/npc/npc_hull.gd")
const STATION_SCENE := preload("res://scene/entity/building/space_station.tscn")

var _failures: PackedStringArray = []


func _initialize() -> void:
	var packed := STATION_SCENE as PackedScene
	if packed == null:
		_failures.append("missing space_station.tscn")
		_finish()
		return
	var station := packed.instantiate() as SpaceStation
	root.add_child(station)
	process_frame.connect(_after_ready.bind(station), CONNECT_ONE_SHOT)


func _after_ready(station: SpaceStation) -> void:
	var froms: Array[Vector2] = [
		station.global_position + Vector2(400, 0),
		station.global_position + Vector2(-220, 180),
		station.global_position + Vector2(0, -50),
		station.global_position + Vector2(900, 40),
	]
	_Hull.cache_enabled = false
	_Hull.clear_cache()
	var uncached: Array[Dictionary] = []
	for from in froms:
		uncached.append(_Hull.query_body(station, from, 48.0))
	var prim_a := _Hull.primary_shape(station)
	_Hull.cache_enabled = true
	_Hull.clear_cache()
	var prim_b := _Hull.primary_shape(station)
	var prim_c := _Hull.primary_shape(station)
	if prim_a.is_empty() or prim_b.is_empty():
		_failures.append("station missing primary shape")
	elif prim_a.shape != prim_b.shape or prim_b.shape != prim_c.shape:
		_failures.append("cached primary shape should match scan")
	for i in froms.size():
		var cached_q := _Hull.query_body(station, froms[i], 48.0)
		_Assert.keep(_same_query(uncached[i], cached_q), "query mismatch at %s" % str(froms[i]), _failures)
	station.rotation = 0.7
	_Hull.cache_enabled = false
	_Hull.clear_cache()
	var rotated_uncached := _Hull.query_body(station, station.global_position + Vector2(400, 0), 48.0)
	_Hull.cache_enabled = true
	_Hull.clear_cache()
	var rotated_cached := _Hull.query_body(station, station.global_position + Vector2(400, 0), 48.0)
	_Assert.keep(_same_query(rotated_uncached, rotated_cached), "rotated station cache mismatch", _failures)
	var before := _Hull.primary_shape(station)
	_Hull.bump_epoch(station)
	var after := _Hull.primary_shape(station)
	_Assert.keep(not (before.is_empty() or after.is_empty() or before.shape != after.shape), "epoch bump should rescan to the same selected shape", _failures)
	_Hull.cache_enabled = false
	_Hull.clear_cache()
	var uncached_list: Array = _Hull.shape_list(station)
	_Hull.cache_enabled = true
	_Hull.clear_cache()
	var cached_list: Array = _Hull.shape_list(station)
	var cached_again: Array = _Hull.shape_list(station)
	_Assert.keep(not (uncached_list.size() < 1), "station shape_list should find collision shapes", _failures)
	if cached_list.size() != uncached_list.size() or cached_again.size() != cached_list.size():
		_failures.append("cached shape_list size mismatch")
	elif not cached_list.is_empty() and cached_list[0].shape != uncached_list[0].shape:
		_failures.append("cached shape_list first shape mismatch")
	var circle := CircleShape2D.new()
	circle.radius = 23.0
	var xf := Transform2D(0.3, Vector2(120, -40))
	var from_center := _Hull.ray_surface(circle, xf, xf.origin, Vector2.RIGHT, 48.0)
	var expect := xf.origin + Vector2.RIGHT * (23.0 + 48.0)
	_Assert.keep(not (from_center.distance_to(expect) > 0.2), "circle ray from center should hit inflated surface", _failures)
	var outside := xf.origin + Vector2(400, 0)
	var from_out := _Hull.ray_surface(circle, xf, outside, Vector2.LEFT, 48.0)
	_Assert.keep(not (from_out.distance_to(outside) > 0.2), "circle ray from outside should keep origin", _failures)
	if not after.is_empty():
		var inflate := 48.0
		for from in froms:
			var q := _Hull.query_shape(after.shape, after.xf, from, inflate)
			var sdf := _Hull.sdf_shape(after.shape, after.xf, from, inflate)
			_Assert.keep(not (absf(float(q.sdf) - sdf) > 0.05), "sdf_shape mismatch at %s" % str(from), _failures)
	station.free()
	_finish()


func _same_query(a: Dictionary, b: Dictionary) -> bool:
	if absf(float(a.sdf) - float(b.sdf)) > 0.05:
		return false
	if (a.closest as Vector2).distance_to(b.closest as Vector2) > 0.05:
		return false
	if (a.normal as Vector2).distance_to(b.normal as Vector2) > 0.05:
		return false
	return true


func _finish() -> void:
	if _failures.is_empty():
		print("npc_hull_cache_check: OK")
		quit(0)
	else:
		for line in _failures:
			push_error("npc_hull_cache_check: " + line)
		quit(1)
