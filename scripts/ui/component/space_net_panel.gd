class_name SpaceNetPanel
extends SpaceNetPage

signal changed(message: String)
const TABS := ["星际股交所", "星查查", "大宗行情通"]
const ORDERS := {"buy":"买入", "sell":"卖出", "short":"做空", "cover":"平空"}
var ticker: StringName = &"stlg"
var subject: StringName = &"stlg"
var tabs := HBoxContainer.new()
var status: Label
var chart: SpaceNetChart
var price: Label
var account: Label
var quantity: SpinBox
var estimate: Label
var detail: Label
var venture: Label
var ledger: Label
var ticker_line: Label
var buttons: Array[Button] = []
var venture_actions: HBoxContainer
const DIRECTORY_PAGE := 8
var _history: Array[StringName] = []
var _query: LineEdit
var _results: ItemList
var _directory: VBoxContainer
var _matches: Array[StringName] = []
var _directory_page := 0
var _dir_prev: Button
var _dir_next: Button
var _dir_label: Label
var _back: Button
var _prev: Button
var _next: Button
var _index: Label
var _mode: Button
var _relation_page := 0
var _left: Dictionary = {}
var _right: Dictionary = {}
var _left_ids: Array = []
var _right_ids: Array = []
var _assets: Array = []
var _asset_page := 0
var _asset_prev: Button
var _asset_next: Button
var _snapshot := -1
var _revealed := false

func _ready() -> void:
	add_theme_constant_override("separation", 14)
	add_child(tabs)
	for i in TABS.size():
		var button := _button(tabs, TABS[i], select_tab.bind(i))
		button.size_flags_horizontal = SIZE_EXPAND_FILL
		buttons.append(button)
	_build_scroller()
	ticker_line = _label(self, "", MINT, 18)
	state.market_changed.connect(refresh, CONNECT_DEFERRED)
	select_tab(state.net_tab)

func select_tab(index: int) -> void:
	state.net_tab = index
	for i in buttons.size():
		buttons[i].theme_type_variation = &"Active" if i == index else &"Dock"
	buttons[index].grab_focus()
	_clear()
	scroller.scroll_vertical = 0
	match index:
		0: _exchange()
		1: _eye()
		2: _market()
	refresh()

func refresh() -> void:
	if not is_inside_tree() or is_queued_for_deletion():
		return
	var exchange := state.exchange
	ticker_line.text = "SPACE NET   /   T+%04d     STLG  %d   ·   QCOM  %d      可用余额  %d Cr" % [
		state.economy.cycle, exchange.prices.stlg, exchange.prices.qiming_commerce, state.credits]
	match state.net_tab:
		0: _refresh_exchange()
		1: _refresh_eye()
		2: _refresh_market()

func _chart(parent: Container, graph: bool) -> void:
	chart = SpaceNetChart.new()
	chart.state = state
	chart.graph = graph
	chart.company = subject if graph else ticker
	parent.add_child(chart)

func _exchange() -> void:
	var row := _row(page)
	for id in StockExchange.BASE:
		_button(row, "%s   %s" % [StockExchange.SYMBOL[id], EquityGraph.NAMES[id]], select_stock.bind(id))
	_button(row, "查股权 →", _open_eye)
	var columns := _row(page)
	var quotes := _card(columns, "行情  /  每周期一根 K 线 · 金点为重大事件")
	quotes.get_parent().size_flags_stretch_ratio = 1.55
	price = _label(quotes, "", MINT, 30)
	_chart(quotes, false)
	var order := _card(columns, "现价委托  /  Cr")
	account = _label(order, "")
	quantity = SpinBox.new()
	quantity.min_value = 1
	quantity.max_value = 10000
	quantity.suffix = "股"
	order.add_child(quantity)
	quantity.value_changed.connect(_estimate)
	estimate = _label(order, "", MUTED, 18)
	var actions := _row(order)
	for action in ORDERS:
		_button(actions, ORDERS[action], _trade.bind(action))
	_label(order, "开仓保证金 50% · 维持率 25% · 手续费 0.5%（最低 1 Cr）", MUTED, 17)
	status = _label(page, "做空卖款冻结，低于维持率将自动平仓。", GOLD, 19)
	var vc := _card(page, "创投  /  星见动力")
	venture = _label(vc, "")
	var tools := _row(vc)
	venture_actions = tools
	_button(tools, "追加 500 Cr", _venture.bind(0))
	_button(tools, "转让一半", _venture.bind(1))
	_button(tools, "全部转让", _venture.bind(2))
	_button(tools, "股东名册 →", _inspect.bind(&"startup"))
	ledger = _label(_card(page, "最近成交  /  现金变动含手续费"), "", MUTED, 19)

func select_stock(id: StringName) -> void:
	ticker = id
	chart.company = id
	_refresh_exchange()

func _open_eye() -> void:
	_inspect(ticker)

func _estimate(_value: float = 0) -> void:
	var total := int(quantity.value) * int(state.exchange.prices[ticker])
	estimate.text = "市值 %d · 冻结保证金 %d · 费用 %d" % [total, ceili(total * 0.5), StockExchange.fee(total)]

func _trade(action: StringName) -> void:
	if quantity.get_line_edit().has_focus():
		quantity.apply()
	_result(state.exchange.order(state, ticker, action, int(quantity.value)))

func _venture(action: int) -> void:
	_result(state.venture.invest(state) if action == 0 else state.venture.sell(state, action == 2))

func _result(msg: String) -> void:
	status.text = msg
	changed.emit(msg)
	refresh()

func _refresh_exchange() -> void:
	var ex := state.exchange
	var bar: Dictionary = ex.current[ticker]
	var reference: int = bar.open
	if bar.event == "" and not ex.history[ticker].is_empty():
		reference = ex.history[ticker][-1].open
	var move := (float(bar.close) / reference - 1.0) * 100
	price.text = "%s    %d Cr    %+.2f%%" % [StockExchange.SYMBOL[ticker], bar.close, move]
	price.add_theme_color_override("font_color", MINT if move >= 0 else RED)
	chart.queue_redraw()
	account.text = "可用 %d Cr  ·  未持仓" % state.credits
	if ex.positions.has(ticker):
		var pos: Dictionary = ex.positions[ticker]
		account.text = "可用 %d Cr  ·  %s %d 股  ·  均价 %.2f\n浮盈亏 %+d Cr" % [
			state.credits,"空头" if pos.short else "多头", pos.qty, float(pos.cost)/pos.qty, ex.pnl(ticker)]
		if pos.short:
			account.text += "  ·  冻结 %d  ·  保证金率 %.1f%%" % [pos.margin, 100.0*(pos.margin + ex.pnl(ticker))/(pos.qty*bar.close)]
	_estimate()
	var v := state.venture
	venture.text = "到启明港找星见，交付 4 组聚变电池可获得 5% 原始股。"
	venture_actions.get_child(0).disabled = not v.active or v.invested or v.series_a or state.credits < 500
	for i in [1, 2]:
		venture_actions.get_child(i).disabled = not v.series_a or not state.equity.owners.startup.has("player")
	if v.active:
		var trial: ConvoyState = state.economy.fleet.ships.trial
		venture.text = "%s  ·  估值 %d Cr  ·  持股 %.3f%%  ·  已结算 %d 航次\n%s  /  %s" % [
			"A 轮 · 可转让老股" if v.series_a else "种子轮 · 3 次试航后融资", v.valuation,
			float(state.equity.owners.startup.get("player",0))/100, v.trials, trial.title, trial.route(state)]
	var rows := PackedStringArray()
	for t in ex.trades.slice(0, 12):
		rows.append("%s   %s %d 股  ×  %d Cr     %+d Cr" % [StockExchange.SYMBOL[t.id], ORDERS[t.action], t.qty, t.price, t.cash])
	ledger.text = "\n".join(rows) if rows.size() else "暂无成交"

func _inspect(id: StringName) -> void:
	subject = id
	select_tab(1)

func _eye() -> void:
	_snapshot = -1
	_relation_page = 0
	var row := _row(page)
	_back = _button(row, "← 返回", _go_back)
	_query = _search(row, "搜索公司、人物或股票代码", _search_entities)
	_button(row, "实体目录", _toggle_directory)
	_mode = _button(row, "切换穿透股东", _toggle_mode)
	_prev = _button(row, "上一页", _turn.bind(-1))
	_index = _label(row, "", MINT, 19)
	_index.autowrap_mode = TextServer.AUTOWRAP_OFF
	_index.size_flags_horizontal = SIZE_SHRINK_CENTER
	_next = _button(row, "下一页", _turn.bind(1))
	_directory = VBoxContainer.new()
	page.add_child(_directory)
	var tools := _row(_directory)
	_dir_label = _label(tools, "", MINT, 19)
	_dir_prev = _button(tools, "上一批", _browse.bind(-1))
	_dir_next = _button(tools, "下一批", _browse.bind(1))
	_results = ItemList.new()
	_results.max_columns = 4
	_results.fixed_column_width = 290
	_results.custom_minimum_size.y = 100
	_results.item_clicked.connect(_clicked)
	_results.item_activated.connect(_jump_result)
	_directory.add_child(_results)
	_directory.hide()
	var box := _card(page, "StarEye   /   点击节点查看档案   ·   红色表示循环持股   ·   滚轮缩放，拖动平移，双击空白复位")
	_chart(box, true)
	chart.selected.connect(select_company)
	detail = _label(box, "")
	account = _label(box, "", MINT, 19)
	var tools_assets := _row(box)
	venture = _label(tools_assets, "", MUTED, 19)
	_asset_prev = _button(tools_assets, "上一组", _show_assets.bind(-1))
	_asset_next = _button(tools_assets, "下一组", _show_assets.bind(1))

func _toggle_directory() -> void:
	if _directory.visible:
		_directory.hide()
	else:
		_search_entities()

func _search_entities() -> void:
	_directory.show()
	_matches = state.equity.directory(_query.text.strip_edges())
	_directory_page = 0
	_browse(0)

func _browse(step: int) -> void:
	var pages := maxi(1, ceili(float(_matches.size()) / DIRECTORY_PAGE))
	_directory_page = clampi(_directory_page + step, 0, pages - 1)
	_dir_prev.disabled = _directory_page == 0
	_dir_next.disabled = _directory_page + 1 == pages
	_dir_label.text = "匹配 %d 个主体   ·   %d / %d" % [_matches.size(), _directory_page + 1, pages]
	_results.clear()
	var first := _directory_page * DIRECTORY_PAGE
	for id in _matches.slice(first, first + DIRECTORY_PAGE):
		var label := "%s  %s" % [state.equity.title(id), StockExchange.SYMBOL.get(id,"")]
		_results.add_item(label)

func _clicked(index: int, _pos: Vector2, button: int) -> void:
	if button == MOUSE_BUTTON_LEFT:
		_jump_result(index)

func _jump_result(index: int) -> void:
	select_company(_matches[_directory_page * DIRECTORY_PAGE + index])

func _go_back() -> void:
	if not _history.is_empty():
		_focus(_history.pop_back())

func select_company(id: StringName) -> void:
	if not state.equity.visible(id):
		return
	if subject != id:
		_history.append(subject)
		if _history.size() > 64:
			_history.pop_front()
	_focus(id)

func _focus(id: StringName) -> void:
	subject = id
	chart.company = id
	_directory.hide()
	_query.release_focus()
	_relation_page = 0
	_snapshot = -1
	_refresh_eye()

func _toggle_mode() -> void:
	chart.indirect = not chart.indirect
	_mode.text = "切换直接股东" if chart.indirect else "切换穿透股东"
	_relation_page = 0
	_snapshot = -1
	_refresh_eye()

func _turn(step: int) -> void:
	var pages := maxi(1, ceili(float(maxi(_left.size(), _right.size())) / SpaceNetChart.PER_SIDE))
	_relation_page = clampi(_relation_page + step, 0, pages - 1)
	_index.text = "%d / %d" % [_relation_page + 1, pages]
	_prev.disabled = _relation_page == 0
	_next.disabled = _relation_page + 1 == pages
	chart.side_totals = Vector2i(_left.size(), _right.size())
	chart.upstream.clear()
	chart.downstream.clear()
	chart.hits.clear()
	var start := _relation_page * SpaceNetChart.PER_SIDE
	for id in _left_ids.slice(start, start + SpaceNetChart.PER_SIDE):
		chart.upstream[id] = _left[id]
	for id in _right_ids.slice(start, start + SpaceNetChart.PER_SIDE):
		chart.downstream[id] = _right[id]
	chart.reset_view()

func _refresh_eye() -> void:
	var g := state.equity
	var view := g.exposure(subject)
	if _snapshot != g.revision or _revealed != g.revealed:
		_snapshot = g.revision
		_revealed = g.revealed
		_back.disabled = _history.is_empty()
		_left = g.shareholders(subject)
		for id in _left:
			_left[id] /= EquityGraph.TOTAL
		if chart.indirect:
			_left = view.weights
		_right = g.investments(subject)
		for id in _right:
			_right[id] /= EquityGraph.TOTAL
		_left_ids = _left.keys()
		_right_ids = _right.keys()
		chart.loops = view.members
		_assets.clear()
		_asset_page = 0
		for key in g.operates:
			var owner: StringName = g.operates[key]
			if owner == subject or g.exposure(owner).weights.has(subject):
				_assets.append(key)
		_turn(0)
		if _directory.visible:
			_search_entities()
	var firm := g.companies.get(subject) as CompanyState
	detail.text = g.title(subject)
	if firm != null:
		detail.text += "   /   实控人 %s   ·   经营损益 %+d Cr   ·   合并损益 %+.1f Cr" % [
			g.controller(subject), firm.operating_result, firm.consolidated_result]
	account.text = "按不同路径汇总有效持股，最多穿透 6 层，遇环停止。" if chart.indirect else "左侧为直接股东，右侧为直接投资。点击任一已披露主体可继续追踪。"
	if not view.cycles.is_empty():
		var names := PackedStringArray()
		for id in view.paths[view.cycles[0]]:
			names.append(g.title(id))
		account.text = "循环持股警示  ·  " + " → ".join(names)
		if view.cycles.size() > 1:
			account.text += "    另有 %d 条回边" % (view.cycles.size() - 1)
	account.add_theme_color_override("font_color", RED if not view.cycles.is_empty() else MINT)
	_show_assets(0)

func _show_assets(step: int) -> void:
	var pages := maxi(1, ceili(float(_assets.size()) / 5))
	_asset_page = clampi(_asset_page + step, 0, pages - 1)
	_asset_prev.visible = pages > 1
	_asset_next.visible = pages > 1
	_asset_prev.disabled = _asset_page == 0
	_asset_next.disabled = _asset_page == pages - 1
	var assets := PackedStringArray()
	for key in _assets.slice(_asset_page * 5, _asset_page * 5 + 5):
		if state.markets.has(key):
			assets.append(state.markets[key].station_name)
		else:
			var c: ConvoyState = state.economy.fleet.ships[key]
			assets.append(c.title + "    " + c.route(state))
	venture.text = "关联资产 %d/%d    " % [_asset_page + 1, pages] + ("\n".join(assets) if assets.size() else "暂无已披露资产")
	if not state.equity.revealed:
		venture.text += "\n隐藏代持档案可通过碎星海盗黑匣子或启明港酒馆解锁。"

func _market() -> void:
	var box := _card(page, "大宗行情通   /   买价 · 卖价 · 库存 / 目标     （Cr，单件报价）")
	var grid := GridContainer.new()
	grid.columns = 5
	grid.add_theme_constant_override("v_separation", 28)
	grid.add_theme_constant_override("h_separation", 12)
	box.add_child(grid)
	for title in ["商品", "启明港", "赤铁矿带", "碎星边缘", "最优跨井价差"]:
		_label(grid, title, MINT)
	for cid in state.commodities:
		_label(grid, state.commodities[cid].display_name)
		for key in state.wells:
			_label(grid, "")
		_label(grid, "", GOLD, 18)
	_label(box, "红色表示库存不足目标的 25%。价差按当前第一件报价计算，批量交易会改变单价。", MUTED, 19)
	grid.name = "Prices"
	detail = _label(_card(page, "运输动态   /   风险随航线两端空域变化"), "", MINT)

func _refresh_market() -> void:
	var grid := page.find_child("Prices", true, false) as GridContainer
	var index := 5
	for cid in state.commodities:
		index += 1
		var best := 0
		var route := "暂无正价差"
		for well: GravityWellDef in state.wells.values():
			var market := state.market_for(well.station_id)
			var cell := grid.get_child(index) as Label
			index += 1
			var stock := market.stock_of(cid)
			var target := market.target_stock_of(cid)
			cell.text = "%d · %d · %d/%d" % [market.buy_price(cid),market.sell_price(cid),stock,target]
			cell.add_theme_color_override("font_color", RED if stock*4 < target else INK)
			if stock <= 0:
				continue
			for dest in well.connected_wells:
				var end: GravityWellDef = state.wells[dest]
				var diff := state.market_for(end.station_id).sell_price(cid) - market.buy_price(cid)
				if diff > best:
					best = diff
					var risk := maxi(well.danger_level, end.danger_level)
					route = "%s → %s\n+%d Cr · %s" % [well.display_name, end.display_name, best, ["安全","中危","高危"][risk]]
		grid.get_child(index).text = route
		index += 1
	var rows := PackedStringArray()
	for c: ConvoyState in state.economy.fleet.ships.values():
		rows.append("%s     %s" % [c.title, c.route(state)])
	detail.text = "\n".join(rows)
