class_name NpcTravelState
extends NpcState

## 编队巡航：追虚拟锚点槽位；途中不接战。视线被挡时走局部寻路拐点。

const SLOT_ARRIVE := 56.0


func tick(pilot, ship: Ship, _delta: float) -> String:
	if NpcProfile.should_enter_flee(pilot.profile.hp_ratio_of(ship), pilot.profile.flee_hp_ratio):
		if pilot.perception.nearest_enemy_distance < INF:
			return "Flee"
	var formation = _live_formation(pilot)
	if formation == null:
		return "Idle"
	if formation.is_arrived() and ship.global_position.distance_to(formation.slot_position(pilot.formation_slot)) <= SLOT_ARRIVE:
		return "Idle"
	return ""


func pick_target(_pilot, _ship: Ship) -> Combatant:
	return null


func fill_intent(pilot, ship: Ship, intent: NpcIntent) -> void:
	intent.mode = NpcIntent.Mode.TRAVEL
	intent.allow_fire = false
	intent.allow_thrust = not pilot.low_fuel
	var formation = _live_formation(pilot)
	if formation == null:
		intent.move_goal = ship.global_position
		return
	var slot: Vector2 = formation.slot_position(pilot.formation_slot)
	intent.feedforward_velocity = formation.anchor_velocity
	intent.nav_grid = formation.nav_grid
	var grid = formation.nav_grid
	if grid != null and grid.has_method("has_line_of_sight") and not grid.has_line_of_sight(ship.global_position, slot):
		var local_path: PackedVector2Array = grid.find_path(ship.global_position, slot, false)
		if local_path.size() >= 2:
			slot = local_path[1]
	# 速度匹配已由 steering 用 feedforward 处理，这里只给很小的位置前置量。
	intent.move_goal = slot + formation.anchor_velocity * 0.12


func _live_formation(pilot):
	var formation = pilot.formation
	if not is_instance_valid(formation):
		pilot.formation = null
		return null
	return formation
