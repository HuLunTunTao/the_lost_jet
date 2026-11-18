extends "res://scripts/test/automated_check_tree.gd"

## 覆盖脱树池所有权、跨重载归还、退出幂等性及尚未执行的音频挂树回调。
const _Assert := preload("res://scripts/test/check_assert.gd")

var _failures: PackedStringArray = []

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var prewarm := root.get_node("VfxPrewarm")
	prewarm.cancel_prewarm()
	await process_frame
	await process_frame
	ExplosionFx.begin_session()
	for cycle in 3:
		ExplosionFx.warm_sprite_pool()
		var old_ids: Array[int] = []
		for fx in ExplosionFx._sprite_pool:
			old_ids.append(fx.get_instance_id())
		_expect(old_ids.size() == ExplosionFx.POOL_SIZE, "warm pool capacity")
		var active := ExplosionFx.acquire_sprite()
		var active_id := active.get_instance_id()
		root.add_child(active)
		ExplosionFx.reload_baked_assets()
		for id in old_ids:
			if id != active_id:
				_expect(not is_instance_id_valid(id), "reload must free detached idle node")
		_expect(ExplosionFx.release_sprite_to_pool(active), "old-generation return handled")
		await process_frame
		await process_frame
		_expect(not is_instance_id_valid(active_id), "old-generation node freed")
		ExplosionFx.warm_sprite_pool()
		var idle_ids: Array[int] = []
		for fx in ExplosionFx._sprite_pool:
			idle_ids.append(fx.get_instance_id())
		var closing := ExplosionFx.acquire_sprite()
		var closing_id := closing.get_instance_id()
		root.add_child(closing)
		ExplosionFx.shutdown()
		ExplosionFx.shutdown()
		for id in idle_ids:
			if id != closing_id:
				_expect(not is_instance_id_valid(id), "shutdown must free detached idle node")
		_expect(ExplosionFx.acquire_sprite() == null, "shutdown blocks new allocations")
		ExplosionFx.warm_sprite_pool()
		_expect(ExplosionFx._sprite_pool.is_empty(), "shutdown blocks rewarm")
		_expect(ExplosionFx.release_sprite_to_pool(closing), "closing return handled")
		await process_frame
		await process_frame
		_expect(not is_instance_id_valid(closing_id), "closing active node freed")
		ExplosionFx.begin_session()

	var owner := Node.new()
	root.add_child(owner)
	JetAudio.begin_session()
	JetAudio.sync_thrust(owner, true)
	var pending_id := JetAudio._hum.get_instance_id()
	JetAudio.stop_all()
	_expect(not is_instance_id_valid(pending_id), "unattached player freed before deferred add")
	await process_frame
	await process_frame
	_expect(not is_instance_valid(JetAudio._hum), "stale deferred attach cannot revive player")
	JetAudio.sync_thrust(owner, true)
	await process_frame
	await process_frame
	_expect(is_instance_valid(JetAudio._hum) and JetAudio._hum.playing, "normal audio still starts")
	JetAudio.play_shut_down()
	JetAudio.shutdown()
	JetAudio.shutdown()
	JetAudio.sync_thrust(owner, true)
	JetAudio.play_shut_down()
	_expect(not is_instance_valid(JetAudio._hum) and not is_instance_valid(JetAudio._shut), "shutdown blocks audio recreation")
	if _failures.is_empty():
		print("runtime_cleanup_check: OK cycles=3 driver=%s" % AudioServer.get_driver_name())
		finish_check(0)
	else:
		for failure in _failures:
			printerr("runtime_cleanup_check: FAIL ", failure)
		finish_check(1)

func _expect(condition: bool, message: String) -> void:
	_Assert.keep(condition, message, _failures)
