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
	# 先把黑幕交到屏幕上，新局的商品、市场和配装构建才不会卡在开始页。
	SceneManager.begin_presented_change()
	var next := UniverseState.create_new()
	var result := SceneManager.change_scene("station_interior") if start_docked else SceneManager.change_world_scene(next.current_well_id,next)
	if result != OK:
		SceneManager.cancel_presented_change()
		push_error("无法打开新游戏场景: %s" % error_string(result))
		return
	if start_docked:
		next.docked_station_id = &"qiming_station"
	else:
		next.docked_station_id = &""
		next.last_well_entry_mode = &"undock"
	state = next
	if start_docked:
		_finish_station_card(next, next.get_station(&"qiming_station"), "停靠")
	else:
		_finish_well_card(next, &"undock")
	get_tree().paused = false


func enter_gravity_well(well_id: StringName, entry_mode: StringName = &"jump_gate") -> bool:
	var s := ensure_state()
	if not s.wells.has(well_id): return false
	SceneManager.begin_presented_change()
	var result := SceneManager.change_world_scene(well_id,s)
	if result != OK:
		SceneManager.cancel_presented_change()
		return false
	s.current_well_id = well_id
	s.docked_station_id = &""
	s.last_well_entry_mode = entry_mode
	_finish_well_card(s, entry_mode)
	get_tree().paused = false
	return true


func dock_station(station_id: StringName) -> bool:
	var s := ensure_state()
	var station := s.station_in(s.current_well_id, station_id)
	if station == null or not station.dockable: return false
	if station.walkable:
		SceneManager.begin_presented_change()
		if SceneManager.change_scene("station_interior") != OK:
			SceneManager.cancel_presented_change()
			return false
	s.docked_station_id = station_id
	if station.walkable:
		_finish_station_card(s, station, "停靠")
		get_tree().paused = false
	return true


func undock_to_well() -> void:
	var s := ensure_state()
	var station := s.docked_station_id
	if enter_gravity_well(s.current_well_id, &"undock"):
		s.last_station_id = station


func emergency_rescue_to_hub() -> int:
	var s := ensure_state()
	SceneManager.begin_presented_change()
	if SceneManager.change_scene("station_interior") != OK:
		SceneManager.cancel_presented_change()
		return 0
	var fee := mini(s.credits, int(floor(float(s.credits) * 0.1)))
	s.ledger.external("player", -fee, "紧急救援")
	var active := s.active_loadout()
	if active != null:
		s.active_ship_hp = active.hp_max
	s.current_well_id = &"qiming_hub"
	s.docked_station_id = &"qiming_station"
	s.push_news("紧急救援", "启明港救援拖船在深空捞回一艘逃生舱", "已自动扣除 10%% 救援拖船费（%d 信用点）。" % fee)
	_finish_station_card(s, s.get_station(&"qiming_station"), "紧急救援")
	get_tree().paused = false
	return fee


func _finish_well_card(universe: UniverseState, entry_mode: StringName) -> void:
	var well := universe.current_well()
	var title := well.display_name if well != null and not well.display_name.is_empty() else String(universe.current_well_id)
	var subtitle := well.subtitle if well != null else ""
	SceneManager.finish_presented_change(_entry_kicker(entry_mode), title, subtitle)


func _finish_station_card(universe: UniverseState, station: WellStationDef, kicker: String) -> void:
	var title := station.display_name if station != null and not station.display_name.is_empty() else "空间站"
	var well := universe.current_well()
	var place := well.display_name if well != null else ""
	var subtitle := "%s · 站内" % place if not place.is_empty() else "站内"
	SceneManager.finish_presented_change(kicker, title, subtitle)


func _entry_kicker(entry_mode: StringName) -> String:
	match entry_mode:
		&"jump_gate":
			return "星门跃迁"
		&"undock":
			return "离港"
		_:
			return "进入"


func _process(delta: float) -> void:
	if state == null or get_tree().paused:
		return
	var scene := get_tree().current_scene
	if scene is GravityWellGround or scene is StationInterior:
		state.advance_economy(delta)
