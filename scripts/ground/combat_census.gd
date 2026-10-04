class_name CombatCensus
extends RefCounted

## 任意 Ground 上的活体/弹幕/帧时快照。不绑 Showcase；HUD 和检查都读这一份。

const _Roster := preload("res://scripts/ground/combat_roster.gd")
const _Fx := preload("res://scripts/vfx/explosion_fx.gd")
const MISSILE_GROUP := &"homing_missile"

static func empty() -> Dictionary:
	return {
		"units": 0,
		"fighters": 0,
		"cruisers": 0,
		"turrets": 0,
		"stations": 0,
		"buildings": 0,
		"kinetics": 0,
		"lasers": 0,
		"missiles": 0,
		"explosions": 0,
		"pool_live": 0,
		"pool_idle": 0,
		"fps": 0.0,
		"frame_ms": 0.0,
		"physics_ms": 0.0,
		"draw_calls": 0,
	}


static func capture(from: Node) -> Dictionary:
	var out := empty()
	_fill_perf(out)
	if from == null or not from.is_inside_tree():
		return out
	var ground := ground_of(from)
	_fill_units(out, ground, from.get_tree())
	_fill_ordnance(out, ground, from.get_tree())
	return out


static func ground_of(from: Node) -> Node:
	if from == null or not from.is_inside_tree():
		return null
	var walk: Node = from
	while walk:
		if walk.is_in_group(_Roster.GROUND_GROUP):
			return walk
		walk = walk.get_parent()
	return from.get_tree().get_first_node_in_group(_Roster.GROUND_GROUP)


static func format_units(snap: Dictionary) -> String:
	var line := "单位 %d  小船 %d  大船 %d  炮台 %d  太空站 %d" % [
		int(snap.get("units", 0)),
		int(snap.get("fighters", 0)),
		int(snap.get("cruisers", 0)),
		int(snap.get("turrets", 0)),
		int(snap.get("stations", 0)),
	]
	var buildings := int(snap.get("buildings", 0))
	if buildings > 0:
		line += "  建筑 %d" % buildings
	return line


static func format_ordnance(snap: Dictionary) -> String:
	return "弹幕 %d  激光 %d  导弹 %d  爆炸 %d" % [
		int(snap.get("kinetics", 0)),
		int(snap.get("lasers", 0)),
		int(snap.get("missiles", 0)),
		int(snap.get("explosions", 0)),
	]


static func format_perf(snap: Dictionary) -> String:
	return "%.1f ms  物理 %.1f  绘制 %d" % [
		float(snap.get("frame_ms", 0.0)),
		float(snap.get("physics_ms", 0.0)),
		int(snap.get("draw_calls", 0)),
	]


static func format_overlay(snap: Dictionary) -> String:
	return "%s\n%s\n%s" % [format_units(snap), format_ordnance(snap), format_perf(snap)]


static func _fill_perf(out: Dictionary) -> void:
	out["fps"] = Engine.get_frames_per_second()
	out["frame_ms"] = Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
	out["physics_ms"] = Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
	out["draw_calls"] = int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))


static func _fill_units(out: Dictionary, ground: Node, tree: SceneTree) -> void:
	var fighters := 0
	var cruisers := 0
	var turrets := 0
	var stations := 0
	var buildings := 0
	var roster = null
	if ground != null:
		roster = ground.get("combat_roster")
	var seen: Array = _live_combatants(roster, tree)
	for item in seen:
		if item is BattlecruiserShip:
			cruisers += 1
		elif item is Ship:
			fighters += 1
		elif item is StationTurret:
			turrets += 1
		elif item is SpaceStation:
			stations += 1
		elif item is Building:
			buildings += 1
	out["fighters"] = fighters
	out["cruisers"] = cruisers
	out["turrets"] = turrets
	out["stations"] = stations
	out["buildings"] = buildings
	out["units"] = fighters + cruisers + turrets + stations + buildings


static func _live_combatants(roster, tree: SceneTree) -> Array:
	var out: Array = []
	if roster != null and "combatants" in roster:
		for item in roster.combatants:
			var live := Combatant.live(item)
			if live != null:
				out.append(live)
		return out
	if tree == null:
		return out
	for node in tree.get_nodes_in_group(Combatant.GROUP):
		var live := Combatant.live(node)
		if live != null:
			out.append(live)
	return out


static func _fill_ordnance(out: Dictionary, ground: Node, tree: SceneTree) -> void:
	var pool = ground.get("projectile_pool") if ground != null else null
	if pool != null:
		if pool.has_method("kinetic_count"):
			out["kinetics"] = int(pool.call("kinetic_count"))
		if pool.has_method("live_count"):
			out["pool_live"] = int(pool.call("live_count"))
		if pool.has_method("idle_count"):
			out["pool_idle"] = int(pool.call("idle_count"))
	var batch = ground.get("laser_vfx_batch") if ground != null else null
	if batch != null and batch.has_method("beam_count"):
		out["lasers"] = int(batch.call("beam_count"))
	if tree != null:
		out["missiles"] = tree.get_nodes_in_group(MISSILE_GROUP).size()
		for missiles in tree.get_nodes_in_group(&"missile_batch"):
			out["missiles"] += missiles.get_live_count()
		out["explosions"] = tree.get_nodes_in_group(_Fx.FX_GROUP).size()
