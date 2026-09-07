class_name SpaceStation
extends Building

## 太空站：整栋共享 Building HP；中枢碰撞留空，飞船才能飞进出入口。
## 炮台继承 team_id；进出流程尚未做，闸门只在控制台打印。

@onready var _hull: Sprite2D = $Hull
@onready var _portal: Area2D = $Portal

@export var portal_print: bool = true

const HOSTILE_REFRESH_EVERY := 3
const _Roster := preload("res://scripts/ground/combat_roster.gd")

var _hostile_candidates: Array[Ship] = []
var _hostile_tick: int = -1
var _station_extent: float = -1.0
var _max_engage: float = -1.0
var _roster = null


func _ready() -> void:
	super._ready()
	if _portal:
		if not _portal.body_entered.is_connected(_on_portal_body_entered):
			_portal.body_entered.connect(_on_portal_body_entered)
		if not _portal.body_exited.is_connected(_on_portal_body_exited):
			_portal.body_exited.connect(_on_portal_body_exited)
	set_physics_process(true)


func _physics_process(_delta: float) -> void:
	_refresh_hostile_if_due()


func cached_roster():
	if _roster != null:
		return _roster
	_roster = _Roster.from_node(self)
	return _roster


func nearest_hostile_for(turret: StationTurret) -> Ship:
	_refresh_hostile_if_due()
	var origin := global_position
	var max_r := 2000.0
	if turret != null and is_instance_valid(turret):
		origin = turret.global_position
		max_r = turret.engage_radius
	var max_r_sq := max_r * max_r
	var best: Ship = null
	var best_d := max_r_sq
	for ship in _hostile_candidates:
		if not is_instance_valid(ship) or ship.is_dead:
			continue
		if ship.team_id == team_id:
			continue
		var d := origin.distance_squared_to(ship.global_position)
		if d < best_d:
			best_d = d
			best = ship
	return best


func _refresh_hostile_if_due() -> void:
	var tick := Engine.get_physics_frames()
	if _hostile_tick >= 0 and tick - _hostile_tick < HOSTILE_REFRESH_EVERY:
		return
	_refresh_hostile_candidates()
	_hostile_tick = tick


func _refresh_hostile_candidates() -> void:
	_hostile_candidates.clear()
	var roster = cached_roster()
	if roster == null:
		return
	var radius := _engage_cover_radius()
	roster.for_each_hostile_ship(global_position, team_id, radius, Callable(self, "_append_hostile"))


func _append_hostile(ship: Ship) -> void:
	_hostile_candidates.append(ship)


func _engage_cover_radius() -> float:
	if _station_extent < 0.0 or _max_engage < 0.0:
		_station_extent = 0.0
		_max_engage = 2000.0
		for child in get_children():
			if not (child is StationTurret):
				continue
			var turret := child as StationTurret
			_station_extent = maxf(_station_extent, turret.global_position.distance_to(global_position))
			_max_engage = maxf(_max_engage, turret.engage_radius)
	return _max_engage + _station_extent


func notify_gate(ship: Ship, action: String) -> void:
	if ship == null or not portal_print:
		return
	print("[station] %s %s team=%d" % [action, ship.name, ship.team_id])


func _on_portal_body_entered(body: Node2D) -> void:
	if body is Ship:
		notify_gate(body as Ship, "enter")


func _on_portal_body_exited(body: Node2D) -> void:
	if body is Ship:
		notify_gate(body as Ship, "exit")


func _flash() -> void:
	if _hull == null:
		return
	if _flash_tween != null and _flash_tween.is_valid():
		_flash_tween.kill()
	_hull.modulate = Color(1.0, 0.55, 0.55, 1.0)
	_flash_tween = create_tween()
	_flash_tween.tween_property(_hull, "modulate", Color.WHITE, 0.18)


func restore() -> void:
	super.restore()
	NpcHull.bump_epoch(self)
	if _portal:
		_portal.monitoring = true
		_portal.visible = true
	if _hull:
		_hull.modulate = Color.WHITE
	for child in get_children():
		if child is StationTurret:
			(child as StationTurret).restore()
		elif child.has_method("restore"):
			child.restore()


func _destroy() -> void:
	super._destroy()
	NpcHull.bump_epoch(self)
	if _portal:
		_portal.monitoring = false
		_portal.visible = false
	if _hull:
		_hull.modulate = debris_modulate
	for child in get_children():
		if child.has_method("wreck"):
			child.wreck()
