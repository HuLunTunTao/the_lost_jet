class_name TabletNotificationStore
extends RefCounted

signal urgent(text: String, target: TabletOpenRequest)

var entries: Array[Dictionary] = []
var _active: Dictionary = {}
var _offers: Dictionary = {}
var _serial := 0


func _add(cycle: int, text: String, target: TabletOpenRequest, pending: bool, direct: bool = false) -> Dictionary:
	_serial += 1
	var row := {
		"id": _serial,
		"text": text,
		"target": target,
		"cycle": cycle,
		"pending": pending,
		"direct": direct,
		"read": false
	}
	entries.push_front(row)
	if pending:
		urgent.emit(text, target)
	return row


func receipt(s: UniverseState, text: String, target: TabletOpenRequest) -> void:
	_add(s.economy.cycle, text, target, false)
	_trim()


func sync(s: UniverseState) -> void:
	var live := {}
	for a in s.enterprise.alerts(s, EnterpriseService.ALERT_SCAN_LIMIT):
		var key := "%s/%s/%s" % [a.company, a.ship, a.status]
		var ship: ConvoyState = s.economy.fleet.ships[a.ship]
		var request := TabletOpenRequest.new(&"enterprise", &"message", a.company, a.ship, a.trip)
		if not _active.has(key):
			_active[key] = _add(
				s.economy.cycle, "%s · %s · %s" % [s.equity.title(a.company), ship.title, a.status], request, true
			)
		_active[key].target = request
		_active[key].person = a.person
		live[key] = _active[key]
	for key in _active:
		if not live.has(key):
			_active[key].pending = false
			_active[key].target = TabletOpenRequest.new(&"enterprise", &"message")
			_active[key].erase("person")
	_active = live
	for offer in s.enterprise.inbox:
		var text := "小胡 · 合伙邀请 #%d · %s" % [offer.id, offer.status]
		if _offers.has(offer.id):
			var old: Dictionary = _offers[offer.id]
			if old.text == text:
				continue
			old.pending = false
		var request := TabletOpenRequest.new(&"contacts", &"message", "xiaohu")
		request.page = str(offer.id)
		_offers[offer.id] = _add(s.economy.cycle, text, request, offer.status in ["待答复", "等待靠港"], true)
	for key in _offers.keys():
		if not s.enterprise.inbox.any(func(o: Dictionary) -> bool: return o.id == key):
			_offers[key].pending = false
			_offers.erase(key)
	_trim()


func _trim() -> void:
	var count := 0
	for row in entries.duplicate():
		if not row.pending:
			count += 1
			if count > 100:
				entries.erase(row)


func unread(app: StringName = &"") -> int:
	var count := 0
	for row in entries:
		if not row.read and (app.is_empty() or row.target.app == app):
			count += 1
	return count
