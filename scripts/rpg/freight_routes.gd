class_name FreightRoutes
extends RefCounted

## 只读试算；风险只选路，不进账。按单件累积，避免创建整张阶梯价表。
static func best(s: UniverseState, origin: StringName, cap: int, cash: int, risk: int, cheapest := false) -> Dictionary:
	var from_well := s.get_well(origin)
	if not from_well:
		return {}
	var market := s.market_for(from_well.station_id)
	if not market:
		return {}
	var route := {}
	var high := 0
	var minimum := AccountLedger.LIMIT
	for dest in from_well.connected_wells:
		var well: GravityWellDef = s.wells[dest]
		var target := s.market_for(well.station_id)
		if not target:
			continue
		for cid in s.commodities:
			var reserve := 4 if cid == &"fusion_cell" and origin == &"red_iron_belt" else 0
			var available := mini(cap, market.stock_of(cid) - reserve)
			var cost := 0
			var sale := 0
			for i in available:
				cost += market.buy_price_at_stock(cid, market.stock_of(cid) - i)
				if cost + EnterpriseService.FARE > cash:
					break
				sale += target.sell_price_at_stock(cid, target.stock_of(cid) + i)
				var score := sale - cost - EnterpriseService.FARE - s.get_well_danger(dest) * risk
				if i < 5 or score <= 0 or (cost >= minimum if cheapest else score <= high):
					continue
				high = score
				minimum = cost
				route = {"dest":dest,"cid":cid,"qty":i+1,"cost":cost,"score":score,"origin":origin}
	return route

static func opportunity(s: UniverseState, risk: int) -> Dictionary:
	var route := {}
	for well in s.wells:
		var result := best(s, well, EnterpriseService.CAP, AccountLedger.LIMIT, risk, true)
		if not result.is_empty() and (route.is_empty() or result.cost < route.cost):
			route = result
	return route
