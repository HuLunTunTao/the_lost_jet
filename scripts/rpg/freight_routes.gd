class_name FreightRoutes
extends RefCounted

## 船厂交付、调度与选井共用同一市场条件。二级站点不是企业货运主站。
static func market_at(s: UniverseState, id: StringName) -> StationMarketState:
	var well := s.get_well(id)
	if not well:
		return null
	var station := s.station_in(id, well.station_id)
	if not station or not station.dockable:
		return null
	return s.market_for(station.station_id)

## 只读试算；风险只选路，不进账。按单件累积，避免创建整张阶梯价表。
static func best(s: UniverseState, origin: StringName, cap: int, cash: int, risk: int, cheapest := false,
		only_destination: StringName = &"") -> Dictionary:
	var market := market_at(s, origin)
	if not market or cash <= EnterpriseService.FARE:
		return {}
	var from_well := s.get_well(origin)
	var route := {}
	for dest in from_well.connected_wells:
		if only_destination != &"" and dest != only_destination:
			continue
		var target := market_at(s, dest)
		if not target:
			continue
		var next := _edge(s, market, target, origin, dest, cap, cash, risk, cheapest)
		if not next.is_empty() and (route.is_empty() or (next.cost < route.cost if cheapest else next.score > route.score)):
			route = next
	return route

static func _edge(s: UniverseState, from_market: StationMarketState, to_market: StationMarketState,
		origin: StringName, dest: StringName, cap: int, cash: int, risk: int, cheapest: bool) -> Dictionary:
	var route := {}
	var high := 0
	var minimum := AccountLedger.LIMIT
	var fee := EnterpriseService.FARE + s.get_well_danger(dest) * risk
	var rate := s.governance.basis_points(dest)
	for cid in s.commodities:
		if not to_market.has_commodity(cid):
			continue
		var reserve_qty := 4 if cid == &"fusion_cell" and origin == &"red_iron_belt" else 0
		var stock := from_market.stock_of(cid)
		var target_stock := to_market.stock_of(cid)
		var available := mini(cap, stock - reserve_qty)
		var cost := 0
		var sale := 0
		for i in available:
			cost += from_market.buy_price_at_stock(cid, stock - i)
			if cost + EnterpriseService.FARE > cash:
				break
			sale += to_market.sell_price_at_stock(cid, target_stock + i)
			var tax := GovernanceService.portion(sale, rate, true)
			var score := sale - tax - cost - fee
			if i < 5 or score <= 0 or (cost >= minimum if cheapest else score <= high):
				continue
			high = score
			minimum = cost
			route = {"dest":dest, "cid":cid, "qty":i+1, "cost":cost, "score":score, "origin":origin, "gross":sale, "tax":tax}
	return route

static func opportunity(s: UniverseState, risk: int) -> Dictionary:
	var route := {}
	for well in s.wells:
		var result := best(s, well, EnterpriseService.CAP, AccountLedger.LIMIT, risk, true)
		if not result.is_empty() and (route.is_empty() or result.cost < route.cost):
			route = result
	return route

## 每条有向航线只保留成本最低的盈利批次，维持原始边顺序打破同价平局。
## 仅在一次经理审议里复用，每次审议重新读取实时市场。
static func lanes(s: UniverseState, risk: int) -> Array[Dictionary]:
	var markets := {}
	for id in s.wells:
		var market := market_at(s, id)
		if market:
			markets[id] = market
	var results: Array[Dictionary] = []
	for id in markets:
		for dest in s.get_well(id).connected_wells:
			if not markets.has(dest):
				continue
			var route := _edge(s, markets[id], markets[dest], id, dest,
				EnterpriseService.CAP, AccountLedger.LIMIT, risk, true)
			if not route.is_empty():
				route.order = results.size()
				results.append(route)
	results.sort_custom(func(a, b): return a.order < b.order if a.cost == b.cost else a.cost < b.cost)
	return results

static func lane_key(origin: StringName, dest: StringName) -> String:
	return "%d:%s%s" % [origin.length(), origin, dest]
