extends "res://scripts/test/automated_check_tree.gd"

## 直接调用原生 poll；不先运行脚本决策或护卫清理，避免掩盖悬空 Variant。
const SHIP := preload("res://scene/entity/ship/ship.tscn")
var failures: PackedStringArray = []
var cases: int = 0

class Fixture extends Ground:
	func _ready() -> void:
		add_to_group(&"ground")
		set_process(false)

class EscortFixture extends Node2D:
	var protectee: Node2D
	var protectee_velocity := Vector2.ZERO
	var ring_radius_px := 90.0
	var contour_inflate := 50.0
	var free_protectee_on_slot := false
	var free_self_on_slot := false
	var replacements: Array[Node] = []
	func slot_position(_slot: int) -> Vector2:
		if free_protectee_on_slot and is_instance_valid(protectee):
			protectee.free()
			for i in 128:
				var replacement := Node2D.new()
				get_parent().add_child(replacement)
				replacements.append(replacement)
		if free_self_on_slot:
			# 对象在回调返回时已待删除；调用方不能继续读取其属性。
			queue_free()
		return Vector2(90, 0)
	func protectee_position() -> Vector2:
		# 故意不清理 protectee，原生读取必须独立校验。
		return Vector2.ZERO

class GridFixture extends NpcNavGrid:
	var path_calls: int = 0
	func _ready() -> void:
		pass
	func has_line_of_sight(_from: Vector2, _to: Vector2) -> bool:
		queue_free()
		return false
	func find_path(_from: Vector2, _to: Vector2, _store: bool = true) -> PackedVector2Array:
		path_calls += 1
		return PackedVector2Array()

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	if not ClassDB.class_exists(&"NpcController"):
		failures.append("NpcController unavailable")
	else:
		for name in ["guard_freed", "guard_queued", "guard_dead_ship", "guard_building_revive", "escort_freed", "escort_callback", "escort_self_free", "escort_node_freed", "formation_freed", "slots_freed", "weapon_freed", "grid_callback", "ground_exit"]:
			var selected := ""
			for arg in OS.get_cmdline_user_args():
				if arg.begins_with("--lifetime-case="):
					selected = arg.trim_prefix("--lifetime-case=")
			if not selected.is_empty() and selected != name:
				continue
			await _check(name)
	if failures.is_empty():
		print("npc_native_lifetime_check: OK cases=%d" % cases)
		finish_check(0)
	else:
		for failure in failures:
			printerr(failure)
		finish_check(1)

func _ship(parent: Node, team: int) -> Ship:
	var ship := SHIP.instantiate() as Ship
	ship.use_player_pilot = false
	ship.npc_profile = null
	ship.team_id = team
	parent.add_child(ship)
	ship.process_mode = Node.PROCESS_MODE_DISABLED
	return ship

func _poll(native: RefCounted, ship: Ship, pilot: NpcPilot, command: ShipCommand, label: String) -> void:
	native.call("notify_hit")
	if not bool(native.call("poll", ship, pilot, command, 0.2, false)):
		failures.append(label + ": poll rejected")
	if not command.aim_direction.is_finite():
		failures.append(label + ": non-finite aim")

func _check(label: String) -> void:
	cases += 1
	print("lifetime case: " + label)
	var fixture := Fixture.new()
	root.add_child(fixture)
	var ship := _ship(fixture, 0)
	var pilot := NpcPilot.new()
	pilot.decision_backend = "script"
	pilot.profile = NpcProfile.new()
	pilot.profile.duty = NpcProfile.Duty.GUARD
	ship.add_child(pilot)
	var target := _ship(fixture, 0)
	target.position = Vector2(150, 0)
	pilot.guard_target = target
	var native: RefCounted = ClassDB.instantiate(&"NpcController")
	var rng := RandomNumberGenerator.new()
	rng.seed = 91827
	if not bool(native.call("setup", pilot.profile, rng, "Guard")):
		failures.append(label + ": setup rejected")
	if OS.get_environment("NPC_REQUIRE_SANITIZERS") == "1" and native.call("inspect").get("sanitizers", "none") != "address,undefined":
		failures.append(label + ": expected instrumented extension")
	var command := ShipCommand.new()
	var callback_grid: GridFixture
	match label:
		"guard_freed":
			target.free()
		"guard_queued":
			target.queue_free()
			_poll(native, ship, pilot, command, label + " pending")
			if pilot.guard_target != null:
				failures.append(label + ": pending target retained")
			await process_frame
			await process_frame
		"guard_dead_ship":
			target.is_dead = true
		"guard_building_revive":
			var building := Building.new()
			fixture.add_child(building)
			building.process_mode = Node.PROCESS_MODE_DISABLED
			pilot.guard_target = building
			building.is_destroyed = true
			_poll(native, ship, pilot, command, label + " dead")
			if pilot.guard_target != building:
				failures.append(label + ": destroyed building cleared")
			building.is_destroyed = false
			_poll(native, ship, pilot, command, label + " revived")
			if native.call("inspect")["state"] != "Guard":
				failures.append(label + ": guarding did not resume")
		"escort_freed", "escort_callback", "escort_self_free":
			var escort := EscortFixture.new()
			escort.protectee = target
			fixture.add_child(escort)
			pilot.escort = escort
			if label == "escort_freed":
				target.free()
				# guard 是另一个存活对象，让代码真实进入 escort 分支。
				pilot.guard_target = ship
			elif label == "escort_callback":
				escort.free_protectee_on_slot = true
			else:
				escort.free_self_on_slot = true
		"escort_node_freed":
			var escort := EscortFixture.new()
			fixture.add_child(escort)
			pilot.escort = escort
			escort.free()
		"formation_freed":
			var formation := Node2D.new()
			fixture.add_child(formation)
			pilot.formation = formation
			formation.free()
			pilot.guard_target = null
			native.call("setup", pilot.profile, rng, "Travel")
		"slots_freed":
			for slot in ship.weapon_slots:
				slot.free()
		"weapon_freed":
			for slot in ship.weapon_slots:
				if is_instance_valid(slot.weapon):
					slot.weapon.free()
		"grid_callback":
			callback_grid = GridFixture.new()
			fixture.add_child(callback_grid)
			fixture.nav_grid = callback_grid
			pilot.guard_target = null
			native.call("setup", pilot.profile, rng, "Return")
			# 首次 poll 确定 home，下一次返回原点需经过导航回调。
			_poll(native, ship, pilot, command, label + " home")
			ship.position = Vector2(300, 0)
			native.call("transition", "Return")
		"ground_exit":
			root.remove_child(fixture)
	_poll(native, ship, pilot, command, label)
	if label == "grid_callback" and not callback_grid.is_queued_for_deletion():
		failures.append(label + ": navigation callback not exercised")
	if label == "grid_callback" and callback_grid.path_calls != 0:
		failures.append(label + ": reused queued grid after callback")
	if label == "formation_freed" and pilot.formation != null:
		failures.append(label + ": formation not cleared")
	if label in ["escort_self_free", "escort_node_freed"] and pilot.escort != null:
		failures.append(label + ": escort not cleared")
	if label in ["escort_freed", "escort_callback"] and pilot.escort.protectee != null:
		failures.append(label + ": protectee not cleared")
	if label in ["guard_freed", "guard_queued", "guard_dead_ship"] and pilot.guard_target != null:
		failures.append(label + ": guard_target not cleared")
	for fire in command.fire_slots:
		if fire:
			failures.append(label + ": fired without hostile")
	fixture.free()
