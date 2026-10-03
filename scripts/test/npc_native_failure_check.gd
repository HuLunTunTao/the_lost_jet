extends "res://scripts/test/automated_check_tree.gd"

## 故障注入验证入口拒绝、晚期输出拒绝和 auto 隔离；强制模式由独立子进程验证退出码。
const SHIP := preload("res://scene/entity/ship/ship.tscn")
var failures: PackedStringArray = []
var checks: int = 0

class Fixture extends Ground:
	func _ready() -> void:
		add_to_group(&"ground")
		set_process(false)

class AutoPilot extends NpcPilot:
	var script_polls: int = 0
	var force_native_auto: bool = false
	func _ready() -> void:
		if not force_native_auto:
			super._ready()
			return
		# 不支持原生 auto 的平台显式建立原生夹具；运行和失败仍用 auto 策略。
		decision_backend = "native"
		super._ready()
		decision_backend = "auto"
	func _native_failure(message: String) -> void:
		# setup 在 _ready 返回前失败时也按 auto 隔离，不走严格退出。
		if force_native_auto:
			decision_backend = "auto"
		super._native_failure(message)
	func _poll_script(ship: Node2D, delta: float) -> ShipCommand:
		script_polls += 1
		return super._poll_script(ship, delta)

class CallbackGroup extends Node2D:
	var output: ShipCommand
	var protectee: Node2D
	var protectee_velocity := Vector2.ZERO
	var ring_radius_px := 90.0
	var contour_inflate := 50.0
	func slot_position(_slot: int) -> Vector2:
		output.fire_slots.clear()
		return Vector2(90, 0)
	func protectee_position() -> Vector2:
		return Vector2.ZERO

class CountPool extends ProjectilePool:
	var script_builds: int = 0
	func build_script_draw_data(count: int, xf: Transform2D, capacity: int) -> Dictionary:
		script_builds += 1
		return super.build_script_draw_data(count, xf, capacity)

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	if not ClassDB.class_exists(&"NpcController") or not ClassDB.class_exists(&"ProjectileDrawBuilder"):
		printerr("native failure check requires compiled extension")
		quit(2)
		return
	if OS.get_environment("NPC_REQUIRE_SANITIZERS") == "1":
		var probe: RefCounted = ClassDB.instantiate(&"NpcController")
		if probe.call("inspect").get("sanitizers", "none") != "address,undefined":
			printerr("native failure check requires instrumented extension")
			quit(2)
			return
	var args := OS.get_cmdline_user_args()
	if "--forced-npc" in args:
		_check_auto_npc("native")
		return # 必须由严格后端以 2 退出，不能再调用 finish_check(0) 覆盖结果。
	if "--forced-draw" in args:
		_check_auto_draw("native")
		return
	_check_late_output()
	if not "--late-only" in args:
		_check_preflight()
		_check_platform_auto()
		_check_auto_npc("auto")
		_check_auto_npc("auto", true)
		_check_auto_setup()
		_check_auto_draw("auto")
	if failures.is_empty():
		print("npc_native_failure_check: OK checks=%d" % checks)
		finish_check(0)
	else:
		for failure in failures:
			printerr(failure)
		finish_check(1)

func _ship(parent: Node) -> Ship:
	var ship := SHIP.instantiate() as Ship
	ship.use_player_pilot = false
	ship.npc_profile = null
	parent.add_child(ship)
	ship.process_mode = Node.PROCESS_MODE_DISABLED
	return ship

func _pilot(ship: Ship, backend: String) -> AutoPilot:
	var pilot := AutoPilot.new()
	pilot.decision_backend = backend
	pilot.force_native_auto = backend == "auto" and not NpcPilot.native_auto_supported()
	pilot.profile = NpcProfile.new()
	ship.add_child(pilot)
	return pilot

func _snapshot(command: ShipCommand) -> Dictionary:
	return {"aim": command.aim_direction, "thrust": command.thrusting,
		"fire": command.fire_slots.duplicate(), "held": command.fire_held.duplicate()}

func _check_preflight() -> void:
	var fixture := Fixture.new()
	root.add_child(fixture)
	var ship := _ship(fixture)
	var pilot := _pilot(ship, "script")
	var native: RefCounted = ClassDB.instantiate(&"NpcController")
	var rng := RandomNumberGenerator.new()
	rng.seed = 92612
	native.call("setup", pilot.profile, rng, "Idle")
	var command := ShipCommand.new()
	command.aim_direction = Vector2.UP
	command.thrusting = true
	command.fire_slots.fill(true)
	command.fire_held.fill(true)
	for fault in ["profile", "slots", "held", "delta", "home"]:
		if fault == "home":
			# 只有首个合法 poll 建立 home 后，才使用配置中的 home_position。
			native.call("poll", ship, pilot, command, 0.01, false)
			pilot.home_position = Vector2(NAN, 0)
		if fault == "profile":
			pilot.profile.max_speed = INF
		elif fault == "slots":
			command.fire_slots.clear()
		elif fault == "held":
			command.fire_held.clear()
		var state_before: Dictionary = native.call("inspect")
		var command_before := _snapshot(command)
		if bool(native.call("poll", ship, pilot, command, NAN if fault == "delta" else 0.01, false)):
			failures.append("accepted preflight fault " + fault)
		if native.call("inspect") != state_before or _snapshot(command) != command_before:
			failures.append("preflight fault altered state/output " + fault)
		if native.call("get_last_error") != "invalid_input":
			failures.append("preflight fault misclassified " + fault)
		checks += 1
		pilot.profile.max_speed = 350.0
		command.fire_slots.resize(4)
		command.fire_held.resize(4)
		pilot.home_position = Vector2.ZERO
	fixture.free()

func _check_late_output() -> void:
	var fixture := Fixture.new()
	root.add_child(fixture)
	var ship := _ship(fixture)
	var pilot := _pilot(ship, "script")
	pilot.profile.duty = NpcProfile.Duty.GUARD
	pilot.guard_target = ship
	var output := ShipCommand.new()
	output.aim_direction = Vector2.UP
	output.thrusting = true
	output.fire_held.fill(true)
	var before := _snapshot(output)
	var group := CallbackGroup.new()
	group.output = output
	group.protectee = ship
	fixture.add_child(group)
	pilot.escort = group
	var native: RefCounted = ClassDB.instantiate(&"NpcController")
	var rng := RandomNumberGenerator.new()
	rng.seed = 73419
	native.call("setup", pilot.profile, rng, "Guard")
	var state_before: Dictionary = native.call("inspect")
	if bool(native.call("poll", ship, pilot, output, 0.01, false)):
		failures.append("late output corruption accepted")
	# 回调自身清空 fire 是世界副作用；原生不得额外写入其它字段。
	if output.aim_direction != before.aim or output.thrusting != before.thrust or output.fire_held != before.held:
		failures.append("late rejection left partial native output")
	if not output.fire_slots.is_empty():
		failures.append("late rejection overwrote callback side effect")
	if int(native.call("inspect")["full_poll_count"]) <= int(state_before["full_poll_count"]):
		failures.append("late callback not exercised")
	if native.has_method("get_last_error") and native.call("get_last_error") != "output_changed":
		failures.append("late output error misclassified")
	checks += 1
	fixture.free()

func _check_platform_auto() -> void:
	var fixture := Fixture.new()
	root.add_child(fixture)
	var ship := _ship(fixture)
	var pilot := AutoPilot.new()
	pilot.decision_backend = "auto"
	pilot.profile = NpcProfile.new()
	ship.add_child(pilot)
	var expected := "native" if NpcPilot.native_auto_supported() else "script"
	if pilot.active_decision_backend() != expected:
		failures.append("platform auto selected unexpected NPC backend")
	pilot.poll_command(ship)
	if pilot.native_failure_count != 0 or pilot.script_polls != (1 if expected == "script" else 0):
		failures.append("platform auto did not execute selected backend")
	print("npc_native_failure_check platform_auto=%s injected_auto=native" % expected)
	checks += 1
	fixture.free()

func _check_auto_npc(backend: String, late: bool = false) -> void:
	var fixture := Fixture.new()
	root.add_child(fixture)
	var ship := _ship(fixture)
	var pilot := _pilot(ship, backend)
	if pilot._native_controller == null:
		failures.append("auto/native fixture did not select native")
		fixture.free()
		return
	var before := pilot.native_inspect()
	if late:
		pilot.profile.duty = NpcProfile.Duty.GUARD
		pilot.guard_target = ship
		var group := CallbackGroup.new()
		group.output = pilot.command
		group.protectee = ship
		fixture.add_child(group)
		pilot.escort = group
	else:
		pilot.profile.max_speed = INF
	pilot.command.fire_slots.fill(true)
	pilot.command.fire_held.fill(true)
	pilot.command.thrusting = true
	pilot.poll_command(ship)
	var after_failure := pilot.native_inspect()
	for repeat in 4:
		pilot.poll_command(ship)
	if pilot.active_decision_backend() != "disabled" or pilot.native_failure_count != 1 or pilot.script_polls != 0:
		failures.append("NPC did not quarantine once without script retry")
	if pilot.native_inspect() != after_failure or (not late and after_failure != before):
		failures.append("quarantined NPC advanced native state/RNG")
	if late and int(after_failure["full_poll_count"]) <= int(before["full_poll_count"]):
		failures.append("auto late failure did not exercise callback")
	if pilot.command.thrusting or true in pilot.command.fire_slots or true in pilot.command.fire_held:
		failures.append("quarantined NPC retained active command")
	if pilot.command.fire_slots.size() != 4 or pilot.command.fire_held.size() != 4:
		failures.append("neutral command has invalid length")
	checks += 1
	fixture.free()

func _check_auto_draw(backend: String) -> void:
	var pool := CountPool.new()
	root.add_child(pool)
	pool.process_mode = Node.PROCESS_MODE_DISABLED
	pool.configure_draw_backend(backend)
	pool._array_live = 1
	pool._pos = PackedVector2Array([Vector2(NAN, 0)])
	pool._vel = PackedVector2Array([Vector2.RIGHT])
	pool._color = PackedColorArray([Color.WHITE])
	pool._upload_sprites()
	for repeat in 4:
		pool._upload_sprites()
	if pool.active_draw_backend() != "disabled" or pool.draw_failure_count != 1 or pool.script_builds != 0:
		failures.append("draw did not quarantine once without script retry")
	if pool._multimesh.visible_instance_count != 0 or pool._array_live != 1 or not is_nan(pool._pos[0].x):
		failures.append("draw failure submitted instances or altered simulation")
	checks += 1
	pool.free()

func _check_auto_setup() -> void:
	var fixture := Fixture.new()
	root.add_child(fixture)
	var ship := _ship(fixture)
	var pilot := AutoPilot.new()
	pilot.decision_backend = "auto"
	pilot.force_native_auto = not NpcPilot.native_auto_supported()
	pilot.profile = NpcProfile.new()
	pilot.profile.max_speed = INF
	ship.add_child(pilot)
	var before := pilot.native_inspect()
	pilot.poll_command(ship)
	if pilot.active_decision_backend() != "disabled" or pilot.native_failure_count != 1 or pilot.script_polls != 0:
		failures.append("invalid setup fell through to script")
	if pilot.native_inspect() != before or int(before.get("rng_state", -1)) != 0:
		failures.append("invalid setup retained/advanced RNG")
	checks += 1
	fixture.free()
