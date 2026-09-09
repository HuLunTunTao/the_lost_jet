extends SceneTree

## Headless：CombatCensus 不依赖 Showcase，从普通 ground 节点采集活单位/弹幕/帧时。

const SHIP_SCENE := preload("res://scene/entity/ship/ship.tscn")
const CRUISER_SCENE := preload("res://scene/entity/ship/battlecruiser_ship.tscn")
const STATION_SCENE := preload("res://scene/entity/building/space_station.tscn")
const BUILDING_SCENE := preload("res://scene/entity/building/building.tscn")
const MISSILE_SCENE := preload("res://scene/entity/ship/homing_missile.tscn")
const HUD_SCENE := preload("res://scene/ui/hud/combat_census_hud.tscn")
const _Census := preload("res://scripts/ground/combat_census.gd")
const _Roster := preload("res://scripts/ground/combat_roster.gd")
const _Pool := preload("res://scripts/entity/ship/projectile_pool.gd")
const _Batch := preload("res://scripts/vfx/laser_vfx_batch.gd")
const _Fx := preload("res://scripts/vfx/explosion_fx.gd")

var _failures: PackedStringArray = []
var _ground: Node2D


class GroundFixture extends Node2D:
	var combat_roster
	var projectile_pool
	var laser_vfx_batch


func _initialize() -> void:
	_ground = GroundFixture.new()
	_ground.name = "CensusGround"
	_ground.combat_roster = _Roster.new()
	_ground.projectile_pool = _Pool.new()
	_ground.projectile_pool.name = "ProjectilePool"
	_ground.laser_vfx_batch = _Batch.new()
	_ground.laser_vfx_batch.name = "LaserVfxBatch"
	root.add_child(_ground)
	_ground.add_to_group(_Roster.GROUND_GROUP)
	_ground.add_child(_ground.projectile_pool)
	_ground.add_child(_ground.laser_vfx_batch)
	process_frame.connect(_after_ready, CONNECT_ONE_SHOT)


func _after_ready() -> void:
	_failures.append_array(_check_census())
	_finish()


func _check_census() -> PackedStringArray:
	var failures: PackedStringArray = []
	var fighter := SHIP_SCENE.instantiate() as Ship
	fighter.name = "CensusFighter"
	fighter.use_player_pilot = false
	fighter.npc_profile = null
	fighter.process_mode = Node.PROCESS_MODE_DISABLED
	_ground.add_child(fighter)
	var cruiser := CRUISER_SCENE.instantiate() as Ship
	cruiser.name = "CensusCruiser"
	cruiser.use_player_pilot = false
	cruiser.npc_profile = null
	cruiser.process_mode = Node.PROCESS_MODE_DISABLED
	_ground.add_child(cruiser)
	var station := STATION_SCENE.instantiate() as SpaceStation
	station.name = "CensusStation"
	station.process_mode = Node.PROCESS_MODE_DISABLED
	_ground.add_child(station)
	var building := BUILDING_SCENE.instantiate() as Building
	building.name = "CensusBuilding"
	building.process_mode = Node.PROCESS_MODE_DISABLED
	_ground.add_child(building)
	_ground.combat_roster.rebuild(_ground.get_tree())

	var snap: Dictionary = _Census.capture(_ground)
	if int(snap["fighters"]) < 1:
		failures.append("expected a live fighter, got %s" % snap)
	if int(snap["cruisers"]) < 1:
		failures.append("expected a live cruiser, got %s" % snap)
	if int(snap["stations"]) < 1:
		failures.append("expected a live station, got %s" % snap)
	if int(snap["buildings"]) < 1:
		failures.append("expected a live building, got %s" % snap)
	if int(snap["turrets"]) < 1:
		failures.append("station should contribute live turrets, got %s" % snap)
	var expected_units := (
		int(snap["fighters"]) + int(snap["cruisers"]) + int(snap["turrets"])
		+ int(snap["stations"]) + int(snap["buildings"])
	)
	if int(snap["units"]) != expected_units:
		failures.append("units mismatch %s vs %s" % [snap["units"], expected_units])

	_ground.projectile_pool.spawn_kinetic(
		Vector2.ZERO,
		Vector2.RIGHT,
		0,
		10,
		Color.WHITE,
		600,
		int(CombatDamage.Type.KINETIC),
		fighter
	)
	var missile := MISSILE_SCENE.instantiate() as Node
	missile.name = "CensusMissile"
	_ground.add_child(missile)
	missile.set_physics_process(false)
	missile.set_process(false)
	_ground.laser_vfx_batch.sync_beam(
		1,
		Vector2.ZERO,
		Vector2(80, 0),
		4.0,
		Color(1, 0.2, 0.2, 1),
		false,
		Vector2.ZERO,
		true
	)
	var fx := Node2D.new()
	fx.name = "CensusExplosion"
	fx.add_to_group(_Fx.FX_GROUP)
	_ground.add_child(fx)

	snap = _Census.capture(_ground)
	if int(snap["kinetics"]) < 1:
		failures.append("expected kinetic barrage, got %s" % snap)
	if int(snap["missiles"]) < 1:
		failures.append("expected a missile, got %s" % snap)
	if int(snap["lasers"]) < 1:
		failures.append("expected a laser beam, got %s" % snap)
	if int(snap["explosions"]) < 1:
		failures.append("expected an explosion, got %s" % snap)
	if not ("fps" in snap) or not ("frame_ms" in snap) or not ("draw_calls" in snap):
		failures.append("perf keys missing, got %s" % snap.keys())

	var overlay: String = _Census.format_overlay(snap)
	for token in ["单位", "小船", "大船", "炮台", "太空站", "建筑", "弹幕", "激光", "导弹", "爆炸", "ms", "物理", "绘制"]:
		if not token in overlay:
			failures.append("overlay missing %s, got: %s" % [token, overlay])

	fighter.is_dead = true
	fighter._notify_combat_state_changed()
	_ground.combat_roster.tick(_ground.get_tree())
	var after_death: Dictionary = _Census.capture(_ground)
	if int(after_death["fighters"]) >= int(snap["fighters"]):
		failures.append("dead fighter should leave census, before=%s after=%s" % [
			snap["fighters"], after_death["fighters"]
		])

	var hud := HUD_SCENE.instantiate()
	if hud == null:
		failures.append("combat_census_hud.tscn failed to instance")
	else:
		_ground.add_child(hud)
		hud.refresh(true)
		hud.set_extra_text("scene extra")
		if hud.census_label == null or not "小船" in hud.census_label.text:
			failures.append("hud census label missing units, got %s" % [
				hud.census_label.text if hud.census_label else "null"
			])
		if hud.extra_label == null or hud.extra_label.text != "scene extra":
			failures.append("hud extra text not applied")
		if hud.fps_label == null or not "FPS" in hud.fps_label.text:
			failures.append("hud fps label missing")
		if hud.elapsed_label == null or not hud.elapsed_label.text.ends_with("s"):
			failures.append("hud elapsed label missing, got %s" % [
				hud.elapsed_label.text if hud.elapsed_label else "null"
			])
		hud.set_overlay_visible(false)
		if hud.fps_label.visible or hud.census_label.visible:
			failures.append("set_overlay_visible(false) should hide census labels")
		hud.toggle_overlay()
		if not hud.fps_label.visible:
			failures.append("toggle_overlay() should restore census labels")
		hud.free()

	fighter.free()
	cruiser.free()
	station.free()
	building.free()
	missile.free()
	fx.free()
	_ground.free()
	return failures


func _finish() -> void:
	if _failures.is_empty():
		print("combat_census_check: OK")
		quit(0)
	else:
		for line in _failures:
			push_error("combat_census_check: " + line)
		quit(1)
