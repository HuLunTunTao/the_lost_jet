class_name CombatRoster
extends RefCounted

const _Probe := preload("res://scripts/debug/perf_probe.gd")

## 战场共享活体名册。Ground 每 N 个物理帧扫一次组，炮塔/NPC 只读列表。
## 舰+炮塔总数够大时用格子找最近敌；小场面仍线性，避免空格子环扫更慢。

const GROUND_GROUP := &"ground"
const SHIP_GROUP := &"plane"
const CELL := 256.0

var ships: Array[Ship] = []
var combatants: Array[Combatant] = []
var ships_by_team: Dictionary = {}
var refresh_every: int = 3
## 测试可设 0，强制走格子并与线性对照。
var spatial_min_count: int = 140

var _age: int = 0
var _combat_cells: Dictionary = {}
var _grid_ready: bool = false
var _q_best_combatant: Combatant
var _q_best_d: float = INF
var _q_from: Vector2 = Vector2.ZERO
var _q_team: int = 0
var _q_except: Combatant
var _nn_frame: int = -1
var _nn_combat: Dictionary = {}


func rebuild(tree: SceneTree) -> void:
	ships.clear()
	combatants.clear()
	ships_by_team.clear()
	if tree == null:
		return
	var started := _Probe.begin()
	for node in tree.get_nodes_in_group(Combatant.GROUP):
		var live := Combatant.live(node)
		if live == null:
			continue
		combatants.append(live)
		if live is Ship:
			var ship := live as Ship
			if not ship.is_dead:
				ships.append(ship)
				var tid := ship.team_id
				if not ships_by_team.has(tid):
					ships_by_team[tid] = []
				(ships_by_team[tid] as Array).append(ship)
	_rebuild_grid()
	_Probe.end(&"CombatRoster.rebuild", started)


func nearest_hostile_ship(from: Vector2, team_id: int, max_range: float) -> Ship:
	return _nearest_hostile_ship_linear(from, team_id, max_range)


func tick(tree: SceneTree) -> void:
	if tree == null:
		return
	_age += 1
	if ships.is_empty() or combatants.is_empty() or (_age % refresh_every) == 1:
		rebuild(tree)
		return
	_prune()


func _prune() -> void:
	var ship_write := 0
	for i in ships.size():
		var ship := ships[i]
		if is_instance_valid(ship) and not ship.is_dead:
			ships[ship_write] = ship
			ship_write += 1
	ships.resize(ship_write)
	var combat_write := 0
	for i in combatants.size():
		var live := Combatant.live(combatants[i])
		if live:
			combatants[combat_write] = live
			combat_write += 1
	combatants.resize(combat_write)
	_rebuild_ships_by_team()
	_rebuild_grid()


func _rebuild_ships_by_team() -> void:
	ships_by_team.clear()
	for ship in ships:
		if not is_instance_valid(ship) or ship.is_dead:
			continue
		var tid := ship.team_id
		if not ships_by_team.has(tid):
			ships_by_team[tid] = []
		(ships_by_team[tid] as Array).append(ship)


func nearest_hostile_combatant(from: Vector2, team_id: int, except: Combatant) -> Combatant:
	var use_cache := spatial_min_count > 0 and combatants.size() >= spatial_min_count
	if use_cache:
		_refresh_nn_frame()
		var key := _nn_key(from, team_id, except)
		if _nn_combat.has(key):
			var cached: Combatant = _nn_combat[key]
			if cached != except and is_instance_valid(cached) and not cached.is_combat_dead():
				return cached
	var found: Combatant
	if _grid_ready:
		found = _nearest_hostile_combatant_grid(from, team_id, except)
	else:
		found = _nearest_hostile_combatant_linear(from, team_id, except)
	if use_cache:
		_nn_combat[_nn_key(from, team_id, except)] = found
	return found


func _nearest_hostile_combatant_grid(from: Vector2, team_id: int, except: Combatant) -> Combatant:
	_q_best_combatant = null
	_q_best_d = INF
	_q_from = from
	_q_team = team_id
	_q_except = except
	var origin := _cell(from)
	for r in 48:
		_scan_combat_ring(origin, r)
		if _q_best_combatant != null:
			var need := int(ceil(sqrt(_q_best_d) / CELL)) + 1
			if r >= need:
				break
	return _q_best_combatant


func _refresh_nn_frame() -> void:
	var frame := Engine.get_process_frames()
	if frame == _nn_frame:
		return
	_nn_frame = frame
	_nn_combat.clear()


func _nn_key(from: Vector2, team_id: int, except: Combatant) -> Vector4i:
	var c := _cell(from)
	var exc: int = 0
	if is_instance_valid(except):
		exc = except.get_instance_id()
	return Vector4i(c.x, c.y, team_id, exc)


func for_each_hostile_ship(from: Vector2, team_id: int, max_range: float, callback: Callable) -> void:
	if callback == null or not callback.is_valid():
		return
	var max_range_sq := max_range * max_range
	for ship in ships:
		if not is_instance_valid(ship) or ship.is_dead or ship.team_id == team_id:
			continue
		if from.distance_squared_to(ship.global_position) > max_range_sq:
			continue
		callback.call(ship)


static func from_node(node: Node):
	if node == null or not node.is_inside_tree():
		return null
	var walk: Node = node
	while walk:
		if walk.is_in_group(GROUND_GROUP) and walk.get("combat_roster") != null:
			return walk.get("combat_roster")
		walk = walk.get_parent()
	var ground := node.get_tree().get_first_node_in_group(GROUND_GROUP)
	if ground != null and ground.get("combat_roster") != null:
		return ground.get("combat_roster")
	return null


func _rebuild_grid() -> void:
	_combat_cells.clear()
	_grid_ready = combatants.size() >= spatial_min_count
	if not _grid_ready:
		return
	for other in combatants:
		if is_instance_valid(other):
			_grid_append(_combat_cells, other.global_position, other)


func _grid_append(grid: Dictionary, pos: Vector2, node: Object) -> void:
	var key := _cell(pos)
	if not grid.has(key):
		grid[key] = []
	(grid[key] as Array).append(node)


func _cell(pos: Vector2) -> Vector2i:
	return Vector2i(int(floor(pos.x / CELL)), int(floor(pos.y / CELL)))


func _scan_combat_ring(origin: Vector2i, r: int) -> void:
	if r <= 0:
		_consider_combatants(origin)
		return
	var x0 := origin.x - r
	var x1 := origin.x + r
	var y0 := origin.y - r
	var y1 := origin.y + r
	for x in range(x0, x1 + 1):
		_consider_combatants(Vector2i(x, y0))
		_consider_combatants(Vector2i(x, y1))
	for y in range(y0 + 1, y1):
		_consider_combatants(Vector2i(x0, y))
		_consider_combatants(Vector2i(x1, y))


func _consider_combatants(cell: Vector2i) -> void:
	if not _combat_cells.has(cell):
		return
	var bucket: Array = _combat_cells[cell]
	for other in bucket:
		var live := Combatant.live(other)
		if live == null or live == _q_except or live.team_id == _q_team:
			continue
		var d := live.global_position.distance_squared_to(_q_from)
		if d < _q_best_d:
			_q_best_d = d
			_q_best_combatant = live


func _nearest_hostile_ship_linear(from: Vector2, team_id: int, max_range: float) -> Ship:
	var best: Ship = null
	var best_d := max_range * max_range
	for ship in ships:
		if not is_instance_valid(ship) or ship.is_dead or ship.team_id == team_id:
			continue
		var d := from.distance_squared_to(ship.global_position)
		if d < best_d:
			best_d = d
			best = ship
	return best


func _nearest_hostile_combatant_linear(from: Vector2, team_id: int, except: Combatant) -> Combatant:
	var best: Combatant = null
	var best_d := INF
	for other in combatants:
		if not is_instance_valid(other) or other == except or other.team_id == team_id:
			continue
		if other.is_combat_dead():
			continue
		var d := other.global_position.distance_squared_to(from)
		if d < best_d:
			best_d = d
			best = other
	return best
