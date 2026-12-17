class_name JumpRules
extends RefCounted

enum Status { INVALID_TARGET, CURRENT_WELL, NO_ROUTE, OUT_OF_RANGE, OUTSIDE_GATE, AVAILABLE }


static func evaluate(wells: Dictionary, reach: StarmapReach, target: StringName, hops: int, gate: bool) -> Status:
	if not wells.get(target) is GravityWellDef:
		return Status.INVALID_TARGET
	var distance := reach.distance_to(target)
	if distance == 0:
		return Status.CURRENT_WELL
	if distance < 0:
		return Status.NO_ROUTE
	if not reach.can_reach(target, hops):
		return Status.OUT_OF_RANGE
	return Status.AVAILABLE if gate else Status.OUTSIDE_GATE


static func caption(status: Status, distance: int, hops: int, destination := "") -> String:
	match status:
		Status.INVALID_TARGET: return "目标不存在"
		Status.CURRENT_WELL: return "当前已在该重力井"
		Status.NO_ROUTE: return "无航道连接"
		Status.OUT_OF_RANGE: return "超出跃迁距离 · 需要 %d 跳，当前 %d 跳" % [distance, hops]
		Status.OUTSIDE_GATE: return "请飞至跃迁门旁启动跃迁"
	return "启动跃迁 →「%s」" % destination
