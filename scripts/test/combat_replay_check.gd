extends SceneTree

## Headless：固定 tick 录制后回放，开火槽位一致。

const _Assert := preload("res://scripts/test/check_assert.gd")

const _Replay := preload("res://scripts/debug/combat_replay.gd")
const SHIP_SCENE := preload("res://scene/entity/ship/ship.tscn")


func _initialize() -> void:
	var failures: PackedStringArray = []
	var host := Node2D.new()
	host.name = "ReplayHost"
	root.add_child(host)
	current_scene = host
	var path := ProjectSettings.globalize_path("user://combat_replay_check.jsonl")
	_Replay.begin_record(path, true)
	var cmd := ShipCommand.new()
	cmd.aim_direction = Vector2.RIGHT
	cmd.thrusting = true
	cmd.fire_slots[0] = true
	for tick in 8:
		_Replay.advance_physics()
		_Replay.record("TapeShip", cmd)
	_Replay.flush()
	var err := _Replay.begin_playback(path, true)
	if err != OK:
		failures.append("playback failed to open")
	else:
		for tick in 8:
			_Replay.advance_physics()
			var replayed := _Replay.command_for("TapeShip")
			_Assert.keep(replayed.thrusting, "tick %d missing thrust" % tick, failures)
			_Assert.keep(replayed.fire_slots[0], "tick %d missing fire slot 0" % tick, failures)
	var packed := SHIP_SCENE
	if packed == null:
		failures.append("missing ship scene")
	else:
		var ship := packed.instantiate() as Ship
		if ship == null:
			failures.append("ship scene did not instantiate Ship")
		else:
			ship.name = "ReplayShip"
			ship.use_player_pilot = false
			host.add_child(ship)
	host.queue_free()
	if failures.is_empty():
		print("combat_replay_check: OK")
		quit(0)
	else:
		for line in failures:
			push_error("combat_replay_check: " + line)
		quit(1)
