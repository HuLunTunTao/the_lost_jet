class_name StarmapReach
extends RefCounted

## 跃迁距离不限。合法的有限距离是 任意正整数跳。
const UNLIMITED := -1

var distances: Dictionary = {}
var _previous: Dictionary = {}


static func is_valid_range(hops: int) -> bool:
	return hops == UNLIMITED or hops > 0


static func measure(wells: Dictionary, origin: StringName) -> StarmapReach:
	var reach := StarmapReach.new()
	if not wells.has(origin):
		return reach
	reach.distances[origin] = 0
	var queue: Array[StringName] = [origin]
	var head := 0
	while head < queue.size():
		var id: StringName = queue[head]
		head += 1
		var well := wells[id] as GravityWellDef
		if well == null:
			continue
		var next_distance := int(reach.distances[id]) + 1
		for neighbor in well.connected_wells:
			if reach.distances.has(neighbor) or not wells.has(neighbor):
				continue
			reach.distances[neighbor] = next_distance
			reach._previous[neighbor] = id
			queue.append(neighbor)
	return reach


func distance_to(well_id: StringName) -> int:
	return int(distances.get(well_id, -1))


func can_reach(well_id: StringName, jump_range: int) -> bool:
	var distance := distance_to(well_id)
	if distance < 0 or not is_valid_range(jump_range):
		return false
	if jump_range == UNLIMITED:
		return true
	return distance <= jump_range


func route_to(well_id: StringName) -> Array[StringName]:
	var route: Array[StringName] = []
	if not distances.has(well_id):
		return route
	var cursor := well_id
	while true:
		route.push_front(cursor)
		if not _previous.has(cursor):
			break
		cursor = _previous[cursor]
	return route
