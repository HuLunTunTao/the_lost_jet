extends "res://scripts/test/automated_check_tree.gd"

## 同一活动场景、相同随机流和逐步输入，比较完整决策链；不执行命令，避免轨迹分叉掩盖原因。
const SHIP := preload("res://scene/entity/ship/ship.tscn")
const PILOT := preload("res://scripts/entity/ship/npc/npc_pilot.gd")
const ROSTER := preload("res://scripts/ground/combat_roster.gd")
var failures: PackedStringArray = []
var extended: bool = false
var comparisons: int = 0

class Fixture extends Ground:
	func _ready() -> void:
		add_to_group(&"ground")
		set_process(false)

class GroupGround extends Node2D:
	var combat_roster: CombatRoster
	func _ready() -> void:
		add_to_group(&"ground")

class GridFixture extends NpcNavGrid:
	func _ready() -> void:
		pass
	func is_blocked(point: Vector2) -> bool:
		return point.x > 100.0 and point.x < 170.0 and absf(point.y) < 55.0
	func has_line_of_sight(from: Vector2, to: Vector2) -> bool:
		for i in 12:
			if is_blocked(from.lerp(to, float(i) / 11.0)):
				return false
		return true
	func find_path(from: Vector2, to: Vector2, _store: bool = true) -> PackedVector2Array:
		return PackedVector2Array([from, Vector2(180, 90), to])

class GroupFixture extends Node2D:
	var protectee: Node2D
	var protectee_velocity := Vector2(12, 4)
	var anchor_velocity := Vector2(20, 0)
	var ring_radius_px: float = 110.0
	var contour_inflate: float = 55.0
	var nav_grid = null
	var arrived: bool = false
	func slot_position(slot: int) -> Vector2:
		return Vector2(200, 100 + slot * 30)
	func protectee_position() -> Vector2:
		return protectee.global_position
	func is_arrived() -> bool:
		return arrived

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	if not ClassDB.class_exists(&"NpcController"):
		failures.append("NpcController unavailable")
	else:
		_check_boundaries()
		_check_native_lifecycle()
		_check_roster_lookup()
		# 静态整改不能给原生端额外增加资源限速；覆盖旧 clamp 的边界及 int64 舍入。
		for speed in [-10, 0, 1, 1000001, 1000000000, 9223372036854775807]:
			_check_sequence(0, 0, "Attack", speed)
		for variant in 2:
			extended = variant == 1
			for personality in 4:
				for style in 2:
					for initial in ["Idle", "Attack", "Flee", "Guard", "Return", "Travel"]:
						_check_sequence(personality, style, initial)
						if not failures.is_empty():
							break
					if not failures.is_empty():
						break
				if not failures.is_empty():
					break
	if failures.is_empty():
		print("npc_native_contract_check: OK comparisons=%d" % comparisons)
		finish_check(0)
	else:
		for failure in failures:
			printerr(failure)
		finish_check(1)

func _ship(fixture: Node2D, team: int, pos: Vector2, projectile_speed: Variant = null) -> Ship:
	var ship := SHIP.instantiate() as Ship
	if extended:
		ship.loadout = load("res://resource/ship/battlecruiser_loadout.tres") as ShipLoadout
		for slot in ship.get_node("RotationNode").get_children():
			if slot is WeaponSlot:
				slot.accepted_sizes.assign([0, 1, 2, 3])
	if projectile_speed != null:
		ship.loadout = ship.loadout.duplicate(true) as ShipLoadout
		for i in 4:
			var definition := WeaponLoadout.new()
			definition.bullet_speed = int(projectile_speed)
			ship.loadout.weapons[i] = definition
	ship.use_player_pilot = false
	ship.npc_profile = null
	ship.team_id = team
	ship.position = pos
	fixture.add_child(ship)
	ship.process_mode = Node.PROCESS_MODE_DISABLED
	return ship

func _check_sequence(personality: int, style: int, initial: String, projectile_speed: Variant = null) -> void:
	var fixture := Fixture.new()
	root.add_child(fixture)
	fixture.combat_roster = ROSTER.new()
	var ship := _ship(fixture, 0, Vector2.ZERO, projectile_speed)
	var enemy := _ship(fixture, 1, Vector2(300, 70))
	var ally := _ship(fixture, 0, Vector2(100, 60))
	if extended:
		var building := Building.new()
		building.team_id = 1
		building.position = Vector2(180, 130)
		fixture.add_child(building)
		building.process_mode = Node.PROCESS_MODE_DISABLED
		var rectangle := RectangleShape2D.new()
		rectangle.size = Vector2(80, 120)
		(ally.get_node("CollisionShape2D") as CollisionShape2D).shape = rectangle
	fixture.combat_roster.rebuild(self)
	if extended:
		var grid := GridFixture.new()
		fixture.add_child(grid)
		fixture.nav_grid = grid
	var profile := NpcProfile.new()
	profile.personality = personality as NpcProfile.Personality
	profile.attack_style = style as NpcProfile.AttackStyle
	profile.aim_noise_deg = 3.0
	profile.duty = NpcProfile.Duty.GUARD if initial == "Guard" else NpcProfile.Duty.FREE
	var pilot := PILOT.new()
	pilot.decision_backend = "script"
	pilot.profile = profile
	ship.add_child(pilot)
	pilot.state_machine.setup(initial)
	pilot.guard_target = ally if initial == "Guard" else null
	var group := GroupFixture.new()
	group.protectee = ally
	group.nav_grid = fixture.nav_grid
	fixture.add_child(group)
	if initial == "Travel":
		pilot.formation = group
	if initial == "Guard" and style == 1:
		pilot.escort = group
	var script_rng := RandomNumberGenerator.new()
	var native_rng := RandomNumberGenerator.new()
	script_rng.seed = 123456
	native_rng.seed = 123456
	pilot._rng = script_rng
	pilot.perception.setup(profile.decision_hz, script_rng)
	pilot._poll_cooldown = script_rng.randf() * pilot._poll_interval()
	var native: RefCounted = ClassDB.instantiate(&"NpcController")
	if not bool(native.call("setup", profile, native_rng, initial)):
		failures.append("setup failed")
		fixture.free()
		return
	if OS.get_environment("NPC_REQUIRE_SANITIZERS") == "1" and native.call("inspect").get("sanitizers", "none") != "address,undefined":
		failures.append("expected instrumented extension")
	var native_command := ShipCommand.new()
	for tick in 240:
		var delta := 1.0 / 60.0 if tick % 7 else 1.0 / 30.0
		ship.global_position = Vector2(tick * 1.3, sin(tick * 0.06) * 90.0)
		ship.velocity = Vector2(35, 12)
		ship.rotation_node.rotation = tick * 0.04
		enemy.global_position = Vector2(300 + sin(tick * 0.1) * 180, cos(tick * 0.04) * 180)
		enemy.velocity = Vector2(40, -20)
		if tick == 40 or tick == 85:
			ship.hp = int(ship.hp_max * 0.1)
		if tick == 65 or tick == 110:
			ship.hp = ship.hp_max
		if tick == 130:
			enemy.is_dead = true
			fixture.combat_roster.mark_combat_state_dirty(enemy)
		if tick == 155:
			enemy.is_dead = false
			fixture.combat_roster.mark_combat_state_dirty(enemy)
		if extended and tick == 90:
			var capsule := CapsuleShape2D.new()
			capsule.radius = 26.0
			capsule.height = 100.0
			(ally.get_node("CollisionShape2D") as CollisionShape2D).shape = capsule
		if extended and tick == 200:
			enemy.free()
			enemy = _ship(fixture, 1, Vector2(420, -90))
			fixture.combat_roster.register(enemy)
		if tick == 180:
			group.arrived = true
		if tick % 23 == 0:
			pilot._on_host_hit()
			native.call("notify_hit")
		var expected := pilot._poll_script(ship, delta)
		if not bool(native.call("poll", ship, pilot, native_command, delta, Weapon.block_laser_and_melee)):
			failures.append("poll failed")
			break
		var actual: Dictionary = native.call("inspect")
		if projectile_speed != null and pilot._weapon_policy.aim_point.distance_to(actual.aim_point) > 0.001:
			failures.append("projectile speed %s intercept differs at tick %s" % [projectile_speed, tick])
		var target_id := pilot._intent.target.get_instance_id() if is_instance_valid(pilot._intent.target) else 0
		if int(actual.target_id) != target_id or pilot._intent.move_goal.distance_to(actual.move_goal) > 0.005:
			failures.append("target/intent differs at tick %s" % tick)
		var label := "%d/%d/%s tick%d" % [personality, style, initial, tick]
		comparisons += 1
		if String(actual.state) != pilot.state_machine.current_name():
			failures.append(label + " state %s != %s" % [actual.state, pilot.state_machine.current_name()])
		elif expected.aim_direction.distance_to(native_command.aim_direction) > 0.0002:
			failures.append(label + " aim %s != %s" % [expected.aim_direction, native_command.aim_direction])
		elif expected.thrusting != native_command.thrusting or expected.fire_slots != native_command.fire_slots or expected.fire_held != native_command.fire_held:
			failures.append(label + " command differs script=%s/%s/%s native=%s/%s/%s" % [expected.thrusting, expected.fire_slots, expected.fire_held, native_command.thrusting, native_command.fire_slots, native_command.fire_held])
		elif int(actual.rng_state) != int(script_rng.state):
			failures.append(label + " random stream differs")
		elif int(actual.primary_slot) != pilot._weapon_policy.primary_slot or absf(float(actual.desired_range) - pilot._weapon_policy.desired_range) > 0.001:
			failures.append(label + " weapon selection differs")
		if not failures.is_empty():
			print("script intent=%s v=%s heading=%s native=%s" % [pilot._intent.move_goal, pilot._steering._v_smooth, pilot._steering._heading_target, actual])
			break
	fixture.free()

## ABI 拒绝非法输入时不推进时钟/随机流；释放后的目标不能遗留可解引用指针。
func _check_boundaries() -> void:
	var native: RefCounted = ClassDB.instantiate(&"NpcController")
	var profile := NpcProfile.new()
	var rng := RandomNumberGenerator.new()
	for args in [[null, rng, "Idle"], [Resource.new(), rng, "Idle"], [profile, null, "Idle"], [profile, rng, "Unknown"]]:
		if bool(native.callv("setup", args)):
			failures.append("invalid setup accepted")
	profile.engage_radius = NAN
	if bool(native.call("setup", profile, rng, "Idle")):
		failures.append("non-finite profile accepted at setup")
	profile.engage_radius = 900.0
	profile.set("personality", 1 << 60)
	if bool(native.call("setup", profile, rng, "Idle")):
		failures.append("out-of-range enum accepted at setup")
	profile.personality = NpcProfile.Personality.NORMAL
	if not bool(native.call("setup", profile, rng, "Idle")):
		failures.append("valid setup rejected")
	var fixture := Fixture.new()
	root.add_child(fixture)
	var ship := _ship(fixture, 0, Vector2.ZERO)
	var pilot := PILOT.new()
	pilot.decision_backend = "script"
	pilot.profile = profile
	ship.add_child(pilot)
	var command := ShipCommand.new()
	var before: Dictionary = native.call("inspect")
	for delta in [-1.0, NAN, INF]:
		if bool(native.call("poll", ship, pilot, command, delta, false)):
			failures.append("invalid delta accepted")
	if bool(native.call("poll", null, pilot, command, 0.01, false)):
		failures.append("null ship accepted")
	if bool(native.call("poll", ship, pilot, Resource.new(), 0.01, false)):
		failures.append("wrong command type accepted")
	command.fire_slots.clear()
	if bool(native.call("poll", ship, pilot, command, 0.01, false)):
		failures.append("wrong command length accepted")
	command.fire_slots.assign([false, false, false, false])
	ship.velocity = Vector2(NAN, 0)
	if bool(native.call("poll", ship, pilot, command, 0.01, false)):
		failures.append("non-finite ship velocity accepted")
	ship.velocity = Vector2.ZERO
	profile.max_speed = INF
	if bool(native.call("poll", ship, pilot, command, 0.01, false)):
		failures.append("runtime invalid profile accepted")
	profile.max_speed = 350.0
	var after: Dictionary = native.call("inspect")
	if before.rng_state != after.rng_state or before.cooldown != after.cooldown or before.full_poll_count != after.full_poll_count:
		failures.append("rejected input advanced decision state")
	if not bool(native.call("poll", ship, pilot, command, 0.01, false)):
		failures.append("valid poll rejected before transition check")
	native.call("transition", "Attack")
	var transitioned: Variant = native.call("transition", "Unknown")
	if typeof(transitioned) != TYPE_BOOL or bool(transitioned) or native.call("inspect")["state"] != "Attack":
		failures.append("invalid transition accepted or altered state")
	fixture.free()

## GDScript 调用临时 Variant 可能持有 RefCounted 至函数返回；跨函数边界再检查释放。
func _make_lifetime_owner() -> Array:
	var controller: RefCounted = ClassDB.instantiate(&"NpcController")
	var rng := RandomNumberGenerator.new()
	controller.call("setup", NpcProfile.new(), rng, "Idle")
	return [controller, weakref(rng)]

func _weak_alive(reference: WeakRef) -> bool:
	return reference.get_ref() != null

func _check_native_lifecycle() -> void:
	var owner := _make_lifetime_owner()
	var weak_rng: WeakRef = owner[1]
	if not _weak_alive(weak_rng):
		failures.append("controller did not retain random stream")
	owner.clear()
	if _weak_alive(weak_rng):
		failures.append("controller retained random stream after destruction")
	var fixture := Fixture.new()
	root.add_child(fixture)
	var ship := _ship(fixture, 0, Vector2.ZERO)
	var pilot := PILOT.new()
	pilot.decision_backend = "native"
	ship.add_child(pilot)
	var weak_controller: WeakRef = weakref(pilot._native_controller)
	ship.free()
	if weak_controller.get_ref() != null:
		failures.append("pilot retained controller after ship destruction")
	fixture.free()

## 让名册只登记远敌，全局 combatant 组仍有近敌，从真实目标选择识别错误回退。
func _check_roster_lookup() -> void:
	for variant in 3:
		var ground := GroupGround.new()
		ground.combat_roster = ROSTER.new()
		root.add_child(ground)
		var owner: Node2D = ground
		if variant == 1:
			var empty_inner := Fixture.new()
			empty_inner.combat_roster = null
			ground.add_child(empty_inner)
			owner = empty_inner
		elif variant == 2:
			owner = Node2D.new()
			root.add_child(owner)
		var ship := _ship(owner, 0, Vector2.ZERO)
		var far_enemy := _ship(ground, 1, Vector2(500, 0))
		var near_enemy := _ship(ground, 1, Vector2(100, 0))
		ground.combat_roster.unregister(near_enemy)
		ground.combat_roster.register(ship)
		ground.combat_roster.register(far_enemy)
		var pilot := PILOT.new()
		pilot.decision_backend = "script"
		pilot.profile = NpcProfile.new()
		ship.add_child(pilot)
		var native: RefCounted = ClassDB.instantiate(&"NpcController")
		var rng := RandomNumberGenerator.new()
		native.call("setup", pilot.profile, rng, "Idle")
		pilot._poll_script(ship, 0.01)
		var result := ShipCommand.new()
		if not bool(native.call("poll", ship, pilot, result, 0.01, false)):
			failures.append("roster lookup poll failed")
		var actual: Dictionary = native.call("inspect")
		if pilot.perception.primary_target != far_enemy or int(actual.primary_target_id) != far_enemy.get_instance_id():
			failures.append("roster lookup differs in tree variant %s" % variant)
		if variant == 2:
			owner.free()
		ground.free()
