class_name NpcFleeState
extends NpcState

var _safe_elapsed: float = 0.0


func enter(_pilot, _ship: Ship) -> void:
	_safe_elapsed = 0.0


func tick(pilot, ship: Ship, delta: float) -> String:
	var hp_ratio: float = pilot.profile.hp_ratio_of(ship)
	var safe_radius := maxf(pilot.profile.effective_engage_radius() * 0.75, 200.0)
	if pilot.perception.nearest_enemy_distance > safe_radius:
		_safe_elapsed += delta
	else:
		_safe_elapsed = 0.0
	if NpcProfile.should_exit_flee(hp_ratio, pilot.profile.flee_exit_hp_ratio, pilot.profile.flee_safe_seconds, _safe_elapsed):
		if hp_ratio < pilot.profile.flee_hp_ratio:
			return "Idle"
		var prev: String = str(pilot.state_machine.previous_state_name)
		if prev == "Flee" or prev == "":
			return "Idle"
		return prev
	return ""


func fill_intent(pilot, ship: Ship, intent: NpcIntent) -> void:
	intent.mode = NpcIntent.Mode.FLEE
	intent.allow_fire = true
	intent.allow_thrust = true
	var dir: Vector2 = pilot.perception.flee_direction
	if dir.length_squared() < 0.0001:
		dir = -ship.facing_direction()
	var goal := ship.global_position + dir.normalized() * 420.0
	intent.nav_grid = NpcNavGrid.find_for_ship(ship)
	var grid = intent.nav_grid
	if grid != null and grid.has_method(&"find_path"):
		if grid.has_method(&"has_line_of_sight") and not grid.has_line_of_sight(ship.global_position, goal):
			var path: PackedVector2Array = grid.find_path(ship.global_position, goal, false)
			if path.size() >= 2:
				goal = path[1]
	intent.move_goal = goal
