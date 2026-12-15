class_name ConvoySimulation
extends RefCounted

var ships: Dictionary = {}

func add(s: UniverseState, id: StringName, title: String, company: StringName, home: StringName, capacity: int) -> void:
	var c := ConvoyState.new()
	c.id = id
	c.company = company
	c.title = title
	c.capacity = capacity
	c.well = home
	ships[id] = c
	s.equity.operates[id] = company
	s.equity.invalidate()

func dispatch(s: UniverseState, c: ConvoyState) -> void:
	if c.phase != ConvoyState.Phase.DOCKED:
		return
	var origin: GravityWellDef = s.wells[c.well]
	var market := s.market_for(origin.station_id)
	var best := 0
	var reposition: StringName = &""
	var surplus := 0
	for dest in origin.connected_wells:
		var well: GravityWellDef = s.wells[dest]
		var target := s.market_for(well.station_id)
		for cid in s.commodities:
			var excess := target.stock_of(cid) - target.target_stock_of(cid)
			if excess > surplus:
				surplus = excess
				reposition = dest
			# 给星见任务预留赤铁矿区的四组电池。
			var reserve := 4 if cid == &"fusion_cell" and c.well == &"red_iron_belt" else 0
			var available := mini(c.capacity, market.stock_of(cid) - reserve)
			for qty in range(6, available + 1):
				var cost: int = market.preview_trade(cid, qty, true).total
				var sale: int = target.preview_trade(cid, qty, false).total
				var score := sale - cost - 30 - well.danger_level * 20
				if score > best:
					best = score
					c.destination = dest
					c.commodity = cid
					c.quantity = qty
	if best == 0:
		# 消费型站点可能没有返程货源，允许空载回到有剩余库存的产地。
		if reposition == &"":
			return
		c.destination = reposition
	else:
		c.cost = market.execute_buy(c.commodity, c.quantity)
	c.phase = ConvoyState.Phase.OUTBOUND
	c.remaining = ConvoyState.LEG
	c.trip += 1
	c.attacked = false
	c.targeted = false
	if c.id == &"trial" and c.quantity > 0:
		s.feed.post(s, EconomyEvent.new(&"venture", c.company, 0, "请求护航 · " + c.route(s)))

func step(s: UniverseState, rng: RandomNumberGenerator) -> void:
	for c: ConvoyState in ships.values():
		if c.physical or c.phase == ConvoyState.Phase.DOCKED:
			continue
		if c.location.is_finite():
			# 离井后恢复后台推进；下次物化以剩余航程重建位置。
			c.location = Vector2.INF
			c.velocity = Vector2.ZERO
		c.remaining -= 1.0
		if c.phase == ConvoyState.Phase.REBUILD:
			if c.remaining <= 0:
				c.hp = ConvoyState.HP
				c.phase = ConvoyState.Phase.DOCKED
		elif c.phase == ConvoyState.Phase.JUMPING:
			if c.remaining <= 0:
				c.well = c.destination
				c.phase = ConvoyState.Phase.INBOUND
				c.remaining = ConvoyState.LEG
		elif c.remaining <= 0:
			var risk := float(s.wells[c.well].danger_level) * 0.055
			if rng.randf() < risk:
				destroy(s, c, c.trip)
			else:
				arrive(s, c, c.trip)

func _release(c: ConvoyState) -> void:
	c.physical = false
	c.location = Vector2.INF
	c.velocity = Vector2.ZERO

func arrive(s: UniverseState, c: ConvoyState, trip: int) -> void:
	if trip != c.trip or not c.airborne():
		return
	_release(c)
	if c.phase == ConvoyState.Phase.OUTBOUND:
		c.phase = ConvoyState.Phase.JUMPING
		c.remaining = 6.0
		return
	c.phase = ConvoyState.Phase.DOCKED
	c.hp = ConvoyState.HP
	if c.quantity > 0:
		var market := s.market_for(s.wells[c.well].station_id)
		var profit := market.execute_sell(c.commodity, c.quantity) - c.cost
		s.record_event(EconomyEvent.new(&"delivery", c.company, profit, "%s 抵达%s · 损益 %+d Cr" % [c.title, market.station_name, profit], c.id))
	c.quantity = 0
	c.cost = 0
	s.market_changed.emit()

func destroy(s: UniverseState, c: ConvoyState, trip: int) -> int:
	if trip != c.trip or not c.airborne():
		return 0
	var loot := 0
	if c.targeted and c.physical and c.quantity > 0:
		var volume: int = s.commodities[c.commodity].cargo_volume
		loot = mini(c.quantity / 2, s.free_cargo() / maxi(1, volume))
		s.salvage(c.commodity, loot)
	_release(c)
	c.phase = ConvoyState.Phase.REBUILD
	c.remaining = 60.0
	c.hp = 0
	var loss := c.cost + 400
	c.cost = 0
	c.quantity = 0
	s.record_event(EconomyEvent.new(&"loss", c.company, -loss, "%s 在%s被毁 · 货损及重建 %d Cr" % [c.title, s.wells[c.well].display_name, loss], c.id))
	return loot
