class_name EnterpriseService
extends RefCounted

const FEE := 200
const PRICE := 1200
const CAP := 8
const FARE := 30
const WAGE := 20
const REPAIR := 400
const POLICIES := ["保守", "均衡", "激进"]
const RISKS := [30, 20, 10]
const RETAIN := [2.0, 1.5, 1.0]
const CANDIDATES := ["lingyin", "ajiu", "bailu", "xiaohu"]
var offer := {}
var inbox: Array[Dictionary] = []
var founded := ""
var _number := 0
var _vessel := 0
var _message := 0
var _ticket := 0
var _used := {}
var _sample := 0

func setup(s: UniverseState) -> void:
	s.ledger.open("escrow")
	for id in s.equity.companies:
		s.ledger.open(id)
	for ship: ConvoyState in s.economy.fleet.ships.values():
		s.ledger.external(ship.company, 5000, "开局经营金", ship.id)
	for id in ["player","xiaohu","xingjian","lingyin","bailu","ajiu"]:
		var p := PersonState.new(id, s.equity.title(id), int({"xiaohu":75,"lingyin":20,"ajiu":85}.get(id, 50)))
		s.people[id] = p
		if id != "player":
			s.ledger.open(id)
	s.people.player.job = "舰长"
	s.people.xingjian.job = "创始人"
	s.people.xingjian.employer = "startup"
	var hu: PersonState = s.people.xiaohu
	hu.ambition = 85
	hu.social = 65
	hu.job = "船长"
	hu.employer = "stlg"
	hu.vessel = "express1"
	s.economy.fleet.ships.express1.captain = hu.id
	s.ledger.external(hu.id, 1900, "初始储蓄")

func introduce(s: UniverseState) -> void:
	var hu: PersonState = s.people.xiaohu
	if not hu.known:
		hu.known = true
		s.knowledge_changed.emit()
		hu.health_of_relation = 10
		hu.note("小红向我提过你，你好，舰长！")
		s.market_changed.emit()

func cooperate(s: UniverseState) -> void:
	var hu: PersonState = s.people.xiaohu
	if hu.known and not hu.willing:
		hu.willing = true
		hu.health_of_relation += 10
		hu.note("已收到你的合作意向。")
		s.market_changed.emit()

func quote(s: UniverseState) -> Dictionary:
	_ticket += 1
	return {"id":_ticket, "until":s.economy.cycle + 2}

func _claim(s: UniverseState, actor: String, q: Dictionary) -> bool:
	var seq := int(q.get("id", 0))
	if seq <= int(_used.get(actor, 0)) or seq > _ticket or s.economy.cycle > int(q.get("until",-1)):
		return false
	_used[actor] = seq
	return true

func _fail(reason: String) -> Dictionary:
	return {"ok":false, "code":"rejected", "reason":reason}

func _ok(s: UniverseState, id: String, reason: String) -> Dictionary:
	s.market_changed.emit()
	return {"ok":true, "code":"ok", "id":id, "reason":reason}

func register(s: UniverseState, actor: String, title: String, capital: int, q: Dictionary) -> Dictionary:
	if actor != "player" or not _claim(s, actor, q):
		return _fail("登记请求重复或已过期")
	return _found(s, actor, title, capital, 0)

func _found(s: UniverseState, actor: String, title: String, capital: int, partner: int) -> Dictionary:
	if title.contains("\n") or title.contains("\r") or title.contains("\t"):
		return _fail("名称不能包含控制字符")
	title = title.strip_edges()
	if title.is_empty() or title.length() > 24 or title.to_lower() in ["isa","icb","unknown","星际管理局","星际中央银行","未披露代持"]:
		return _fail("请输入 1～24 字的非保留名称")
	for key in EquityGraph.NAMES.keys() + s.equity.companies.keys():
		var label: String = EquityGraph.NAMES.get(key, s.equity.title(key))
		if label.nocasecmp_to(title) == 0 or str(key).nocasecmp_to(title) == 0:
			return _fail("名称已被使用")
	if capital < 0 or capital > AccountLedger.LIMIT or partner < 0 or partner > AccountLedger.LIMIT or (partner > 0 and (actor == "player" or capital == 0)):
		return _fail("出资无效")
	if s.ledger.cash(actor) < capital + FEE:
		return _fail("创始人还缺 %d Cr" % (capital + FEE - s.ledger.cash(actor)))
	var id := "isa_%06d" % (_number + 1)
	var rows := [[actor, "sys:ISA", FEE, "登记费", id]]
	if capital > 0:
		rows.append([actor, id, capital, "股本", id])
	if partner > 0:
		rows.append(["player", id, partner, "合伙出资", id])
	if not s.ledger.batch(rows, id):
		return _fail("出资不足，未扣款")
	_number += 1
	var co := CompanyState.new(id, title)
	co.managed = true
	co.manager = actor
	co.contributed[actor] = capital
	s.equity.companies[id] = co
	s.knowledge_changed.emit()
	var row := {}
	row[actor] = EquityGraph.TOTAL
	if partner > 0:
		row[actor] = EquityGraph.TOTAL * capital / (capital + partner)
		row.player = EquityGraph.TOTAL - row[actor]
		co.contributed.player = partner
	s.equity.owners[id] = row
	s.equity.invalidate()
	if actor == "xiaohu":
		founded = id
		var hu: PersonState = s.people.xiaohu
		s.economy.fleet.ships[hu.vessel].captain = ""
		hu.vessel = ""
		hu.employer = id
		hu.job = "经理"
		co.policy = 2
	s.push_news("ISA 登记", title + " 已成立", "创始人：" + s.equity.title(actor), {"company":id})
	return _ok(s, id, "企业登记成功")

func assets(s: UniverseState, id: String) -> Array[ConvoyState]:
	var result: Array[ConvoyState] = []
	for c: ConvoyState in s.economy.fleet.ships.values():
		if c.company == id:
			result.append(c)
	return result

func company(s: UniverseState, id: String) -> CompanyState:
	var co: CompanyState = s.equity.companies.get(id)
	return co if co and co.managed else null

func authorized(s: UniverseState, id: String) -> bool:
	var co := company(s, id)
	return co != null and (co.manager == "player" or s.equity.owners[id].get("player", 0) >= EquityGraph.TOTAL / 2)

func can_manage(s: UniverseState) -> bool:
	for id in s.equity.investments("player"):
		if authorized(s, id):
			return true
	return false

func buy_ship(s: UniverseState, actor: String, id: String, well: String, q: Dictionary) -> Dictionary:
	var co := company(s, id)
	if not co or actor.is_empty() or co.manager != actor or not _claim(s, actor, q):
		return _fail("无购船权限或报价已过期")
	if not s.wells.has(well) or not s.markets.has(s.wells[well].station_id):
		return _fail("交付井无站点")
	if assets(s, id).size() >= 3:
		return _fail("已达三艘上限")
	var key := "carrier_%06d" % (_vessel + 1)
	if s.economy.fleet.ships.has(key) or not s.ledger.external(id, -PRICE, "标准商船", key):
		return _fail("公司还缺 %d Cr" % (PRICE - s.ledger.cash(id)))
	_vessel += 1
	s.economy.fleet.add(s, key, "货运 %06d" % _vessel, id, well, CAP)
	s.economy.fleet.ships[key].ready_cycle = s.economy.cycle + 1
	co.stats.ships += 1
	co.status = "待派单"
	return _ok(s, key, "货船已交付")

func top_up(s: UniverseState, actor: String, id: String, amount: int, q: Dictionary) -> Dictionary:
	var co := company(s, id)
	if not co or actor != "player" or not s.equity.owners[id].has(actor) or not _claim(s, actor, q):
		return _fail("非直接股东或确认已失效")
	if amount <= 0 or amount > 100000000:
		return _fail("请输入有效补资额")
	var rows := []
	var portions := {}
	for holder in s.equity.owners[id]:
		var exact: float = amount * s.equity.owners[id][holder] / EquityGraph.TOTAL
		var part := roundi(exact)
		if absf(exact - part) > 0.000001 or part <= 0:
			return _fail("请调整金额，按持股比例整分")
		if holder != actor and (s.ledger.cash(id) >= reserve(s, co) or s.ledger.cash(holder) < part + 200):
			return _fail("合伙人拒绝：无周转缺口或储蓄不足")
		portions[holder] = part
		rows.append([holder, id, part, "同比补资", id])
	if not s.ledger.batch(rows):
		return _fail("出资账户不足")
	for holder in portions:
		co.contributed[holder] += portions[holder]
	return _ok(s, id, "补资到账")

func appoint(s: UniverseState, actor: String, id: String, person: String) -> Dictionary:
	var co := company(s, id)
	if not co or (person != "player" and person not in CANDIDATES):
		return _fail("无效人选")
	if co.manager == person:
		return _fail("已任职")
	var units := float(s.equity.owners[id].get(actor, 0))
	if units < EquityGraph.TOTAL / 2:
		return _fail("无任免权")
	var p: PersonState = s.people[person]
	if person != "player" and (p.job != "待聘" or p.employer != ""):
		return _fail("岗位冲突")
	if units == EquityGraph.TOTAL / 2:
		co.votes[actor] = person
		for holder in s.equity.owners[id]:
			if co.votes.get(holder) != person:
				return _fail("已登记意向，等待另一半股东同意")
	co.votes.clear()
	if co.manager not in ["","player"]:
		var old: PersonState = s.people[co.manager]
		old.employer = ""
		old.job = "待聘"
	co.manager = person
	if person != "player":
		p.employer = id
		p.known = true
		s.knowledge_changed.emit()
		p.job = "经理"
		co.policy = 0 if p.risk < 35 else (2 if p.risk > 65 else 1)
	return _ok(s, id, "经理已更新")

func policy(s: UniverseState, actor: String, id: String, mode: int, allowed: bool) -> Dictionary:
	var co := company(s, id)
	if not co or co.manager != actor or actor.is_empty() or mode not in [0,1,2]:
		return _fail("经理权限或方针无效")
	co.policy = mode
	co.expansion = allowed
	return _ok(s, id, "方针已更新")

func reserve(s: UniverseState, co: CompanyState) -> int:
	var ships := assets(s, co.id)
	var result := ceili(working_capital(s, co.policy) * float(RETAIN[co.policy]))
	if ships.is_empty():
		result += PRICE
	for ship in ships:
		if ship.waiting_repair:
			result += REPAIR
	return result

func distributable(s: UniverseState, co: CompanyState) -> int:
	if s.economy.cycle - co.last_dividend < 10:
		return 0
	return maxi(0, mini(co.realized - co.paid, s.ledger.cash(co.id) - reserve(s, co)))

func distribute(s: UniverseState, actor: String, id: String, amount: int, q: Dictionary) -> Dictionary:
	var co := company(s, id)
	if not co or co.manager != actor or actor.is_empty() or not _claim(s, actor, q):
		return _fail("经理权限或报价已失效")
	if amount <= 0 or amount > distributable(s, co):
		return _fail("超出本周期可分配盈余")
	var parts := {}
	var fractions := {}
	var left := amount
	for holder in s.equity.owners[id]:
		if not s.ledger.balances.has(holder):
			return _fail("股东账户不存在")
		var exact: float = amount * s.equity.owners[id][holder] / EquityGraph.TOTAL
		parts[holder] = floori(exact)
		fractions[holder] = exact - floori(exact)
		left -= int(parts[holder])
	var ids := parts.keys()
	ids.sort_custom(func(a, b): return str(a) < str(b) if is_equal_approx(fractions[a], fractions[b]) else fractions[a] > fractions[b])
	if left < 0 or left > ids.size():
		return _fail("股权行异常")
	for i in left:
		parts[ids[i]] += 1
	var rows := []
	for holder in ids:
		if parts[holder] > 0:
			rows.append([id, holder, parts[holder], "股息", id])
	if not s.ledger.batch(rows):
		return _fail("分红未入账")
	co.last_dividend = s.economy.cycle
	co.paid += amount
	for holder in ids:
		co.payouts[holder] = int(co.payouts.get(holder, 0)) + int(parts[holder])
	return _ok(s, id, "已按直接持股分红")

func working_capital(s: UniverseState, mode: int) -> int:
	var route := FreightRoutes.opportunity(s, RISKS[mode])
	return maxi(800, int(route.get("cost",0)) + FARE)

func _prospect(s: UniverseState) -> Dictionary:
	var hu: PersonState = s.people.xiaohu
	var ship: ConvoyState = s.economy.fleet.ships.express1
	if not founded.is_empty() or hu.vessel != ship.id or hu.employer != "stlg" or ship.captain != hu.id or hu.job != "船长" or hu.ambition < 60 or ship.history.size() < 3:
		return {}
	var sample := ship.history.slice(0,5)
	var total := 0
	for row in sample:
		total += int(row.net)
	if total <= sample.size() * (WAGE + 100 - hu.risk):
		return {}
	var route := FreightRoutes.opportunity(s, RISKS[2])
	if route.is_empty():
		return {}
	var budget := PRICE + maxi(800, int(route.cost) + FARE)
	var own := mini(budget, s.ledger.cash(hu.id) - FEE)
	if own <= 0:
		return {}
	return {"own":own, "partner":budget-own, "well":route.origin}

func _close_offer(s: UniverseState, result: String) -> void:
	offer.status = result
	s.people.xiaohu.note(result)
	s.people.xiaohu.next_review = s.economy.cycle + (12 if result == "已拒绝" else 1)
	s.market_changed.emit()

func pending() -> bool:
	return offer.get("status","") in ["待答复","等待靠港"]

func answer(s: UniverseState, actor: String, request: int, accept: bool) -> Dictionary:
	if actor != "player" or offer.get("id",-1) != request or offer.get("status","") != "待答复":
		return _fail("无效或重复回复")
	if s.economy.cycle >= offer.until:
		_close_offer(s,"已过期")
		return _fail("邀约已过期")
	if not accept:
		_close_offer(s,"已拒绝")
		return _ok(s,"xiaohu","已拒绝")
	if s.economy.fleet.ships.express1.phase != ConvoyState.Phase.DOCKED:
		offer.status = "等待靠港"
		return _ok(s,"xiaohu","待靠港复核，暂未扣款")
	return _accept(s)

func _accept(s: UniverseState) -> Dictionary:
	var plan := _prospect(s)
	# 航行中新领取的工资留在个人账户。只要原报价仍可履行，不改变任何一方出资。
	if not s.people.xiaohu.willing or not s.people.xiaohu.known or plan.is_empty() or plan.partner + plan.own > offer.partner + offer.own or s.ledger.cash("xiaohu") < offer.own + FEE or s.credits < offer.partner:
		_close_offer(s,"条件变化")
		return _fail("资金或报价变化，请等待重新邀约")
	plan.own = offer.own
	plan.partner = offer.partner
	offer.status = "已接受"
	var result := _launch(s, plan)
	if result.ok:
		offer.company = result.id
	else:
		_close_offer(s,"条件变化")
	return result

func _launch(s: UniverseState, plan: Dictionary) -> Dictionary:
	var label := "小胡货运"
	var serial := 0
	while not s.equity.directory(label).is_empty():
		serial += 1
		label = "小胡货运 %d" % serial
	var result := _found(s,"xiaohu",label,plan.own,plan.partner)
	if result.ok:
		var purchase := buy_ship(s, "xiaohu", founded, plan.well, quote(s))
		s.people.xiaohu.note("开业：" + label + " · " + purchase.reason)
	return result

func consider(s: UniverseState) -> void:
	var hu: PersonState = s.people.xiaohu
	var ship: ConvoyState = s.economy.fleet.ships.express1
	if founded != "" or ship.phase != ConvoyState.Phase.DOCKED or hu.vessel != ship.id:
		return
	if pending():
		if s.economy.cycle >= offer.until:
			_close_offer(s,"已过期")
		elif offer.status == "等待靠港":
			_accept(s)
		return
	if s.economy.cycle < hu.next_review or _sample == ship.trip:
		return
	_sample = ship.trip
	var plan := _prospect(s)
	if plan.is_empty():
		hu.note("继续受雇：样本不足、风险过高或无盈利货源")
	elif plan.partner == 0:
		_launch(s, plan)
	elif hu.known and hu.willing and hu.health_of_relation + hu.social >= 80:
		_message += 1
		offer = plan.merged({"id":_message,"until":s.economy.cycle+8,"status":"待答复","founder":"xiaohu","recipient":"player"})
		inbox.push_front(offer)
		if inbox.size() > 10:
			inbox.pop_back()
		hu.note("有一份新合伙邀约")
	else:
		hu.note("储蓄尚不足，继续受雇")

func review(s: UniverseState) -> void:
	if pending() and s.economy.cycle >= offer.until:
		_close_offer(s,"已过期")
	var ids := s.equity.companies.keys()
	ids.sort()
	for id in ids:
		var co := company(s,id)
		if not co:
			continue
		if co.votes.get("player","") != "" and s.equity.owners[id].get("xiaohu",0) == EquityGraph.TOTAL / 2:
			# 平股企业的合伙人独立确认，不把首位股东意向当作双方同意。
			var candidate: String = co.votes.player
			if candidate == "player" or s.people[candidate].job == "待聘":
				appoint(s,"xiaohu",id,candidate)
				continue
		if co.manager in ["","player"]:
			continue
		var fleet := assets(s,id)
		var can_expand: bool = co.expansion and co.completed.size() >= 3 and co.completed.min() > 0
		for ship in fleet:
			if ship.phase == ConvoyState.Phase.REBUILD:
				can_expand = false
		if (fleet.is_empty() or can_expand) and fleet.size() < 3 and co.last_expansion != s.economy.cycle:
			var route := FreightRoutes.opportunity(s, RISKS[co.policy])
			var budget := PRICE + working_capital(s, co.policy)
			if not fleet.is_empty():
				budget += reserve(s, co)
			if not route.is_empty() and s.ledger.cash(id) >= budget:
				co.last_expansion = s.economy.cycle
				buy_ship(s, co.manager, id, route.origin, quote(s))
		var amount := floori(distributable(s, co) * 0.3)
		if amount > 0:
			distribute(s, co.manager, id, amount, quote(s))

## 桌面计数、消息中心和企业列表共用这一上限，避免「7 项提醒」旁边只画出 6 条。
const ALERT_SCAN_LIMIT := 2147483647

## 摘要只包含玩家有管理/任免权的企业。同一艘船只给出一条当前异常。
## 不传 limit 时只取前 6 条，供短预览使用。
func alerts(s: UniverseState, limit: int = 6) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if limit <= 0:
		return result
	for id in s.equity.investments("player"):
		if not authorized(s, id):
			continue
		var co := company(s, id)
		for vessel in assets(s, id):
			if not vessel.waiting_repair and vessel.status not in ["缺周转金", "结算失败", "经理缺位"]:
				continue
			var person := String(vessel.captain if not vessel.captain.is_empty() else co.manager)
			var last := int(vessel.history.front().trip) if not vessel.history.is_empty() else -1
			result.append({"company":id, "ship":vessel.id, "trip":last, "person":person, "status":vessel.status})
			if result.size() >= limit:
				return result
	return result
