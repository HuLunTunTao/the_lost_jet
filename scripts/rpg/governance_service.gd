class_name GovernanceService
extends RefCounted

const SETUP: RegionalSetup = preload("res://resource/rpg/regional_setup.tres")
const RIM := &"shattered_rim"
const FALLBACK := &"shattered_freeport"
const INITIAL_TERM := 30
const TERM_LENGTH := 120
const WINDOW := 10
const PRICE := 300
const SHARE := 3000
const OPENING_CASH := 60
const COST := [0, 2, 5]
const TAX_LIMIT := 800
const SERVICE := ["节约", "标准", "充足"]
const GOALS := [100, 300, 500]
const NEUTRAL := preload("res://resource/ui/starmap/badges/neutral.svg")
const FREEPORT := preload("res://resource/ui/starmap/badges/shattered_freeport.svg")

var regions: Dictionary = {}
var governments: Dictionary = {}
var _company_profiles: Dictionary = {}
var _request_id := 0
var _quotes: Dictionary = {}
var tax_enabled := true

func setup(s: UniverseState) -> void:
	for i in SETUP.governments.size():
		var profile := SETUP.governments[i]
		var officer := StringName("administration_" + String(profile.id))
		var person := PersonState.new(officer, "温岚" if i == 0 else "闻铸", 50)
		person.known = true
		person.job = "行政负责人"
		s.people[officer] = person
		s.factions[profile.id] = profile
		governments[profile.id] = GovernmentState.new(profile, officer)
	for id in SETUP.regional_rules:
		if not s.wells.has(id):
			continue
		var rule: Array = SETUP.regional_rules[id]
		var r := RegionalState.new(id, rule[0], rule[1])
		if id == RIM:
			r.kind = RegionalState.Authority.CHARTER
			r.deadline = INITIAL_TERM
			r.share_bps = SHARE
		s.ledger.open(r.treasury)
		s.ledger.external(r.treasury, OPENING_CASH, "ISA 初期地方拨款", id)
		r.open_period(0, s.ledger.cash(r.treasury))
		regions[id] = r

func region(id: StringName) -> RegionalState:
	return regions.get(id) as RegionalState

func profile(s: UniverseState, id: StringName) -> WellFactionDef:
	var r := region(id)
	if not r:
		return null
	if r.kind == RegionalState.Authority.GOVERNMENT:
		return s.factions.get(r.holder) as WellFactionDef
	if not _company_profiles.has(r.holder):
		var data := WellFactionDef.new()
		data.id = r.holder
		data.display_name = s.equity.title(r.holder)
		data.badge = FREEPORT if r.holder == FALLBACK else NEUTRAL
		data.color = Color("#e7b96a")
		data.summary = "ISA 授权企业特许"
		_company_profiles[r.holder] = data
	return _company_profiles[r.holder]

func holder_ref(id: StringName) -> String:
	var r := region(id)
	if not r:
		return ""
	return KnowledgeRef.key("company" if r.kind == RegionalState.Authority.CHARTER else "faction", r.holder)

func treasury_balance(s: UniverseState, id: StringName) -> int:
	var r := region(id)
	return s.ledger.cash(r.treasury) if r else 0

func government_balance(s: UniverseState, id: StringName) -> int:
	var balance := 0
	for r: RegionalState in regions.values():
		if r.kind == RegionalState.Authority.GOVERNMENT and r.holder == id:
			balance += s.ledger.cash(r.treasury)
	return balance

func basis_points(id: StringName) -> int:
	var r := region(id)
	return r.tax_bps if r and tax_enabled else 0

## 先折算整万、再算余数，整单四舍五入；避免按件或浮点小数重复舍入。
@warning_ignore("integer_division")
static func portion(amount: int, bps: int, rounded := false) -> int:
	return amount / 10000 * bps + ((amount % 10000) * bps + (5000 if rounded else 0)) / 10000

func quote_sale(s: UniverseState, id: StringName, gross: int) -> RegionalSaleQuote:
	var result := RegionalSaleQuote.new()
	result.well = id
	if not s.wells.has(id) or gross < 0 or gross > AccountLedger.LIMIT:
		return result
	result.ok = true
	result.gross = gross
	result.net = gross
	var r := region(id)
	if not r:
		return result
	result.treasury = r.treasury
	result.holder = r.holder
	result.term = r.term
	result.version = r.version
	result.rate = basis_points(id)
	result.tax = portion(gross,result.rate,true)
	result.net = gross - result.tax
	result.share = portion(result.tax,r.share_bps) if r.kind == RegionalState.Authority.CHARTER else 0
	result.retained = result.tax - result.share
	return result

func append_payment(rows: Array, quote: RegionalSaleQuote, station: StringName, seller: StringName, ref: String, reason: String) -> void:
	var source := "sys:" + String(station)
	if quote.net > 0:
		rows.append([source, seller, quote.net, reason, ref])
	if quote.retained > 0:
		rows.append([source, quote.treasury, quote.retained, "商品税 · 地方留存", ref])
	if quote.share > 0:
		rows.append([source, quote.holder, quote.share, "商品税 · 特许分成", ref])

## 仅在账本、库存与货舱付款完成后调用一次。
func record_sale(s: UniverseState, quote: RegionalSaleQuote, quantity: int, convoy: bool) -> void:
	var r := region(quote.well)
	if not r:
		return
	r.activity.sales += 1
	r.activity.units += quantity
	r.activity.arrivals += int(convoy)
	r.activity.gross += quote.gross
	r.activity.tax += quote.tax
	r.activity.share += quote.share
	r.activity.retained += quote.retained
	if quote.share > 0:
		_service_profit(s, quote.holder, quote.share)

func _service_profit(s: UniverseState, company: StringName, amount: int) -> void:
	var co: CompanyState = s.equity.companies.get(company)
	if co:
		co.realized += amount
		s.equity.settle(company, amount) # 不触发试航、发货或行情事件。

func is_open(r: RegionalState, cycle: int) -> bool:
	return r and r.well == RIM and r.deadline >= 0 and cycle >= r.deadline - WINDOW and cycle < r.deadline

func majority(s: UniverseState, id: StringName) -> bool:
	return float(s.equity.owners.get(id,{}).get("player",0.0)) > EquityGraph.TOTAL * 0.5

func qualification(s: UniverseState, id: StringName) -> Dictionary:
	var co := s.enterprise.company(s, id)
	if not co or not s.equity.owners[id].has("player"):
		return {}
	var fleet := s.enterprise.assets(s, id)
	var ships := fleet.filter(func(ship: ConvoyState) -> bool: return not ship.waiting_repair and ship.phase != ConvoyState.Phase.REBUILD).size()
	var trips: int = co.stats.deliveries
	var balance := s.ledger.cash(id)
	var reserve := s.enterprise.reserve(s, co)
	var enough := balance >= PRICE + reserve
	var control := majority(s, id)
	var ready := bool(ships > 0 and trips >= 3 and enough and control and not co.manager.is_empty())
	return {"id":id,"control":control,"ships":ships,"trips":trips,"cash":balance,
		"reserve":reserve,"shortfall":maxi(0,PRICE+reserve-balance),"ok":ready}

func _failure(reason: String) -> Dictionary:
	return {"ok":false,"reason":reason}

func _success(reason: String) -> Dictionary:
	return {"ok":true,"reason":reason}

func charter_quote(s: UniverseState, id: StringName, company: StringName) -> Dictionary:
	var r := region(id)
	if not is_open(r,s.economy.cycle):
		return _failure("本任期的申请窗口尚未开放或已经关闭")
	if not r.reservation.is_empty():
		return _failure("下一任已经预约")
	var q := qualification(s, company)
	if q.is_empty() or not q.ok:
		return _failure("需要直属过半持股、在营货船、三次载货交付及足够周转资金")
	_request_id += 1
	var quote := {"ok":true,"well":id,"company":company,"term":r.term,"start":r.deadline,
		"end":r.deadline+TERM_LENGTH,"fee":PRICE,"share":SHARE,"serial":_request_id}
	_quotes[company] = quote.duplicate(true)
	return quote

func reserve_charter(s: UniverseState, request: Dictionary) -> Dictionary:
	var company := StringName(request.get("company",""))
	if not _quotes.has(company) or request != _quotes[company]:
		return _failure("报价无效或已使用，请重新预览")
	_quotes.erase(company)
	var r := region(request.well)
	if not is_open(r,s.economy.cycle) or r.term != request.term or not r.reservation.is_empty():
		return _failure("任期或名额已经变化")
	var q := qualification(s, company)
	if q.is_empty() or not q.ok:
		return _failure("资格或余额已变化，请核对")
	if not s.ledger.external(company,-PRICE,"ISA 特许费",_term_ref(r)):
		return _failure("付款失败，未预约")
	_service_profit(s, company,-PRICE)
	r.reservation = {"company":company,"fee":PRICE,"ref":_term_ref(r)}
	_notice(s,r,"已预约下一任特许",company,r.term+1)
	s.market_changed.emit()
	return _success("已预约，须等现任届满后接管")

func _term_ref(r: RegionalState) -> String:
	return "%s/%d" % [r.well,r.term]

func _restore_fee(s: UniverseState, r: RegionalState) -> bool:
	if r.reservation.is_empty():
		return true
	var booked := r.reservation
	if not s.ledger.external(booked.company,booked.fee,"ISA 特许退款",booked.ref):
		return false
	_service_profit(s,booked.company,booked.fee)
	r.reservation = {}
	_notice(s,r,"提前移交 · 特许费已退款",booked.company,r.term)
	return true

## 只供剧情/诊断的 ISA 受控交接；失败不改任期、不遗失退款。
func force_transfer(s: UniverseState, id: StringName, to: StringName) -> bool:
	var r := region(id)
	if not r or (not s.factions.has(to) and not s.equity.visible(to)):
		return false
	var as_company := s.equity.companies.has(to)
	if as_company and (id != RIM or not s.ledger.balances.has(to)):
		return false
	if not as_company and not s.factions.has(to):
		return false
	if not _restore_fee(s,r):
		return false
	_transition(s,r,to,as_company)
	s.market_changed.emit()
	return true

func _transition(s: UniverseState, r: RegionalState, to: StringName, as_company: bool) -> void:
	var previous := r.holder
	r.terms.push_front({"holder":previous,"start":r.start,"end":s.economy.cycle,"term":r.term})
	if r.terms.size() > 24:
		r.terms.pop_back()
	r.term += 1
	r.version += 1
	r.mandate += 1
	r.holder = to
	r.kind = RegionalState.Authority.CHARTER if as_company else RegionalState.Authority.GOVERNMENT
	r.start = s.economy.cycle
	r.deadline = s.economy.cycle + TERM_LENGTH if as_company else -1
	r.share_bps = SHARE if as_company else 0
	r.pending = {}
	r.reservation = {}
	r.administrator = &""
	r.assigning_manager = &""
	r.note = "任期交接；延续已生效政策"
	# 与所有权和主站公司完全独立。旧持有者也收到回收提示。
	_notice(s,r,"区域已交接",previous,r.term-1)
	s.well_changed.emit(r.well,UniverseState.Change.INFO)

func director_valid(s: UniverseState, r: RegionalState) -> bool:
	var co := s.enterprise.company(s,r.holder)
	var p: PersonState = s.people.get(r.administrator)
	return co != null and not co.manager.is_empty() and co.manager == r.assigning_manager and p != null and p.job == "待聘" and p.employer.is_empty()

func can_manage(s: UniverseState, r: RegionalState, actor: StringName = &"player") -> bool:
	if not r:
		return false
	if r.kind == RegionalState.Authority.GOVERNMENT:
		var government: GovernmentState = governments.get(r.holder)
		return government != null and actor == government.executive
	if s.economy.cycle >= r.deadline:
		return false
	var co := s.enterprise.company(s,r.holder)
	return co != null and not actor.is_empty() and (co.manager == actor or (r.administrator == actor and director_valid(s,r)))

func has_assignment(person: StringName) -> bool:
	for r: RegionalState in regions.values():
		if not person.is_empty() and r.administrator == person:
			return true
	return false

func delegates(s: UniverseState, r: RegionalState) -> Array[String]:
	var list: Array[String] = []
	for id in s.enterprise.manager_roster(s):
		var candidate: PersonState = s.people[id]
		var occupied := false
		for other: RegionalState in regions.values():
			if other != r and other.administrator == id:
				occupied = true
		if candidate.job == "待聘" and candidate.employer.is_empty() and not occupied:
			list.append(id)
	return list

func assign(s: UniverseState, id: StringName, term: int, representative: StringName, strategy: int) -> Dictionary:
	var r := region(id)
	if not r or r.kind != RegionalState.Authority.CHARTER or r.term != term or not majority(s,r.holder) or s.economy.cycle >= r.deadline:
		return _failure("只有本任期持股过半方可任免")
	if strategy < 0 or strategy > 2:
		return _failure("方针无效")
	if representative != &"" and not delegates(s,r).has(String(representative)):
		return _failure("候选人的岗位已变化")
	var co := s.enterprise.company(s,r.holder)
	if not co or co.manager.is_empty():
		return _failure("企业经理缺位")
	r.administrator = representative
	r.assigning_manager = co.manager
	r.strategy = strategy
	r.mandate += 1
	r.version += 1
	r.pending = {}
	r.note = "恢复企业亲管" if representative.is_empty() else "已委派 · 等待首轮营业数据"
	_notice(s,r,r.note,r.holder,r.term)
	s.market_changed.emit()
	return _success(r.note)

func manager_changed(s: UniverseState, id: StringName) -> void:
	for r: RegionalState in regions.values():
		if r.holder == id and r.kind == RegionalState.Authority.CHARTER:
			r.administrator = &""
			r.assigning_manager = &""
			r.version += 1
			r.mandate += 1
			r.pending = {}
			r.note = "经理变更，旧授权及草案已撤销"
			_notice(s,r,r.note,id,r.term)

func policy(s: UniverseState, id: StringName, actor: StringName, term: int, version: int, bps: int, budget: int) -> Dictionary:
	var r := region(id)
	if not r or not can_manage(s,r,actor) or r.term != term or r.version != version:
		return _failure("权限、任期或报价已改变")
	if r.deadline >= 0 and s.economy.cycle+1 >= r.deadline:
		return _failure("本任期已没有可生效周期")
	if bps < 0 or bps > TAX_LIMIT or bps % 100 != 0 or budget < 0 or budget >= COST.size():
		return _failure("政策范围无效")
	if not r.pending.is_empty() and r.pending.actor != actor:
		return _failure("已有另一名获权人提交的待生效政策")
	r.version += 1
	r.pending = {"actor":actor,"rate":bps,"service":budget,"cycle":s.economy.cycle+1,
		"term":r.term,"mandate":r.mandate}
	return _success("政策已排程，下周期生效")

func _notice(s: UniverseState, r: RegionalState, title: String, company: StringName, requested_term: int) -> void:
	s.tablet.messages.region_event(s.economy.cycle,r.well,company,requested_term,title)

func close_period(s: UniverseState) -> void:
	for r: RegionalState in regions.values():
		var actual := r.service
		var before := s.ledger.cash(r.treasury)
		while actual > 0 and COST[actual] > before:
			actual -= 1
		if actual > 0 and not s.ledger.external(r.treasury,-COST[actual],"公共安保",_term_ref(r)):
			actual = 0
		if actual == 2:
			r.strong = mini(5,r.strong+1)
			r.weak = 0
		else:
			r.weak = mini(5,r.weak+1)
			r.strong = 0
		var next := r.improvement
		if r.strong >= 5: next = 1
		if r.weak >= 5: next = 0
		var dirty := next != r.improvement
		r.improvement = next
		r.activity.actual = actual
		r.activity.cost = COST[actual]
		r.activity.closing = s.ledger.cash(r.treasury)
		r.periods.push_back(r.activity)
		if r.periods.size() > 60:
			r.periods.pop_front()
		if dirty:
			s.well_changed.emit(r.well, UniverseState.Change.INFO)

func begin_period(s: UniverseState) -> void:
	var cycle := s.economy.cycle
	for r: RegionalState in regions.values():
		if r.deadline == cycle:
			_transition(s,r,r.reservation.get("company",FALLBACK),true)
		if r.deadline >= 0 and cycle == r.deadline-WINDOW:
			_notice(s,r,"下一任特许开放申请",r.holder,r.term)
		if r.administrator != &"" and not director_valid(s,r):
			manager_changed(s,r.holder)
		if not r.pending.is_empty() and r.pending.cycle <= cycle:
			var next := r.pending
			r.pending = {}
			if next.term == r.term and next.mandate == r.mandate and can_manage(s,r,next.actor):
				r.tax_bps = next.rate
				r.service = next.service
				r.version += 1
				_notice(s,r,"区域政策已生效",r.holder,r.term)
		r.open_period(cycle,s.ledger.cash(r.treasury))
		if cycle % 5 == 0 and r.administrator != &"" and director_valid(s,r):
			_review(s,r)

func _review(s: UniverseState, r: RegionalState) -> void:
	var recent := r.periods.slice(-5)
	var income := 0
	var gross := 0
	for row in recent:
		income += int(row.retained)
		gross += int(row.gross)
	if gross == 0 or recent.is_empty():
		r.note = "近五期无成交；维持现行政策"
		return
	var next := r.service
	var available := mini(floori(float(s.ledger.cash(r.treasury))/5.0),floori(float(income)/recent.size()))
	if next < 2 and available >= COST[next+1]:
		next += 1
	elif next > 0 and available < COST[next]:
		next -= 1
	var target: int = GOALS[r.strategy]
	if target == r.tax_bps and next == r.service:
		r.note = "现行税率与服务水平满足方针"
		return
	var result := policy(s,r.well,r.administrator,r.term,r.version,target,next)
	r.note = "近五期公共留存 %d Cr；已按方针排程" % income if result.ok else result.reason

func transactions(s: UniverseState, r: RegionalState, offset: int, kind: int = 0) -> Array:
	if not can_manage(s,r):
		return []
	var rows: Array = s.ledger.history.get(r.treasury, [])
	if kind != 0:
		rows = rows.filter(func(row: Dictionary) -> bool: return (row.dst == r.treasury) == (kind == 1))
	return rows.slice(maxi(0,offset)*12,maxi(0,offset)*12+12)
