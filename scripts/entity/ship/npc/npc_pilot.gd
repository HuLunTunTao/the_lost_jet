class_name NpcPilot
extends Pilot

const _Probe := preload("res://scripts/debug/perf_probe.gd")

## 战斗 NPC 驾驶员：组装感知、状态机、武器策略与转向，每帧写入 ShipCommand。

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


func _ready() -> void:
	if profile == null:
		profile = NpcProfile.new()
	_rng = RandomNumberGenerator.new()
	_rng.randomize()
	perception = NpcPerception.new()
	perception.setup(profile.decision_hz, _rng)
	_weapon_policy = NpcWeaponPolicy.new()
	_steering = NpcSteering.new()
	_build_state_machine()


func set_formation(new_formation, slot: int) -> void:
	formation = new_formation
	formation_slot = slot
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


## 保护对象死后 queue_free，必须清掉，否则下一帧会把已释放 Object 传给类型形参。
func live_guard_target() -> Node2D:
	if not is_instance_valid(guard_target):
		guard_target = null
		return null
	if guard_target is Ship and (guard_target as Ship).is_dead:
		guard_target = null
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
	if not (ship is Ship):
		return command
	var started := _Probe.begin()
	var s: Ship = ship
	var delta := get_process_delta_time()
	if not _home_set:
		home_position = s.global_position
		_home_set = true
		state_machine.start(self, s)
	low_fuel = s.fuel_amount_max > 0.0 and (s.fuel_amount / s.fuel_amount_max) < profile.low_fuel_ratio
	perception.update(s, profile, live_guard_target(), home_position, delta)
	state_machine.tick(self, s, delta)

	var intent := NpcIntent.new()
	var current := state_machine.current
	var target := NpcPerception.live_combatant(current.pick_target(self, s) if current else null)
	intent.target = target
	var use_bold := (
		profile.attack_style == NpcProfile.AttackStyle.BOLD
		and current != null
		and current.name == "Attack"
	)
	_weapon_policy.evaluate(s, profile, target, use_bold, delta)
	intent.desired_range = _weapon_policy.desired_range
	if current:
		current.fill_intent(self, s, intent)
	else:
		intent.move_goal = s.global_position

	_steering.compute(s, profile, intent, _weapon_policy, delta, _rng)
	command.aim_direction = _steering.aim_direction
	if command.aim_direction.length_squared() < 0.0001:
		command.aim_direction = s.facing_direction()
	else:
		command.aim_direction = command.aim_direction.normalized()
	command.thrusting = _steering.thrusting and intent.allow_thrust
	if low_fuel and intent.mode != NpcIntent.Mode.FLEE:
		command.thrusting = false
	for i in 4:
		command.fire_slots[i] = intent.allow_fire and i < _weapon_policy.fire_slots.size() and _weapon_policy.fire_slots[i]
		command.fire_held[i] = intent.allow_fire and i < _weapon_policy.fire_held.size() and _weapon_policy.fire_held[i]
	_Probe.end(&"NpcPilot.poll_command", started)
	return command
