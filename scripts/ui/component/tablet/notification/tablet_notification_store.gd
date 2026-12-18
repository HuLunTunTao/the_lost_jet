class_name TabletNotificationStore
extends RefCounted

signal changed
signal posted(row: Dictionary)

var entries: Array[Dictionary] = []
var _active: Dictionary = {}
var _offers: Dictionary = {}
var _serial := 0


## text 供标题栏和桌面使用，消息中心保留事件发生时的来源、标题与摘要。
func _add(
	cycle: int, text: String, target: TabletOpenRequest, pending: bool, direct: bool = false,
	kind: StringName = &"", source: String = "", title: String = "", summary: String = "",
) -> Dictionary:
	_serial += 1
	var row := {
		"id": _serial, "text": text, "target": target, "cycle": cycle,
		"pending": pending, "direct": direct, "read": false,
		"kind": kind if not kind.is_empty() else target.app,
		"source": source, "title": title if not title.is_empty() else text, "summary": summary,
	}
	entries.push_front(row)
	changed.emit()
	posted.emit(row)
	return row


func receipt(s: UniverseState, text: String, target: TabletOpenRequest) -> void:
	var station := s.get_station(target.station_id)
	if target.app == &"trade":
		var source := station.display_name + " · 交易所" if station else "交易所"
		_add(s.economy.cycle, text, target, false, false, &"trade", source, "货物成交", text)
	else:
		_add(s.economy.cycle, text, target, false, false, &"finance", "证券交易所",
			s.equity.title(target.subject) + " · 证券清算", text)
	_trim()


func quest_update(cycle: int, quest: RpgQuestState, action: String) -> void:
	var title := "%s · %s" % [action, quest.title]
	var summary := quest.description
	if quest.status == RpgQuestState.Status.COMPLETED:
		summary = quest.reward_note
	elif quest.status == RpgQuestState.Status.READY_TO_TURN_IN:
		summary = "已达到交付条件，返回启明港领取奖励。"
	else:
		summary = "%d / %d   %s" % [quest.progress, quest.target, summary]
	_add(cycle, title + " · " + summary, TabletOpenRequest.new(&"quest", &"message", String(quest.quest_id)),
		false, false, &"quest", "待办", title, summary)
	_trim()


func intel_unlocked(cycle: int, text: String) -> void:
	_add(cycle, text, TabletOpenRequest.new(&"finance", &"message", "spv"), false, false,
		&"intel", "星查查", "碎星离岸 SPV 档案已解密", "可查阅碎星自由港的股权代持关系。")
	_trim()


func sync(s: UniverseState) -> void:
	var live := {}
	for a in s.enterprise.alerts(s, EnterpriseService.ALERT_SCAN_LIMIT):
		var key := "%s/%s/%s" % [a.company, a.ship, a.status]
		var ship: ConvoyState = s.economy.fleet.ships[a.ship]
		var request := TabletOpenRequest.new(&"enterprise", &"message", a.company, a.ship, a.trip)
		if not _active.has(key):
			_active[key] = _add(
				s.economy.cycle, "%s · %s · %s" % [s.equity.title(a.company), ship.title, a.status], request, true,
				false, &"enterprise", s.equity.title(a.company), ship.title + " · " + str(a.status),
				"前往企业管理查看舰船状态和航次详情。"
			)
		_active[key].target = request
		_active[key].person = a.person
		live[key] = _active[key]
	for key in _active:
		if not live.has(key):
			_active[key].pending = false
			_active[key].target = TabletOpenRequest.new(&"enterprise", &"message")
			_active[key].summary = "经营提醒已解除。"
			_active[key].erase("person")
			changed.emit()
	_active = live
	for offer in s.enterprise.inbox:
		var text := "小胡 · 合伙邀请 #%d · %s" % [offer.id, offer.status]
		if _offers.has(offer.id):
			var old: Dictionary = _offers[offer.id]
			if old.text == text:
				continue
			old.pending = false
			old.target.page = &""
			old.summary = "邀请状态已更新 · " + str(offer.status)
		var request := TabletOpenRequest.new(&"contacts", &"message", "xiaohu")
		var pending: bool = offer.status in ["待答复", "等待靠港"]
		if pending: request.page = str(offer.id)
		_offers[offer.id] = _add(s.economy.cycle, text, request, pending, true, &"contacts",
			"小胡", "合伙邀请 #%d" % offer.id, str(offer.status) + (" · 前往联系人查看邀请" if pending else ""))
	for key in _offers.keys():
		if not s.enterprise.inbox.any(func(o: Dictionary) -> bool: return o.id == key):
			_offers[key].pending = false
			_offers[key].target.page = &""
			_offers[key].summary = "邀请已结束。"
			_offers.erase(key)
			changed.emit()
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

func region_event(cycle: int, well: StringName, company: StringName, term: int, title: String) -> void:
	var target := TabletOpenRequest.new(&"governance",&"message",String(well))
	target.well_id = well
	target.company_id = company
	target.term_id = term
	_add(cycle,title,target,false,false,&"governance","ISA 区域管理",title,"查看当前地区与有效任期")
	_trim()
