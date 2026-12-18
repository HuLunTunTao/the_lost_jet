extends "res://scripts/test/governance_test_kit.gd"

func _run() -> void:
	var s := UniverseState.create_new()
	var g := s.governance
	var rim := g.region(&"shattered_rim")
	var quote := g.quote_sale(s,&"amber_forge",1200)
	check(quote.ok and quote.tax==60 and quote.net==1140 and quote.retained==60 and quote.share==0,"直辖税")
	var a := g.quote_sale(s,&"qiming_hub",1200)
	var b := g.quote_sale(s,&"twin_tide",1180)
	check(a.net-1030==122 and b.net-1030==126,"固定航运样例：毛额高未必利润高")
	rim.tax_bps = 500
	quote = g.quote_sale(s,rim.well,1200)
	check(quote.tax==60 and quote.net==1140 and quote.retained==42 and quote.share==18,"企业分成拆分")
	rim.tax_bps = 100
	quote = g.quote_sale(s,rim.well,50)
	check(quote.tax==1 and quote.net==49 and quote.retained==1 and quote.share==0,"低额整单取整")
	g.tax_enabled = false
	check(g.quote_sale(s,rim.well,1200).net==1200,"免税")
	g.tax_enabled = true
	rim.tax_bps = 500
	var market := s.market_for(&"shattered_outpost")
	var item := &"fusion_cell"
	s.cargo[item] = 4
	var stock := market.stock_of(item)
	var before := s.ledger.sequence
	var preview := s.preview_sell(market.station_id,item,3)
	check(preview.credits_after==s.credits+preview.receipt.net and preview.receipt.gross==preview.total,"报价阶梯与净额")
	s.preview_sell(market.station_id,item,3)
	check(s.ledger.sequence==before and market.stock_of(item)==stock,"预览不扣款")
	rim.version+=1
	check(not s.sell_commodity(market.station_id,item,3,preview.signature).ok,"过期政策拒绝")
	preview=s.preview_sell(market.station_id,item,3)
	var cash := s.credits
	var retained := s.ledger.cash(rim.treasury)
	var company := s.ledger.cash(rim.holder)
	var result := s.sell_commodity(market.station_id,item,3,preview.signature)
	check(result.ok and s.credits==cash+result.gain and market.stock_of(item)==stock+3,"玩家实际净额")
	check(s.ledger.cash(rim.treasury)-retained==result.receipt.retained and s.ledger.cash(rim.holder)-company==result.receipt.share,"公共金库及企业分账")
	check(not s.sell_commodity(market.station_id,item,1,preview.signature).ok and rim.activity.sales==1 and same_accounts(s),"不能重放报价并双重计数")
	var fail := UniverseState.create_new()
	fail.cargo[item] = 2
	fail.ledger.balances.erase(fail.governance.region(rim.well).treasury)
	var broken := fail.market_for(&"shattered_outpost")
	var n := broken.stock_of(item)
	check(not fail.sell_commodity(broken.station_id,item,2).ok and fail.cargo_qty(item)==2 and broken.stock_of(item)==n,"失败时不得先改库存与货舱")
	_test_routes()
	_same_owner()
	done("governance_tax")

func _test_routes() -> void:
	var s := UniverseState.create_new()
	var origin := s.get_well(&"red_iron_belt")
	origin.connected_wells = [&"qiming_hub",&"twin_tide"]
	for cid in s.commodities:
		s.markets.red_iron_station.configure_entry(cid,100,0,20)
	# 仅这一批货可供选择。近固定价格让按税重排的分差可复现。
	s.markets.red_iron_station.configure_entry(&"red_iron_ore",100,6,100,1.0)
	s.markets.qiming_station.configure_entry(&"red_iron_ore",130,0,1,0.40)
	s.markets.tide_port.configure_entry(&"red_iron_ore",129,0,1,0.40)
	# 正常市场的每件价格同样按库存阶梯；用枚举找最小毛额差触发税后反转。
	s.markets.red_iron_station.configure_entry(&"red_iron_ore",100,40,1,0.4)
	for price in range(105,200):
		s.markets.qiming_station.configure_entry(&"red_iron_ore",price,0,100,1.0)
		s.markets.tide_port.configure_entry(&"red_iron_ore",price-1,0,100,1.0)
		s.governance.tax_enabled = false
		var before := FreightRoutes.best(s,origin.well_id,6,10000,20)
		s.governance.tax_enabled = true
		var after := FreightRoutes.best(s,origin.well_id,6,10000,20)
		if not before.is_empty() and not after.is_empty() and before.dest != after.dest:
			check(before.dest==&"qiming_hub" and after.dest==&"twin_tide","税后盈利重新排序")
			return
	check(false,"没有出现明确的税后反转")

func _same_owner() -> void:
	var s := UniverseState.create_new()
	var fleet := s.economy.fleet
	var ship: ConvoyState = fleet.ships.rim
	var r := s.governance.region(&"shattered_rim")
	r.tax_bps = 800
	ship.origin = &"red_iron_belt"
	ship.destination = r.well
	ship.phase = ConvoyState.Phase.INBOUND
	ship.quantity = 6
	ship.commodity = &"compute_chip"
	ship.trip = 1
	var before := s.ledger.cash(r.holder)
	fleet.arrive(s,ship,ship.trip)
	var receipt: Dictionary = ship.history[0].receipt
	check(receipt.tax>0 and receipt.share>0 and s.ledger.cash(r.holder)==before+receipt.net+receipt.share,"卖家兼企业治权方两项到账")
	fleet.arrive(s,ship,ship.trip)
	check(r.activity.arrivals==1 and r.activity.sales==1,"回放到港不重复征税")
