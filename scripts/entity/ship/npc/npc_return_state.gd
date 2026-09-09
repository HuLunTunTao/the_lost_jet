class_name NpcReturnState
extends NpcState

const ARRIVE_RADIUS := 48.0


func tick(pilot, ship: Ship, _delta: float) -> String:
	if NpcProfile.should_enter_flee(pilot.profile.hp_ratio_of(ship), pilot.profile.flee_hp_ratio):
		return "Flee"
	if ship.global_position.distance_to(pilot.home_position) <= ARRIVE_RADIUS:
		return "Idle"
	return ""


func fill_intent(pilot, ship: Ship, intent: NpcIntent) -> void:
	intent.mode = NpcIntent.Mode.RETURN
	intent.nav_grid = NpcNavGrid.find_for_ship(ship)
	intent.move_goal = pilot.home_position
	intent.allow_fire = intent.target != null
	intent.allow_thrust = not pilot.low_fuel
