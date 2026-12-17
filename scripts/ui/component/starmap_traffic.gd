class_name StarmapTraffic
extends Node2D

var _panel: StarmapPanel
var rows: Array[Dictionary] = []
var _timer := 0.0


func update_traffic(panel: StarmapPanel, dt: float) -> void:
	_panel = panel
	if not panel.show_motion or panel._traffic_limit <= 0:
		if not rows.is_empty(): rows.clear(); queue_redraw()
		return
	_timer -= dt
	if _timer > 0.0: return
	_timer = 0.12
	var next: Array[Dictionary] = []
	var route := panel.route_to(panel._selected_well_id)
	for c: ConvoyState in panel._state.economy.fleet.ships.values():
		if c.phase != ConvoyState.Phase.JUMPING or c.origin == c.destination: continue
		var w := panel._state.get_well(c.origin)
		if not w or not w.connected_wells.has(c.destination) or not panel._state.get_well(c.destination): continue
		var t := clampf(1.0-c.remaining/ConvoyState.JUMP_SECONDS,0.0,1.0)
		var screen := panel.well_screen_center(c.origin).lerp(panel.well_screen_center(c.destination),t)
		var i := route.find(c.origin)
		var on_route := i >= 0 and i+1 < route.size() and route[i+1] == c.destination
		next.append({"id":c.id,"from":c.origin,"to":c.destination,"t":t,"rank":(0 if on_route else 2)+(0 if Rect2(Vector2.ZERO,panel._map_canvas.size).has_point(screen) else 1)})
	next.sort_custom(func(a,b): return a.rank < b.rank if a.rank != b.rank else String(a.id) < String(b.id))
	next.resize(mini(next.size(),mini(12,panel._traffic_limit)))
	if next != rows:
		rows = next
		queue_redraw()


func redraw_traffic() -> void:
	if not rows.is_empty(): queue_redraw()


func _draw() -> void:
	if not is_instance_valid(_panel): return
	for row in rows:
		var a := _panel.well_screen_center(row.from)
		var b := _panel.well_screen_center(row.to)
		var pos := a.lerp(b,row.t)
		var dir := a.direction_to(b)
		var side := dir.orthogonal()
		draw_colored_polygon(PackedVector2Array([pos+dir*6,pos-dir*4+side*3,pos-dir*4-side*3]),Color("#88e4be"))
