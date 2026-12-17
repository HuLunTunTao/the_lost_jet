class_name ConvoyTraffic
extends Node

signal notice(message: String)
const HULL := preload("res://scene/entity/ship/ship.tscn")
var state: UniverseState
var well: StringName
var root: Node2D
var live: Dictionary = {}
var port: Vector2
var gate: Vector2

func _process(_delta: float) -> void:
	for c: ConvoyState in state.economy.fleet.ships.values():
		if not c.airborne() or c.well != well:
			continue
		if not live.has(c.id):
			_spawn(c)
		var ship: Ship = live[c.id]
		var pilot := ship.get_node("Pilot") as ConvoyPilot
		var distance := ship.position.distance_to(pilot.waypoint)
		c.hp = ship.hp
		c.location = ship.position
		c.velocity = ship.velocity
		c.remaining = clampf(distance / 150.0, 1.0, ConvoyState.LEG)
		if distance < 60.0:
			live.erase(c.id)
			ship.set_process(false)
			ship.queue_free()
			state.economy.fleet.arrive(state, c, c.trip)

func _exit_tree() -> void:
	# 子节点退出顺序不保证船体仍存活，使用最后一次同步的数值。
	for id in live:
		state.economy.fleet.ships[id].physical = false
	live.clear()

func _spawn(c: ConvoyState) -> void:
	var lane := Vector2(0, (state.economy.fleet.ships.keys().find(c.id) % 7 - 2) * 105.0)
	var start := port + Vector2(520, 0) + lane
	var end := gate + lane
	var outbound := c.phase == ConvoyState.Phase.OUTBOUND
	var pilot := ConvoyPilot.new()
	pilot.waypoint = end if outbound else start
	var ship := HULL.instantiate() as Ship
	ship.name = "Convoy_" + String(c.id)
	ship.use_player_pilot = false
	ship.assigned_pilot = pilot
	ship.team_id = 2 if c.targeted else 0
	ship.hull_tint = Color("#ffbe65") if c.id != &"trial" else Color("#ca91ff")
	ship.infinite_fuel = true
	ship.weapons_armed = false
	ship.loadout = ShipLoadout.new()
	ship.loadout.weapons.resize(4)
	ship.loadout.hp_max = ConvoyState.HP
	ship.loadout.propulsion_acceleration = 310
	ship.loadout.shield_max = 0
	var origin := start if outbound else end
	ship.position = origin.lerp(pilot.waypoint, 1.0 - c.remaining / ConvoyState.LEG)
	if c.location.is_finite():
		ship.position = c.location
	ship.velocity = c.velocity
	root.add_child(ship)
	ship.hp = c.hp
	c.physical = true
	live[c.id] = ship
	var tag := Label.new()
	tag.name = "Manifest"
	tag.position = Vector2(-220, -96)
	tag.size.x = 440
	tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tag.add_theme_font_override("font", preload("res://resource/font/fusion-pixel-12px-monospaced-zh_hans.ttf"))
	tag.add_theme_font_size_override("font_size", 17)
	tag.add_theme_constant_override("outline_size", 5)
	tag.add_theme_color_override("font_outline_color", Color("#071820"))
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tag.text = "%s · %s\n%s" % [state.equity.title(c.company), c.title, c.route(state)]
	tag.modulate = Color.SALMON if c.targeted else Color("#ffe2a8")
	ship.add_child(tag)
	ship.took_hit.connect(_attack.bind(c))
	ship.died.connect(_destroy.bind(c, c.trip, c.phase, ship))

func _attack(c: ConvoyState) -> void:
	c.hp = live[c.id].hp
	if not c.attacked:
		c.attacked = true
		state.feed.post(state, EconomyEvent.new(&"attack", c.company, 0, c.title + " 遭遇袭击", c.id))

func _destroy(c: ConvoyState, trip: int, phase: int, vessel: Ship) -> void:
	if live.get(c.id) != vessel or c.trip != trip or c.phase != phase:
		return
	live.erase(c.id)
	var loot := state.economy.fleet.destroy(state, c, trip, phase)
	notice.emit("%s 被毁 · 回收 %d 件货物" % [c.title, loot])

func nearest(player: Ship) -> StringName:
	var best := 600.0
	var result: StringName = &""
	for id in live:
		var distance := player.position.distance_to(live[id].position)
		if distance < best and not state.economy.fleet.ships[id].targeted:
			result = id
			best = distance
	return result

func raid(id: StringName, player: Ship) -> void:
	if not live.has(id) or nearest(player) != id:
		return
	var ship: Ship = live[id]
	var c: ConvoyState = state.economy.fleet.ships[id]
	c.targeted = true
	ship.team_id = 2
	ship.get_node("Manifest").modulate = Color.SALMON
	notice.emit("已选定劫掠目标 · " + c.title)
