class_name NpcGuardState
extends NpcState


func tick(pilot, ship: Ship, _delta: float) -> String:
	if NpcProfile.should_enter_flee(pilot.profile.hp_ratio_of(ship), pilot.profile.flee_hp_ratio):
		return "Flee"
	if not _protectee_alive(pilot):
		if pilot.perception.has_engageable_enemy(ship, pilot.profile):
			return "Attack"
		return "Idle"
	return ""


func pick_target(pilot, ship: Ship) -> Ship:
	return super.pick_target(pilot, ship)


func fill_intent(pilot, ship: Ship, intent: NpcIntent) -> void:
	intent.mode = NpcIntent.Mode.GUARD
	intent.allow_fire = intent.target_ship != null
	intent.allow_thrust = not pilot.low_fuel
	var group = _live_escort(pilot)
	if group != null:
		intent.move_goal = group.slot_position(pilot.escort_slot)
		intent.feedforward_velocity = group.protectee_velocity
		return
	var protectee: Node2D = pilot.live_guard_target()
	if protectee == null:
		intent.move_goal = ship.global_position
		intent.allow_thrust = false
		return
	var threat: Ship = NpcPerception.live_ship(intent.target_ship)
	intent.target_ship = threat
	if threat != null:
		var away: Vector2 = threat.global_position - protectee.global_position
		if away.length_squared() < 0.0001:
			away = Vector2.RIGHT
		intent.move_goal = protectee.global_position + away.normalized() * pilot.profile.guard_offset
	else:
		intent.move_goal = protectee.global_position


func _live_escort(pilot):
	var group = pilot.escort
	if not is_instance_valid(group):
		pilot.escort = null
		return null
	return group


func _protectee_alive(pilot) -> bool:
	return pilot.live_guard_target() != null
