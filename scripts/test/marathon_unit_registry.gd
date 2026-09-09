class_name MarathonUnitRegistry
extends RefCounted

## 长跑记录用稳定 uid：初始槽位固定，REPLACE 补员沿用 recipe 内 uid。

const FLEET_UID := &"fleet_uid"

var _entries: Dictionary = {}
var _event_sink: Callable = Callable()


func set_event_sink(callable: Callable) -> void:
	_event_sink = callable


func register(uid: String, kind: String, team: int, spawn_t: float, extra: Dictionary = {}) -> void:
	if uid.is_empty():
		return
	if not _entries.has(uid):
		_entries[uid] = {
			"uid": uid,
			"kind": kind,
			"team": team,
			"spawn_t": spawn_t,
			"despawn_t": -1.0,
			"extra": extra.duplicate(true),
		}
		_emit_event("register", uid, kind, team, Vector2.ZERO, extra)


func mark_despawn(uid: String, t: float, pos: Vector2) -> void:
	if not _entries.has(uid):
		return
	var row: Dictionary = _entries[uid]
	if float(row.get("despawn_t", -1.0)) >= 0.0:
		return
	row["despawn_t"] = t
	_emit_event("death", uid, String(row.get("kind", "")), int(row.get("team", 0)), pos, {})


func emit_event(event: String, uid: String, kind: String, team: int, pos: Vector2, detail: Dictionary = {}) -> void:
	_emit_event(event, uid, kind, team, pos, detail)


func assign_ship(ship: Ship, uid: String, kind: String, team: int, spawn_t: float) -> void:
	if ship == null:
		return
	ship.set_meta(FLEET_UID, uid)
	register(uid, kind, team, spawn_t, {"node_name": ship.name})


func uid_of(node: Node) -> String:
	if node != null and node.has_meta(FLEET_UID):
		return String(node.get_meta(FLEET_UID))
	return ""


func entries() -> Dictionary:
	return _entries.duplicate(true)


func _emit_event(event: String, uid: String, kind: String, team: int, pos: Vector2, detail: Dictionary) -> void:
	if _event_sink.is_valid():
		_event_sink.call(event, uid, kind, team, pos, detail)
