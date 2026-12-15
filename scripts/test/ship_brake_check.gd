extends "res://scripts/test/automated_check_tree.gd"

const HULL := preload("res://scene/entity/ship/ship.tscn")
const SYNC := preload("res://scene/entity/plane/component/player_input_multiplayer_synchronizer.tscn")
const Assert := preload("res://scripts/test/check_assert.gd")

var failures: PackedStringArray = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var ship := HULL.instantiate() as Ship
	ship.loadout = ShipLoadout.new()
	ship.loadout.weapons.resize(4)
	root.add_child(ship)
	ship.set_process(false)
	var cmd := ShipCommand.new()
	cmd.thrusting = true
	cmd.brake_strength = 1.0
	ship._apply_drive_command(cmd)
	ship.velocity = Vector2(0, 200)
	var fuel := ship.fuel_amount
	ship._move(0.1)
	Assert.keep(ship.velocity.is_equal_approx(Vector2(0, 170)), "横向制动或双键优先级错误", failures)
	Assert.keep(ship.fuel_amount < fuel, "制动未耗油", failures)
	ship.velocity = Vector2(0, 1)
	ship._move(0.1)
	ship._damp(0.1)
	Assert.keep(ship.velocity == Vector2.ZERO, "制动越过零点", failures)
	ship._move(0.1)
	ship._move(0.1)
	Assert.keep(ship.velocity.is_equal_approx(Vector2(-13, 0)), "持续倒车不稳定", failures)
	cmd.thrusting = false
	cmd.brake_strength = 0.0
	ship._apply_drive_command(cmd)
	ship._move(0.1)
	cmd.brake_strength = 0.5
	ship._apply_drive_command(cmd)
	ship._move(0.1)
	Assert.keep(ship.velocity.x > -13 and ship.velocity.x < 0, "再次按下未制动", failures)
	ship.fuel_amount = 0.0
	var before := ship.velocity
	ship._move(0.1)
	Assert.keep(ship.velocity == before, "无燃料仍能制动", failures)
	_check_serialization(cmd)
	_check_pilots(ship)
	ship.queue_free()
	if failures.is_empty():
		print("ship_brake_check: OK")
	finish_check(0 if failures.is_empty() else 1)


func _check_serialization(cmd: ShipCommand) -> void:
	var sync := SYNC.instantiate()
	sync.write_command(cmd)
	var received: ShipCommand = sync.to_command()
	Assert.keep(received.brake_strength == 0.5, "联机命令丢失模拟制动", failures)
	sync.free()
	var path := "user://brake_check.jsonl"
	CombatReplay.begin_record(path)
	CombatReplay.advance_physics()
	CombatReplay.record("Brake", cmd)
	CombatReplay.flush()
	Assert.keep(CombatReplay.begin_playback(path) == OK, "无法读取回放", failures)
	CombatReplay.advance_physics()
	Assert.keep(CombatReplay.command_for("Brake").brake_strength == 0.5, "回放丢失制动", failures)
	CombatReplay.reset()


func _check_pilots(ship: Ship) -> void:
	ship.infinite_fuel = true
	var convoy := ConvoyPilot.new()
	ship.add_child(convoy)
	convoy.waypoint = ship.position + Vector2(800, 0)
	ship.velocity = Vector2(230, 0)
	Assert.keep(convoy.poll_command(ship).brake_strength > 0.0, "商船超速未制动", failures)
	ship.velocity = Vector2.ZERO
	Assert.keep(convoy.poll_command(ship).brake_strength == 0.0, "商船停车后误倒车", failures)
	var npc := NpcPilot.new()
	npc.profile = NpcProfile.new()
	var slot := NpcFormation.new()
	root.add_child(slot)
	slot.anchor_position = ship.position + Vector2(800, 0)
	npc.set_formation(slot, 0)
	ship.add_child(npc)
	ship.velocity = Vector2(-180, 0)
	var order := npc.poll_command(ship)
	Assert.keep(order.brake_strength > 0.0 and not order.thrusting, "编队急转未制动", failures)
	ship.velocity = Vector2.ZERO
	Assert.keep(npc.poll_command(ship).brake_strength == 0.0, "编队停车后未松刹车", failures)
	slot.queue_free()
