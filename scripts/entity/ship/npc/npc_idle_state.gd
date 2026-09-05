class_name NpcIdleState
extends NpcState


func tick(pilot, ship: Ship, _delta: float) -> String:
	if is_instance_valid(pilot.escort) and _protectee_alive(pilot):
		return "Guard"
	if _protectee_alive(pilot) and pilot.profile.duty == NpcProfile.Duty.GUARD:
		return "Guard"
	if NpcProfile.should_enter_flee(pilot.profile.hp_ratio_of(ship), pilot.profile.flee_hp_ratio):
		if pilot.perception.nearest_enemy_distance < INF:
			return "Flee"
	if _has_active_formation(pilot):
		return "Travel"
	if pilot.perception.has_engageable_enemy(ship, pilot.profile):
		return "Attack"
	return ""


func pick_target(_pilot, _ship: Ship) -> Combatant:
	return null


func fill_intent(_pilot, ship: Ship, intent: NpcIntent) -> void:
	intent.mode = NpcIntent.Mode.IDLE
	intent.move_goal = ship.global_position
	intent.allow_fire = false
	intent.allow_thrust = false


func _protectee_alive(pilot) -> bool:
	return pilot.live_guard_target() != null


func _has_active_formation(pilot) -> bool:
	var formation = pilot.formation
	if not is_instance_valid(formation):
		return false
	return not formation.is_arrived()
