class_name StockExchange
extends RefCounted

const BASE := {"stlg":100, "qiming_commerce":80}
const SYMBOL := {"stlg":"STLG", "qiming_commerce":"QCOM"}
var prices := BASE.duplicate()
var positions: Dictionary = {}
var history: Dictionary = {}
var current: Dictionary = {}
var trades: Array[Dictionary] = []

func _init() -> void:
	for id in BASE:
		history[id] = []
		_open(id)

func _open(id: StringName) -> void:
	var p: int = prices[id]
	current[id] = {"open":p, "high":p, "low":p, "close":p, "event":""}

func mark(s: UniverseState, id: StringName, price: int, event: String = "") -> void:
	var p := clampi(price, 10, 10000)
	prices[id] = p
	var bar: Dictionary = current[id]
	bar.close = p
	bar.low = mini(bar.low, p)
	bar.high = maxi(bar.high, p)
	if not event.is_empty():
		bar.event = event
	var pos: Dictionary = positions.get(id, {})
	if pos.get("short", false) and (pos.margin + pnl(id)) * 4 <= p * pos.qty:
		order(s, id, &"cover", pos.qty)
		s.feed.post(s, EconomyEvent.new(&"margin", id, 0, "%s 空仓触发强平" % SYMBOL[id]))

func impact(s: UniverseState, event: EconomyEvent, affected: Dictionary) -> void:
	for id in BASE:
		if not affected.has(id) or event.amount == 0:
			continue
		var pct := clampf(event.amount / 60000.0, -0.025, 0.018)
		if event.kind == &"loss":
			pct = -0.10
		elif event.kind == &"shortage":
			pct = -0.03
		var change := roundi(prices[id] * pct * float(affected[id]))
		mark(s, id, prices[id] + change, event.title if event.kind != &"delivery" else "")

func close_cycle(s: UniverseState, rng: RandomNumberGenerator) -> void:
	for id in BASE:
		var p: int = prices[id]
		var move := (int(BASE[id]) - p) * 0.08 + rng.randf_range(-0.016, 0.016) * p
		mark(s, id, p + roundi(move))
		history[id].append(current[id])
		if history[id].size() > 120:
			history[id].pop_front()
		_open(id)

func pnl(id: StringName) -> int:
	if not positions.has(id):
		return 0
	var pos: Dictionary = positions[id]
	var delta: int = prices[id] * pos.qty - pos.cost
	return -delta if pos.short else delta

static func fee(value: int) -> int:
	return maxi(1, ceili(value * 0.005))

func order(s: UniverseState, id: StringName, action: StringName, qty: int) -> String:
	if not prices.has(id) or qty < 1 or qty > 10000 or action not in [&"buy",&"sell",&"short",&"cover"]:
		return "订单无效"
	var short_side := action in [&"short", &"cover"]
	var opening := action in [&"buy", &"short"]
	var pos: Dictionary = positions.get(id, {"qty":0,"cost":0,"margin":0,"short":short_side})
	if pos.short != short_side or (not opening and qty > pos.qty):
		return "持仓方向或数量不符"
	var value: int = prices[id] * qty
	var charge := fee(value)
	var cash := 0
	if opening:
		if pos.qty + qty > 10000:
			return "超过仓位上限"
		var locked := ceili(value * 0.5) if short_side else 0
		cash = -(locked if short_side else value) - charge
		if s.credits + cash < 0:
			return "可用信用点不足"
		if not short_side and not s.equity.transfer(id, "float", "player", qty):
			return "流通股不足"
		pos.qty += qty
		pos.cost += value
		pos.margin += locked
		positions[id] = pos
		if short_side:
			s.feed.post(s, EconomyEvent.new(&"short", id, 0, "自由舰长做空 %s × %d" % [SYMBOL[id], qty]))
	else:
		if not short_side and not s.equity.transfer(id, "player", "float", qty):
			return "股权不足"
		# 按数量分摊整笔成本和保证金，尾差在最后一笔结清。
		var basis := roundi(float(pos.cost) * qty / pos.qty)
		var released := roundi(float(pos.margin) * qty / pos.qty)
		cash = maxi(0, released + basis - value - charge) if short_side else value - charge
		pos.qty -= qty
		pos.cost -= basis
		pos.margin -= released
		if pos.qty == 0:
			positions.erase(id)
	s.credits += cash
	trades.push_front({"id":id,"action":action,"price":prices[id],"qty":qty,"cash":cash,"fee":charge})
	if trades.size() > 120:
		trades.pop_back()
	return "成交 %d 股 · 现金 %+d Cr · 手续费 %d" % [qty, cash, charge]
