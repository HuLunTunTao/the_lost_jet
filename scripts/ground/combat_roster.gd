class_name CombatRoster
extends RefCounted

const _Probe := preload("res://scripts/debug/perf_probe.gd")

## 战场共享活体名册。Ground 每 N 个物理帧扫一次组，炮塔/NPC 只读列表。

const GROUND_GROUP := &"ground"
const SHIP_GROUP := &"plane"

var ships: Array[Ship] = []
var combatants: Array[Combatant] = []
var refresh_every: int = 3

var _age: int = 0


func tick(tree: SceneTree) -> void:
	if tree == null:
		return
	_age += 1
	if ships.is_empty() or combatants.is_empty() or (_age % refresh_every) == 1:
		rebuild(tree)
		return
	_prune()


func rebuild(tree: SceneTree) -> void:
	ships.clear()
	combatants.clear()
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
	_Probe.end(&"CombatRoster.rebuild", started)


func _prune() -> void:
	ships = _live_ships(ships)
	var kept: Array[Combatant] = []
	for item in combatants:
		var live := Combatant.live(item)
		if live:
			kept.append(live)
	combatants = kept


func _live_ships(from: Array) -> Array[Ship]:
	var live: Array[Ship] = []
	for item in from:
		if not is_instance_valid(item) or not (item is Ship):
			continue
		var ship := item as Ship
		if ship.is_dead:
			continue
		live.append(ship)
	return live


func nearest_hostile_ship(from: Vector2, team_id: int, max_range: float) -> Ship:
	var best: Ship = null
	var best_d := max_range
	for ship in ships:
		if not is_instance_valid(ship) or ship.is_dead or ship.team_id == team_id:
			continue
		var d := from.distance_to(ship.global_position)
		if d < best_d:
			best_d = d
			best = ship
	return best


func nearest_hostile_combatant(from: Vector2, team_id: int, except: Combatant) -> Combatant:
	var best: Combatant = null
	var best_d := INF
	for other in combatants:
		var live := Combatant.live(other)
		if live == null or live == except or live.team_id == team_id:
			continue
		var d := live.global_position.distance_squared_to(from)
		if d < best_d:
			best_d = d
			best = live
	return best


func for_each_hostile_ship(from: Vector2, team_id: int, max_range: float, callback: Callable) -> void:
	if callback == null or not callback.is_valid():
		return
	for ship in ships:
		if not is_instance_valid(ship) or ship.is_dead or ship.team_id == team_id:
			continue
		if from.distance_to(ship.global_position) > max_range:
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
