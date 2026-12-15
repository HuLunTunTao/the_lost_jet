extends "res://scripts/test/automated_check_tree.gd"

var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)

func _run() -> void:
	_delivery_check()
	var s := UniverseState.create_new(9)
	var graph := s.equity
	var exposure := graph.exposure(&"red_iron_mining")
	check(is_equal_approx(exposure.weights.holding, 0.685) and not exposure.cycles.is_empty(), "穿透或防环错误")
	check(graph.controller(&"shattered_freeport") == "未披露", "实控人泄露")
	s.reveal_intel(100)
	s.reveal_intel(100)
	check(graph.controller(&"shattered_freeport") == "天穹财阀" and s.credits == 1100, "情报未生效或重复扣款")
	var exchange := s.exchange
	exchange.order(s, &"stlg", &"buy", 4)
	check(s.credits == 698 and graph.owners.stlg.player == 4, "买入记账")
	exchange.order(s, &"stlg", &"sell", 4)
	check(s.credits == 1096 and not graph.owners.stlg.has("player"), "卖出记账")
	s.advance_economy(11.9)
	check(s.economy.cycle == 0, "提前结算")
	s.advance_economy(0.2)
	var fleet := s.economy.fleet
	var c: ConvoyState = fleet.ships.iron
	check(c.airborne() and c.quantity > 0, "矿运未发货")
	var cash := s.credits
	exchange.order(s, &"stlg", &"short", 10)
	var price: int = exchange.prices.stlg
	c.physical = true
	c.targeted = true
	s.advance_economy(5)
	check(c.phase == ConvoyState.Phase.OUTBOUND, "物化商船被后台结算")
	var loot := fleet.destroy(s, c, c.trip)
	check(loot > 0 and fleet.destroy(s, c, c.trip) == 0, "残骸重复结算")
	check(exchange.prices.stlg < price and graph.companies.stlg.consolidated_result < 0, "损失未穿透")
	exchange.order(s, &"stlg", &"cover", 3)
	exchange.order(s, &"stlg", &"cover", 7)
	check(s.credits > cash and exchange.positions.is_empty(), "分批平空")
	exchange.order(s, &"stlg", &"short", 2)
	cash = s.credits
	exchange.mark(s, &"stlg", 400)
	check(s.credits == cash and exchange.positions.is_empty(), "保证金外损失")
	s.story_flags["xingjian_angel_voucher"] = true
	s.venture.start(s)
	s.venture.invest(s)
	check(graph.owners.startup.player > 500 and fleet.ships.size() == 5, "创投入股")
	for i in 1000:
		s.advance_economy(12.0)
		for market: StationMarketState in s.markets.values():
			for cid in s.commodities:
				var stock := market.stock_of(cid)
				check(stock >= 0 and stock <= market.target_stock_of(cid) * 2 + 12 and market.buy_price(cid) > 0, "库存与价格")
	check(s.venture.series_a and graph.owners.startup.fund == 2000.0, "试航未完成")
	s.venture.sell(s, false)
	s.venture.sell(s, true)
	check(not graph.owners.startup.has("player"), "退出失败")
	for row: Dictionary in graph.owners.values():
		var total := 0.0
		for units in row.values():
			total += units
		check(is_equal_approx(total, EquityGraph.TOTAL), "股权不守恒")
	check(exchange.history.stlg.size() == 120 and s.news_feed.size() == 100, "历史窗口")
	print("rpg_economy_check failures=", failures, " trials=", s.venture.trials, " prices=", exchange.prices)
	finish_check(1 if failures else 0)


func _delivery_check() -> void:
	var s := UniverseState.create_new(47)
	s.advance_economy(12)
	var fleet := s.economy.fleet
	var c: ConvoyState = fleet.ships.express1
	var dest := s.market_for(s.wells[c.destination].station_id)
	var qty := c.quantity
	var cid := c.commodity
	var stock := dest.stock_of(cid)
	var journey := c.trip
	fleet.arrive(s, c, journey)
	check(c.phase == ConvoyState.Phase.JUMPING and dest.stock_of(cid) == stock, "出港提前售货")
	s.advance_economy(6)
	check(c.phase == ConvoyState.Phase.INBOUND and c.well == c.destination, "跃迁到达失败")
	fleet.arrive(s, c, journey)
	var result: int = s.equity.companies.stlg.operating_result
	fleet.arrive(s, c, journey)
	check(qty > 0 and dest.stock_of(cid) == stock + qty and result > 0, "进港补货或盈利错误")
	check(result == s.equity.companies.stlg.operating_result and c.quantity == 0, "重复售货")
