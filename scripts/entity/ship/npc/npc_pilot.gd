class_name NpcPilot
extends Pilot

const _Probe := preload("res://scripts/debug/perf_probe.gd")
const _Rng := preload("res://scripts/debug/sim_rng.gd")

## 战斗 NPC 驾驶员：组装感知、状态机、武器策略与转向，每帧写入 ShipCommand。
## 受击只触发一次立即决策（最短间隔 0.1s），避免激光每帧结算把完整轮询打满。

const HIT_REACT_MIN_INTERVAL := 0.1

@export var profile: NpcProfile

var home_position: Vector2 = Vector2.ZERO
var guard_target: Node2D
var formation
var formation_slot: int = 0
var escort
var escort_slot: int = 0
var low_fuel: bool = false
var perception: NpcPerception
var state_machine: NpcStateMachine

var _weapon_policy: NpcWeaponPolicy
var _steering: NpcSteering
var _rng: RandomNumberGenerator
var _home_set: bool = false
var _intent: NpcIntent
var _poll_cooldown: float = 0.0
var _last_use_bold: bool = false
var _hit_react_left: float = 0.0
var full_poll_count: int = 0
## 后端由环境或测试指定；auto 在已验收的 macOS arm64 使用原生，其他平台保留脚本。
var decision_backend: String = "auto"
var _native_controller: RefCounted
## 运行失败后隔离此驾驶员，避免脚本重试消耗第二次随机流。
var _native_quarantined: bool = false
var native_last_error: String = ""
var native_failure_count: int = 0
static var native_created: int = 0
static var script_created: int = 0
static var native_errors: int = 0

func _init() -> void:
	var requested := OS.get_environment("COMBAT_NPC_BACKEND")
	if not requested.is_empty():
		decision_backend = requested

static func native_auto_supported() -> bool:
	return OS.get_name() == "macOS" and OS.has_feature("arm64")

func active_decision_backend() -> String:
	if _native_quarantined:
		return "disabled"
	return "native" if _native_controller != null else "script"

func native_inspect() -> Dictionary:
	return _native_controller.call("inspect") if _native_controller != null else {}



func _ready() -> void:
	if profile == null:
		profile = NpcProfile.new()
	_rng = _Rng.stream("npc_phase:%s" % str(get_parent().name if get_parent() else name))
	if decision_backend == "native" or (decision_backend == "auto" and native_auto_supported() and ClassDB.class_exists(&"NpcController")):
		if not ClassDB.class_exists(&"NpcController"):
			_native_failure("NpcController unavailable; rebuild extension")
			return
		_native_controller = ClassDB.instantiate(&"NpcController") as RefCounted
		var initial := "Travel" if formation != null else "Guard" if escort != null or profile.duty == NpcProfile.Duty.GUARD else "Idle"
		if not bool(_native_controller.call("setup", profile, _rng, initial)):
			_native_failure("NpcController setup failed: " + String(_native_controller.call("get_last_error")))
			return
		native_created += 1
		_connect_host_hit()
		return
	script_created += 1
	perception = NpcPerception.new()
	perception.setup(profile.decision_hz, _rng)
	_weapon_policy = NpcWeaponPolicy.new()
	_steering = NpcSteering.new()
	_intent = NpcIntent.new()
	_poll_cooldown = _rng.randf() * _poll_interval()
	_build_state_machine()
	_connect_host_hit()


func set_formation(new_formation, slot: int) -> void:
	formation = new_formation
	formation_slot = slot
	if _native_controller != null:
		_native_controller.call("transition", "Travel")
		return
	if state_machine == null or not _home_set:
		return
	var ship := get_parent()
	if ship is Ship:
		state_machine.transition_to("Travel", self, ship)


func set_escort(new_escort, slot: int) -> void:
	escort = new_escort
	escort_slot = slot
	if is_instance_valid(new_escort):
		var protectee = new_escort.get("protectee")
		if protectee != null:
			set_guard_target(protectee)
	if _native_controller != null:
		_native_controller.call("transition", "Guard")
		return
	if state_machine == null or not _home_set:
		return
	var ship := get_parent()
	if ship is Ship:
		state_machine.transition_to("Guard", self, ship)


func set_guard_target(node) -> void:
	if not is_instance_valid(node):
		guard_target = null
		return
	guard_target = node as Node2D


func current_mode_name() -> String:
	if _native_controller != null:
		return NpcIntent.Mode.keys()[int(native_inspect()["mode"])]
	if _intent == null:
		return "IDLE"
	return NpcIntent.Mode.keys()[int(_intent.mode)]


## 保护对象死后 queue_free，必须清掉，否则下一帧会把已释放 Object 传给类型形参。
func live_guard_target() -> Node2D:
	if not is_instance_valid(guard_target):
		guard_target = null
		return null
	if guard_target is Ship and (guard_target as Ship).is_dead:
		guard_target = null
		return null
	# 太空站/建筑被毁后仍留在场景里；保留引用以便恢复后继续守卫，但暂停围绕残骸机动。
	if guard_target is Combatant and (guard_target as Combatant).is_combat_dead():
		return null
	return guard_target


func _build_state_machine() -> void:
	state_machine = NpcStateMachine.new()
	state_machine.name = "StateMachine"
	var idle := NpcIdleState.new()
	idle.name = "Idle"
	var attack := NpcAttackState.new()
	attack.name = "Attack"
	var flee := NpcFleeState.new()
	flee.name = "Flee"
	var guard := NpcGuardState.new()
	guard.name = "Guard"
	var ret := NpcReturnState.new()
	ret.name = "Return"
	var travel_script: GDScript = preload("res://scripts/entity/ship/npc/npc_travel_state.gd")
	var travel: NpcState = travel_script.new() as NpcState
	travel.name = "Travel"
	state_machine.add_child(idle)
	state_machine.add_child(attack)
	state_machine.add_child(flee)
	state_machine.add_child(guard)
	state_machine.add_child(ret)
	state_machine.add_child(travel)
	add_child(state_machine)
	var initial := "Idle"
	if profile.duty == NpcProfile.Duty.GUARD:
		initial = "Guard"
	if escort != null:
		initial = "Guard"
	if formation != null:
		initial = "Travel"
	state_machine.setup(initial)


func poll_command(ship: Node2D) -> ShipCommand:
	if _native_quarantined:
		return _neutral_command()
	if _native_controller != null:
		var started := _Probe.begin()
		if not bool(_native_controller.call("poll", ship, self, command, get_process_delta_time(), Weapon.block_laser_and_melee)):
			_native_failure("NpcController poll failed: " + String(_native_controller.call("get_last_error")))
		_Probe.end(&"NpcPilot.poll_command", started)
		return command
	return _poll_script(ship, get_process_delta_time())

## 同输入差分入口，保持原决策时钟；正式调用仍使用 get_process_delta_time。
func _poll_script(ship: Node2D, delta: float) -> ShipCommand:
	if not (ship is Ship):
		return command
	var started := _Probe.begin()
	var s: Ship = ship
	_hit_react_left = maxf(0.0, _hit_react_left - delta)
	if not _home_set:
		home_position = s.global_position
		_home_set = true
		state_machine.start(self, s)
		_poll_cooldown = 0.0
	low_fuel = not s.infinite_fuel and s.fuel_amount_max > 0.0 and (s.fuel_amount / s.fuel_amount_max) < profile.low_fuel_ratio
	_poll_cooldown -= delta
	if _home_set and not _needs_full_poll(s) and _poll_cooldown > 0.0:
		if _needs_fire_update(s):
			_apply_fire_update(s, delta)
		# 感知/状态机仍按 decision_hz 节拍；冷却期只做瞄准插值，不做 nav/速度场。
		_apply_steering(s, delta, false)
		_Probe.end(&"NpcPilot.poll_command", started)
		return command
	_poll_cooldown = _poll_interval()
	full_poll_count += 1
	perception.update(s, profile, live_guard_target(), home_position, delta)
	var state_started := _Probe.begin()
	state_machine.tick(self, s, delta)
	_Probe.end(&"NpcPilot.state_machine", state_started)

	if _intent == null:
		_intent = NpcIntent.new()
	_intent.reset()
	var current := state_machine.current
	var target := NpcPerception.live_combatant(current.pick_target(self, s) if current else null)
	_intent.target = target
	var use_bold := (
		profile.attack_style == NpcProfile.AttackStyle.BOLD
		and current != null
		and current.name == "Attack"
	)
	_last_use_bold = use_bold
	var weapon_started := _Probe.begin()
	_weapon_policy.evaluate_slots(s, profile, target, use_bold)
	_weapon_policy.evaluate_fire(s, profile, target, use_bold, delta)
	_Probe.end(&"NpcPilot.weapon_policy", weapon_started)
	_intent.desired_range = _weapon_policy.desired_range
	if current:
		current.fill_intent(self, s, _intent)
	else:
		_intent.move_goal = s.global_position

	_apply_steering(s, delta)
	for i in 4:
		command.fire_slots[i] = _intent.allow_fire and i < _weapon_policy.fire_slots.size() and _weapon_policy.fire_slots[i]
		command.fire_held[i] = _intent.allow_fire and i < _weapon_policy.fire_held.size() and _weapon_policy.fire_held[i]
	_Probe.end(&"NpcPilot.poll_command", started)
	return command


func _poll_interval() -> float:
	if profile:
		return 1.0 / maxf(profile.decision_hz, 0.5)
	return 1.0 / 6.0


func _connect_host_hit() -> void:
	var host := get_parent()
	if not (host is Ship):
		return
	var ship := host as Ship
	if not ship.took_hit.is_connected(_on_host_hit):
		ship.took_hit.connect(_on_host_hit)


func _on_host_hit() -> void:
	if _native_controller != null:
		_native_controller.call("notify_hit")
		return
	if _hit_react_left > 0.0:
		return
	_poll_cooldown = 0.0
	_hit_react_left = HIT_REACT_MIN_INTERVAL


func _needs_full_poll(_ship: Ship) -> bool:
	return perception == null


func _needs_fire_update(ship: Ship) -> bool:
	if _is_firing():
		return true
	var target = _live_fire_target()
	if target == null or profile == null:
		return false
	var engage := profile.effective_engage_radius()
	return ship.global_position.distance_squared_to(target.global_position) <= engage * engage


func _live_fire_target():
	if _intent != null:
		var from_intent = NpcPerception.live_combatant(_intent.target)
		if from_intent != null:
			return from_intent
	if perception == null:
		return null
	return NpcPerception.live_combatant(perception.primary_target)


func _apply_steering(s: Ship, delta: float, full: bool = true) -> void:
	if _intent == null:
		return
	var steer_started := _Probe.begin()
	if full:
		_steering.compute(s, profile, _intent, _weapon_policy, delta, _rng)
	else:
		_steering.tick(s, profile, _intent, _weapon_policy, delta, _rng)
	_Probe.end(&"NpcPilot.steering", steer_started)
	command.aim_direction = _steering.aim_direction
	if command.aim_direction.length_squared() < 0.0001:
		command.aim_direction = s.facing_direction()
	else:
		command.aim_direction = command.aim_direction.normalized()
	command.thrusting = _steering.thrusting and _intent.allow_thrust
	if low_fuel and _intent.mode != NpcIntent.Mode.FLEE:
		command.thrusting = false


func _apply_fire_update(ship: Ship, delta: float) -> void:
	var target = _live_fire_target()
	var weapon_started := _Probe.begin()
	_weapon_policy.evaluate_fire(ship, profile, target, _last_use_bold, delta)
	_Probe.end(&"NpcPilot.weapon_policy", weapon_started)
	var allow := _intent != null and _intent.allow_fire
	for i in 4:
		command.fire_slots[i] = allow and i < _weapon_policy.fire_slots.size() and _weapon_policy.fire_slots[i]
		command.fire_held[i] = allow and i < _weapon_policy.fire_held.size() and _weapon_policy.fire_held[i]


func _is_firing() -> bool:
	for i in mini(4, command.fire_slots.size()):
		if command.fire_slots[i]:
			return true
		if i < command.fire_held.size() and command.fire_held[i]:
			return true
	return false


func _neutral_command() -> ShipCommand:
	if command == null:
		command = ShipCommand.new()
	if not command.aim_direction.is_finite() or command.aim_direction.length_squared() < 0.0001:
		command.aim_direction = Vector2.RIGHT
	command.thrusting = false
	command.fire_slots.resize(4)
	command.fire_slots.fill(false)
	command.fire_held.resize(4)
	command.fire_held.fill(false)
	return command


func _native_failure(message: String) -> void:
	if _native_quarantined:
		return
	_native_quarantined = true
	native_last_error = message
	native_failure_count += 1
	native_errors += 1
	_neutral_command()
	if decision_backend == "native":
		push_error("NpcPilot native: " + message)
		get_tree().quit(2)
	else:
		# auto 不终止整局；状态无法无损交接给脚本，故只隔离故障实例。
		push_warning("NpcPilot native disabled: " + message)

func _exit_tree() -> void:
	# RefCounted 不持有节点；场景退出时先释放驾驶员状态与物理查询资源。
	_native_controller = null
