extends "res://scripts/ui/component/tablet/app/paged_list.gd"

var _ids: Array[String] = []
var _preset := 0


func _ready() -> void:
	super()
	company_name = $Form/Fields/Company
	capital = $Form/Fields/Capital
	for title in ["全部", "亲管", "委托"]:
		$Header/Filter.add_item(title)
	$Header/Filter.select(filter)
	$Header/Filter.item_selected.connect(_group)
	$Header/Register.pressed.connect(_register)
	$Header/List.pressed.connect(_list_all)
	$Header/Companies.item_selected.connect(func(i: int) -> void: _choose(_ids[i]))
	$Header/Invite.pressed.connect(_jump.bind("contacts", "xiaohu"))
	$Form/Fields/Preview.pressed.connect(_preview_registration)
	$Form/Fields/Preset.pressed.connect(
		func() -> void:
			company_name.text = ["星海航运", "远征贸易", "曙光工业"][_preset % 3] + str(_preset / 3 + 1)
			_preset += 1
	)
	$Form/Fields/Keys.pressed.connect(func() -> void: $Form/Keyboard.visible = not $Form/Keyboard.visible)
	for ch in "星海航运远征贸易曙光工业ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789←":
		_button($Form/Keyboard, ch, _type.bind(ch))
	for i in 5:
		$Tabs.get_child(i).pressed.connect(_tab.bind(i))
	_update_ids()
	if mode.is_empty():
		mode = "enterprise"
		if selected.is_empty() and _ids.size() == 1:
			selected = _ids.front()
	_refresh()


func _type(ch: String) -> void:
	company_name.text = company_name.text.left(-1) if ch == "←" else (company_name.text + ch).left(24)


func _update_ids() -> void:
	_ids.clear()
	$Header/Companies.clear()
	for id in state.equity.investments("player"):
		if service.authorized(state, id):
			_ids.append(id)
			$Header/Companies.add_item(state.equity.title(id))
	if _ids.has(selected):
		$Header/Companies.select(_ids.find(selected))


func _tab(index: int) -> void:
	_choose(selected, index)


func _register() -> void:
	mode = "register"
	_choose("")


func _list_all() -> void:
	mode = "enterprise"
	_choose("")


func _render() -> void:
	_update_ids()
	var detail := mode == "enterprise" and _ids.has(selected)
	if not detail and mode == "enterprise":
		selected = ""
		asset = ""
	$Header/Companies.visible = detail and _ids.size() > 1
	$Header/Invite.visible = service.pending()
	$Header/Register.visible = mode != "register"
	$Header/List.visible = detail or mode == "register"
	$Header/Filter.visible = not detail and mode != "register"
	search.visible = $Header/Filter.visible
	$Poster.visible = _ids.is_empty() and mode != "register"
	$Form.visible = mode == "register"
	$Tabs.visible = detail
	if detail:
		for i in 5:
			$Tabs.get_child(i).theme_type_variation = &"Active" if section == i else &""
		_detail(service.company(state, selected))
	elif mode != "register":
		_list()


func _confirm(message: String, command: Callable) -> void:
	super(message, command)
	$Tabs.hide()
	$Form.hide()


func _preview_registration() -> void:
	var amount := int(capital.value)
	var title := company_name.text
	_confirm(
		(
			"登记「%s」 · 个人 %d → %d Cr，企业 0 → %d Cr，经理：你"
			% [title, state.credits, state.credits - service.FEE - amount, amount]
		),
		service.register.bind(state, "player", title, amount, service.quote(state))
	)


func _alerts() -> void:
	for alert in service.alerts(state, EnterpriseService.ALERT_SCAN_LIMIT):
		var line := _row(main)
		var vessel: ConvoyState = state.economy.fleet.ships[alert.ship]
		var company_name_text := state.equity.title(alert.company)
		var description := "%s · %s · %s" % [company_name_text, vessel.title, alert.status]
		_button(line, description, _jump.bind("enterprise", alert.company, alert.ship, alert.trip))
		var person: PersonState = state.people.get(alert.person)
		if person != null and person.known and person.id != "player":
			_button(line, "联系人 · " + person.title, _jump.bind("contacts", person.id))


func _list() -> void:
	var ids := []
	if (
		mode == "enterprise"
		and query.is_empty()
		and filter == 0
		and not service.alerts(state, EnterpriseService.ALERT_SCAN_LIMIT).is_empty()
	):
		var summaries := VBoxContainer.new()
		main.add_child(summaries)
		var list_container := main
		main = summaries
		_alerts()
		main = list_container
	for id in state.equity.investments("player"):
		var co := service.company(state, id)
		if not co or (not query.is_empty() and not (co.title + str(id)).containsn(query)):
			continue
		if (
			mode == "enterprise"
			and ((filter == 1 and co.manager != "player") or (filter == 2 and co.manager == "player"))
		):
			continue
		ids.append(id)
	if ids.is_empty():
		_note(main, "暂无匹配的企业。注册企业后可组建舰队、任命经理，经营星际贸易。")
		return
	var pages := ceili(ids.size() / 20.0)
	offset = clampi(offset, 0, pages - 1)
	var line := _row(main)
	_button(line, "上一页", _page.bind(-1)).disabled = offset == 0
	_note(line, "%d / %d · %d 家企业" % [offset + 1, pages, ids.size()])
	_button(line, "下一页", _page.bind(1)).disabled = offset == pages - 1
	for id in ids.slice(offset * 20, offset * 20 + 20):
		var co := service.company(state, id)
		var row := _row(main)
		row.name = "Company_" + str(id).validate_node_name()
		_note(
			row,
			(
				"%s · %.2f%% · 出资 %d · 已收股息 %d Cr · 经理 %s"
				% [
					co.title,
					state.equity.owners[id].player / 100.0,
					co.contributed.player,
					co.payouts.get("player", 0),
					state.equity.title(co.manager)
				]
			)
		)
		_button(row, "星查查", _jump.bind("eye", id))
		if service.authorized(state, id):
			_button(row, "管理", _jump.bind("enterprise", id))
		else:
			_button(row, "同比补资", _show_top_up.bind(co))


func _detail(co: CompanyState) -> void:
	_note(
		main,
		(
			"%s   /   ICB 余额 %d Cr · 累计利润 %+d · 已派 %d · %s · %s"
			% [
				co.title,
				state.ledger.cash(selected),
				co.realized,
				co.paid,
				state.equity.title(co.manager),
				service.POLICIES[co.policy]
			]
		)
	)
	var fleet := service.assets(state, selected)
	if section == 1 and not asset.is_empty():
		_button(main, "查看企业全部资产", _choose.bind(selected, 1))
	if section in [0, 1]:
		if fleet.is_empty():
			_note(main, "空公司 · 请先补资或购买标准货船。")
		for ship in fleet:
			if section == 1 and not asset.is_empty() and asset != ship.id:
				continue
			_note(main, "%s · %s · %s" % [ship.title, ship.route(state), ship.status])
			if section == 1:
				if trip_target >= 0:
					for entry in ship.history:
						if entry.trip == trip_target:
							_note_trip(entry, true)
							break
				for trip in ship.history:
					if trip.trip != trip_target:
						_note_trip(trip)
		if co.manager == "player":
			var row := _row(main)
			picker = OptionButton.new()
			for well: GravityWellDef in state.wells.values():
				picker.add_item(well.display_name)
				if well == state.current_well():
					picker.select(picker.item_count - 1)
			row.add_child(picker)
			if _shipping_choice >= 0:
				picker.select(_shipping_choice)
			picker.item_selected.connect(func(index: int) -> void: _shipping_choice = index)
			_button(row, "标准货船 · 8 件 · 1,200 Cr", _purchase.bind(co))
		_button(main, "向企业补资", _show_top_up.bind(co))
	if section == 2:
		_note(main, "受托人不获股；报酬已含在运营费中。经理自动经营，只有控股者可任免。")
		for id in ["player"] + service.CANDIDATES:
			var p: PersonState = state.people[id]
			var label := "撤回委托" if id == "player" else "委托给 %s · 风险偏好 %d · %s" % [p.title, p.risk, p.job]
			var policy_index := 0 if p.risk < 35 else (2 if p.risk > 65 else 1)
			_button(main, label, _confirm.bind(label + " / " + service.POLICIES[co.policy if id == "player" else policy_index], service.appoint.bind(state, "player", selected, id))).disabled = (
				co.manager == id or (id != "player" and p.job != "待聘")
			)
		if co.manager == "player":
			var row := _row(main)
			for i in 3:
				_button(
					row,
					service.POLICIES[i],
					_execute.bind(service.policy.bind(state, "player", selected, i, co.expansion))
				)
			_button(
				row,
				"禁止受托扩张" if co.expansion else "允许受托扩张",
				_execute.bind(service.policy.bind(state, "player", selected, co.policy, not co.expansion))
			)
	if section == 4:
		for holder in state.equity.owners[selected]:
			_note(main, "%s · %.2f%%" % [state.equity.title(holder), state.equity.owners[selected][holder] / 100.0])
		_button(main, "原比例补资", _show_top_up.bind(co))
		_button(main, "星查查", _jump.bind("eye", selected))
	if section == 3:
		_button(main, "向企业补资", _show_top_up.bind(co))
		if co.manager == "player":
			var cap := service.distributable(state, co)
			_note(main, "可发 %d Cr · 每 10 周期一次 · 留存 %d Cr" % [cap, service.reserve(state, co)])
			var row := _row(main)
			var amount := _number(row)
			amount.value = floori(cap * 0.3) if _payout_choice < 0 else _payout_choice
			amount.value_changed.connect(func(value: float) -> void: _payout_choice = int(value))
			_button(row, "预览派息", _pay.bind(co, amount))


func _note_trip(trip: Dictionary, highlighted: bool = false) -> void:
	var commodity: CommodityDef = state.commodities.get(trip.item)
	var title := commodity.display_name if commodity else "空载"
	var label := _note(
		main,
		(
			"%s#%d  %s → %s  /  %s ×%d · 采购 %d + 航费 %d · 卖款 %d · 重建 %d · 净 %+d Cr %s"
			% [
				"相关航次 · " if highlighted else "",
				trip.trip,
				state.wells[trip.from].display_name,
				state.wells[trip.to].display_name,
				title,
				trip.qty,
				trip.cost,
				trip.fee,
				trip.sale,
				trip.repair,
				trip.net,
				"全损" if trip.loss else ""
			]
		),
		18
	)
	if highlighted:
		label.modulate = Color("#efbb69")


func _pay(co: CompanyState, amount: SpinBox) -> void:
	_confirm(
		(
			"%s 按直接持股派息 %d Cr · 公司余额 %d → %d"
			% [co.title, amount.value, state.ledger.cash(selected), state.ledger.cash(selected) - amount.value]
		),
		service.distribute.bind(state, "player", selected, int(amount.value), service.quote(state))
	)


func _purchase(co: CompanyState) -> void:
	var well: String = state.wells.keys()[picker.selected]
	var cash := state.ledger.cash(selected)
	_confirm(
		(
			"%s 购买并持有标准货船，交付至 %s · 公司 %d → %d Cr，建议另留 %d Cr"
			% [
				co.title,
				state.wells[well].display_name,
				cash,
				cash - service.PRICE,
				service.working_capital(state, co.policy)
			]
		),
		service.buy_ship.bind(state, "player", selected, well, service.quote(state))
	)


func _show_top_up(co: CompanyState) -> void:
	pending = true
	_clear()
	var step := 1
	if co.contributed.size() > 1:
		var a := int(co.contributed.player)
		var total := a + int(co.contributed.xiaohu)
		var b := total
		while b > 0:
			var mod := a % b
			a = b
			b = mod
		step = total / maxi(1, a)
	_note(main, co.title + " · 全体股东合计出资，须为 %d Cr 的整数倍。" % step)
	var row := _row(main)
	var amount := _number(row)
	amount.step = step
	amount.value = step
	_button(row, "预览", _top_up.bind(co, amount))
	_button(row, "取消", _choose.bind(selected, section))


func _top_up(co: CompanyState, amount: SpinBox) -> void:
	var share := roundi(amount.value * state.equity.owners[co.id].player / EquityGraph.TOTAL)
	_confirm(
		(
			"个人出资 %d，余额 %d → %d Cr · 合伙人出资 %d · %s 余额 %d → %d Cr"
			% [
				share,
				state.credits,
				state.credits - share,
				amount.value - share,
				co.title,
				state.ledger.cash(co.id),
				state.ledger.cash(co.id) + amount.value
			]
		),
		service.top_up.bind(state, "player", co.id, int(amount.value), service.quote(state))
	)
