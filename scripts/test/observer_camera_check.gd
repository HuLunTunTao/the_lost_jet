extends SceneTree

## Headless：观察 / 跟踪 / 操作三层模式；开场隐藏玩家 HUD；可接管舰和炮塔。

const CAMERA_SCRIPT := preload("res://scripts/test/observer_camera.gd")
const HUD_SCENE := preload("res://scene/ui/hud/player_hud.tscn")
const CENSUS_SCENE := preload("res://scene/ui/hud/combat_census_hud.tscn")
const SHIP_SCENE := preload("res://scene/entity/ship/ship.tscn")
const TURRET_SCENE := preload("res://scene/entity/building/station_turret.tscn")
const AGGRESSIVE: NpcProfile = preload("res://resource/ship/npc/aggressive.tres")
const MODE_OBSERVE := 0
const MODE_FOLLOW := 1
const MODE_CONTROL := 2

var _failures: PackedStringArray = []


func _initialize() -> void:
	var host := Node2D.new()
	host.name = "ObserverHost"
	root.add_child(host)
	var hud := HUD_SCENE.instantiate()
	hud.name = "PlayerHud"
	host.add_child(hud)
	var census := CENSUS_SCENE.instantiate()
	census.name = "CombatCensusHud"
	host.add_child(census)
	var camera = CAMERA_SCRIPT.new()
	camera.name = "ObserverCamera"
	camera.player_hud_path = NodePath("../PlayerHud")
	camera.census_hud_path = NodePath("../CombatCensusHud")
	host.add_child(camera)
	var ship := SHIP_SCENE.instantiate() as Ship
	ship.name = "ObsFighter"
	ship.position = Vector2(80, 0)
	ship.use_player_pilot = false
	ship.npc_profile = AGGRESSIVE
	host.add_child(ship)
	var turret := TURRET_SCENE.instantiate() as StationTurret
	turret.name = "ObsTurret"
	turret.position = Vector2(-80, 0)
	host.add_child(turret)
	process_frame.connect(_after_ready.bind(host, camera, hud, census, ship, turret), CONNECT_ONE_SHOT)


func _after_ready(host: Node2D, camera, hud, census, ship: Ship, turret: StationTurret) -> void:
	_failures.append_array(_check_modes(camera, hud, census, ship, turret))
	camera.free()
	hud.free()
	if is_instance_valid(ship):
		ship.free()
	if is_instance_valid(turret):
		turret.free()
	host.free()
	_finish()


func _check_modes(camera, hud, census, ship: Ship, turret: StationTurret) -> PackedStringArray:
	var failures: PackedStringArray = []
	if not camera.has_method("select_unit") or not camera.has_method("enter_control") or not camera.has_method("step_back"):
		failures.append("ObserverCamera missing select_unit/enter_control/step_back")
		return failures
	if not camera.has_method("toggle_ui_hidden"):
		failures.append("ObserverCamera missing toggle_ui_hidden")
		return failures
	if not census.fps_label.visible:
		failures.append("census overlay should start visible")
	if int(camera.get("mode")) != MODE_OBSERVE:
		failures.append("start mode should be OBSERVE, got %s" % camera.get("mode"))
	if hud.visible:
		failures.append("observe mode should hide PlayerHud")
	if not camera.select_unit(ship):
		failures.append("select_unit(ship) failed")
	if int(camera.get("mode")) != MODE_FOLLOW:
		failures.append("select ship should follow, got %s" % camera.get("mode"))
	if not hud.visible:
		failures.append("follow ship should show PlayerHud")
	camera.toggle_ui_hidden()
	if hud.visible or census.fps_label.visible:
		failures.append("ui hidden should hide both census and PlayerHud")
	camera.toggle_ui_hidden()
	if not census.fps_label.visible:
		failures.append("ui shown should restore census overlay")
	if not hud.visible:
		failures.append("ui shown in follow mode should restore PlayerHud")
	if hud.subject != ship:
		failures.append("HUD should bind the followed ship")
	if hud.fuel_row and not hud.fuel_row.visible:
		failures.append("ship HUD should show fuel")
	if not camera.enter_control():
		failures.append("enter_control(ship) failed")
	if int(camera.get("mode")) != MODE_CONTROL:
		failures.append("F from follow should control, got %s" % camera.get("mode"))
	if not ship.use_player_pilot:
		failures.append("controlled ship should use player pilot")
	if ship.get_node_or_null("Pilot") == null or not (ship.get_node("Pilot") is PlayerMousePilot):
		failures.append("controlled ship should have PlayerMousePilot")
	camera.step_back()
	if int(camera.get("mode")) != MODE_FOLLOW:
		failures.append("Esc from control should follow, got %s" % camera.get("mode"))
	if ship.use_player_pilot:
		failures.append("leaving control should restore NPC pilot")
	if ship.get_node_or_null("Pilot") == null or not (ship.get_node("Pilot") is NpcPilot):
		failures.append("restored ship should have NpcPilot")
	camera.step_back()
	if int(camera.get("mode")) != MODE_OBSERVE:
		failures.append("Esc from follow should observe, got %s" % camera.get("mode"))
	if hud.visible:
		failures.append("observe after Esc should hide PlayerHud")
	if not camera.select_unit(turret):
		failures.append("select_unit(turret) failed")
	if int(camera.get("mode")) != MODE_FOLLOW:
		failures.append("select turret should follow")
	if not hud.visible:
		failures.append("follow turret should show PlayerHud")
	if hud.subject != turret:
		failures.append("HUD should bind the followed turret")
	if hud.fuel_row and hud.fuel_row.visible:
		failures.append("turret HUD should hide fuel")
	if hud.slot_rows.size() >= 4:
		if not hud.slot_rows[0].visible or not hud.slot_rows[1].visible:
			failures.append("turret HUD should show Q/W")
		if hud.slot_rows[2].visible or hud.slot_rows[3].visible:
			failures.append("turret HUD should hide empty E/R")
	if not camera.enter_control():
		failures.append("enter_control(turret) failed")
	if not bool(turret.player_controlled):
		failures.append("controlled turret should set player_controlled")
	camera.step_back()
	if bool(turret.player_controlled):
		failures.append("leaving turret control should clear player_controlled")
	turret.wreck()
	if int(camera.get("mode")) != MODE_OBSERVE:
		failures.append("wrecked follow target should drop to observe")
	if hud.visible:
		failures.append("observe after wreck should hide PlayerHud")
	return failures


func _finish() -> void:
	if _failures.is_empty():
		print("observer_camera_check: OK")
		quit(0)
	else:
		for line in _failures:
			push_error("observer_camera_check: " + line)
		quit(1)
