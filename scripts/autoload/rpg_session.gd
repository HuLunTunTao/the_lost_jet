extends Node

## RPG 跨场景轻量会话协调器：仅持有唯一权威 UniverseState 与空间切换入口。
## 作为独立 Autoload 节点挂载，退出时由 RuntimeCleanup 随场景树确定性释放，避免 static var 泄漏。

var state: UniverseState = null:
	set(value):
		state = value
		if is_instance_valid(_visuals): _visuals.bind(value)
var _visuals: WellVisualService


func visual_service() -> WellVisualService:
	if not _visuals:
		_visuals = WellVisualService.new()
		add_child(_visuals)
	_visuals.bind(state)
	return _visuals


func _exit_tree() -> void:
	reset()


func ensure_state() -> UniverseState:
	if state == null:
		state = UniverseState.create_new()
	return state


func reset() -> void:
	state = null


func start_new_session(start_docked: bool = true) -> void:
	get_tree().paused = false
	state = UniverseState.create_new()
	if start_docked:
		state.current_well_id = &"qiming_hub"
		state.docked_station_id = &"qiming_station"
		SceneManager.change_scene("station_interior")
	else:
		state.current_well_id = &"qiming_hub"
		state.docked_station_id = &""
		state.last_well_entry_mode = &"undock"
		SceneManager.change_scene("gravity_well_ground")


func enter_gravity_well(well_id: StringName, entry_mode: StringName = &"jump_gate") -> bool:
	var s := ensure_state()
	if not s.wells.has(well_id):
		push_error("RpgSession.enter_gravity_well: unknown well_id %s" % String(well_id))
		return false
	get_tree().paused = false
	s.current_well_id = well_id
	s.docked_station_id = &""
	s.last_well_entry_mode = entry_mode
	SceneManager.change_scene("gravity_well_ground")
	return true


func dock_station(station_id: StringName) -> bool:
	var s := ensure_state()
	var station := s.station_in(s.current_well_id, station_id)
	if station == null or not station.dockable:
		return false
	s.docked_station_id = station_id
	if station.walkable:
		get_tree().paused = false
		SceneManager.change_scene("station_interior")
	return true


func undock_to_well() -> void:
	var s := ensure_state()
	get_tree().paused = false
	s.last_station_id = s.docked_station_id
	s.docked_station_id = &""
	s.last_well_entry_mode = &"undock"
	SceneManager.change_scene("gravity_well_ground")


func emergency_rescue_to_hub() -> int:
	var s := ensure_state()
	var fee := mini(s.credits, int(floor(float(s.credits) * 0.1)))
	s.ledger.external("player", -fee, "紧急救援")
	var active := s.active_loadout()
	if active != null:
		s.active_ship_hp = active.hp_max
	s.current_well_id = &"qiming_hub"
	s.docked_station_id = &"qiming_station"
	s.push_news("紧急救援", "启明港救援拖船在深空捞回一艘逃生舱", "已自动扣除 10%% 救援拖船费（%d 信用点）。" % fee)
	get_tree().paused = false
	SceneManager.change_scene("station_interior")
	return fee


func _process(delta: float) -> void:
	if state == null or get_tree().paused:
		return
	var scene := get_tree().current_scene
	if scene is GravityWellGround or scene is StationInterior:
		state.advance_economy(delta)
