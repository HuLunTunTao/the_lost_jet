extends VBoxContainer

## 主页、联系人与企业详情共用控件；只订阅当前页面，关闭即释放。
signal pins_changed
signal navigate(app: StringName, subject: String, vessel: String, trip: int)
signal notice(message: String)

const APPS := {"profile":"个人","starmap":"星图","contacts":"联系人","finance":"金融","social":"社交","enterprise":"企业中心"}
var state: UniverseState
var mode := ""
var selected := ""
var offset := 0
var filter := 0
var query := ""
var section := 0
var asset := ""
var trip_target := -1
var main: VBoxContainer
var feedback: Label
var search: LineEdit
var company_name: LineEdit
var capital: SpinBox
var picker: OptionButton
var _shipping_choice := -1
var _payout_choice := -1
var pending := false
var service: EnterpriseService
var _pending_refresh := false

func _ready() -> void:
	service = state.enterprise
	size_flags_horizontal = SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 14)
	_note(self, {"home":"SPACE NET   /   主页","contacts":"私信与联系人","enterprise":"企业中心","register":"ISA 企业登记   /   ICB 非上市权益"}[mode], 28)
	feedback = _note(self, "", 19)
	feedback.modulate = Color("#efbb69")
	if mode in ["contacts","enterprise","register"]:
		var tools := _row(self)
		search = LineEdit.new()
		search.placeholder_text = "搜索名称或 ID"
		search.size_flags_horizontal = SIZE_EXPAND_FILL
		tools.add_child(search)
		search.text_changed.connect(_filter)
		if mode == "enterprise":
			var group := OptionButton.new()
			for title in ["全部","亲管","委托"]:
				group.add_item(title)
			group.item_selected.connect(_group)
			tools.add_child(group)
	if mode == "register":
		_form()
	if mode == "contacts" and not selected.is_empty():
		_button(self,"显示所有联系人",_choose.bind(""))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	add_child(scroll)
	main = VBoxContainer.new()
	main.size_flags_horizontal = SIZE_EXPAND_FILL
	main.add_theme_constant_override("separation",12)
	scroll.add_child(main)
	state.market_changed.connect(_queue)
	_refresh()

func _note(parent: Control, value: String, pixels := 21) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size",pixels)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = SIZE_EXPAND_FILL
	parent.add_child(label)
	return label

func _row(parent: Control) -> HBoxContainer:
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	parent.add_child(box)
	return box

func _button(parent: Control, label: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = label
	b.custom_minimum_size.y = 44
	b.add_theme_font_size_override("font_size",20)
	b.pressed.connect(action)
	parent.add_child(b)
	return b

func _number(parent: Control) -> SpinBox:
	var n := SpinBox.new()
	n.max_value = 100000000
	n.custom_minimum_size.x = 220
	n.suffix = "Cr"
	parent.add_child(n)
	return n

func _queue() -> void:
	if not _pending_refresh:
		_pending_refresh = true
		_refresh.call_deferred()

func _filter(value: String) -> void:
	query = value
	offset = 0
	selected = ""
	_refresh()

func _group(value: int) -> void:
	filter = value
	_filter(query)

func _page(step: int) -> void:
	offset += step
	_refresh()

func _choose(key: String, tab: int = 0) -> void:
	if key != selected:
		feedback.text = ""
		_shipping_choice = -1
		_payout_choice = -1
	selected = key
	section = tab
	asset = ""
	trip_target = -1
	pending = false
	_refresh()

func _clear() -> void:
	for child in main.get_children():
		main.remove_child(child)
		child.queue_free()

func _refresh() -> void:
	_pending_refresh = false
	if not is_inside_tree() or pending:
		return
	if mode == "enterprise" and not service.can_manage(state):
		navigate.emit(&"home", "", "", -1)
		return
	var focus := get_viewport().gui_get_focus_owner()
	if focus is LineEdit and main.is_ancestor_of(focus):
		return
	_clear()
	if mode == "home":
		_home()
	elif mode == "contacts":
		_contacts()
	elif mode == "enterprise" and service.authorized(state,selected):
		_detail(service.company(state,selected))
	else:
		_list()

func _jump(app: String, id: String = "", vessel: String = "", trip: int = -1) -> void:
	navigate.emit(app, id, vessel, trip)

func _alerts() -> void:
	for alert in service.alerts(state):
		var line := _row(main)
		var vessel: ConvoyState = state.economy.fleet.ships[alert.ship]
		var company_name_text := state.equity.title(alert.company)
		var description := "%s · %s · %s" % [company_name_text, vessel.title, alert.status]
		_button(line,description,_jump.bind("enterprise",alert.company,alert.ship,alert.trip))
		var person: PersonState = state.people.get(alert.person)
		if person != null and person.known and person.id != "player":
			_button(line,"联系人 · " + person.title,_jump.bind("contacts",person.id))

func _home() -> void:
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation",16)
	grid.add_theme_constant_override("v_separation",16)
	main.add_child(grid)
	for app in APPS:
		if app == "enterprise" and not service.can_manage(state):
			continue
		var cell := VBoxContainer.new()
		cell.size_flags_horizontal = SIZE_EXPAND_FILL
		grid.add_child(cell)
		_button(cell,APPS[app],_jump.bind(app)).custom_minimum_size.y = 102
		var pinned := state.pins.has(app)
		_button(cell,"从底栏移除" if pinned else "固定到底栏",_pin.bind(app)).disabled = not pinned and state.pins.size() >= 4
	_note(main,"快捷底栏   /   最多四项 · 使用左箭头调整顺序")
	var rail := _row(main)
	for i in state.pins.size():
		var app := state.pins[i]
		_button(rail, APPS[app], _jump.bind(app))
		_button(rail,"←",_move.bind(i)).disabled = i == 0
	if service.pending():
		_button(main,"小胡 · 合伙邀约：" + service.offer.status,_jump.bind("contacts","xiaohu"))
	_alerts()

func _move(i: int) -> void:
	var app := state.pins.pop_at(i) as StringName
	state.pins.insert(i-1,app)
	pins_changed.emit()
	_refresh()

func _pin(app: String) -> void:
	if state.pins.has(app):
		state.pins.erase(app)
	elif state.pins.size() < 4:
		state.pins.append(app)
	pins_changed.emit()
	_refresh()

func _contacts() -> void:
	var count := 0
	for p: PersonState in state.people.values():
		if not p.known or (not selected.is_empty() and selected != p.id) or (not query.is_empty() and not (p.title + p.id).containsn(query)):
			continue
		count += 1
		var line := _row(main)
		_note(line,"%s   /   %s   ·   %s" % [p.title,p.job,p.location(state)])
		if p.employer != "":
			_button(line,"星查查 · "+state.equity.title(p.employer),_jump.bind("eye",p.employer))
		if p.vessel != "":
			var ship: ConvoyState = state.economy.fleet.ships[p.vessel]
			_note(main, "%s · 第 %d 趟 · %s" % [ship.title,ship.trip,"有意合作" if p.willing else "尚未确认合作意向"], 18)
		if not p.decisions.is_empty():
			_note(main,p.decisions.front(),18)
		if p.id == "xiaohu":
			if not p.willing:
				_button(main,"愿意一起做生意",service.cooperate.bind(state))
			for msg in service.inbox:
				_note(main,"邀约 #%d · %s   /   小胡出资 %d，另付登记费 200；你出资 %d Cr，持股 %.2f%%，经理小胡 · T+%d 截止" % [msg.id,msg.status,msg.own,msg.partner,100.0*msg.partner/(msg.own+msg.partner),msg.until])
				if msg.status == "已接受" and msg.has("company"):
					_button(main,"星查查 · " + state.equity.title(msg.company),_jump.bind("eye",msg.company))
				if msg.status == "待答复":
					var buttons := _row(main)
					_button(buttons,"接受并出资",_confirm.bind("个人账户 %d → %d Cr" % [state.credits,state.credits-msg.partner],service.answer.bind(state,"player",msg.id,true)))
					_button(buttons,"拒绝",_execute.bind(service.answer.bind(state,"player",msg.id,false)))
		main.add_child(HSeparator.new())
	if count == 0:
		_note(main,"没有匹配的联系人。可去启明港找小红，请她介绍小胡。")

func _form() -> void:
	_note(self,"ISA 登记费 200 Cr（不计入股本） · 自任经理 · 独资 10,000 股 · 可零注资")
	var inputs := _row(self)
	company_name = LineEdit.new()
	company_name.placeholder_text = "企业名称（1～24 字）"
	company_name.size_flags_horizontal = SIZE_EXPAND_FILL
	inputs.add_child(company_name)
	_note(inputs,"首笔注资")
	capital = _number(inputs)
	_button(inputs,"预览登记",_preview_registration)

func _preview_registration() -> void:
	var amount := int(capital.value)
	var title := company_name.text
	_confirm("登记「%s」 · 个人 %d → %d Cr，企业 0 → %d Cr，经理：你" % [title,state.credits,state.credits-service.FEE-amount,amount],service.register.bind(state,"player",title,amount,service.quote(state)))

func _confirm(message: String, command: Callable) -> void:
	pending = true
	_clear()
	_note(main,message,24)
	var actions := _row(main)
	_button(actions,"确认",_execute.bind(command)).grab_focus()
	_button(actions,"取消",_choose.bind(selected,section))

func _execute(command: Callable) -> void:
	if not is_inside_tree():
		return
	pending = false
	var result: Dictionary = command.call()
	feedback.text = result.reason
	if result.ok and mode == "register":
		company_name.clear()
		capital.value = 0
	notice.emit(result.reason)
	_refresh()

func _list() -> void:
	var ids := []
	if mode == "enterprise" and query.is_empty() and filter == 0 and not service.alerts(state).is_empty():
		var summaries := VBoxContainer.new()
		main.add_child(summaries)
		var list_container := main
		main = summaries
		_alerts()
		main = list_container
	for id in state.equity.investments("player"):
		var co := service.company(state,id)
		if not co or (not query.is_empty() and not (co.title + str(id)).containsn(query)):
			continue
		if mode == "enterprise" and (not service.authorized(state,id) or (filter == 1 and co.manager != "player") or (filter == 2 and co.manager == "player")):
			continue
		ids.append(id)
	if ids.is_empty():
		_note(main,"暂无匹配的非上市持股，可从金融应用登记企业。")
		return
	var pages := ceili(ids.size()/20.0)
	offset = clampi(offset,0,pages-1)
	var line := _row(main)
	_button(line,"上一页",_page.bind(-1)).disabled = offset == 0
	_note(line,"%d / %d · %d 家企业" % [offset+1,pages,ids.size()])
	_button(line,"下一页",_page.bind(1)).disabled = offset == pages-1
	for id in ids.slice(offset*20,offset*20+20):
		var co := service.company(state,id)
		var row := _row(main)
		_note(row,"%s · %.2f%% · 出资 %d · 已收股息 %d Cr · 经理 %s" % [co.title, state.equity.owners[id].player/100.0, co.contributed.player, co.payouts.get("player",0),state.equity.title(co.manager)])
		_button(row,"星查查",_jump.bind("eye",id))
		if service.authorized(state,id):
			_button(row,"管理",_jump.bind("enterprise",id))
		elif mode == "register":
			_button(row,"同比补资",_show_top_up.bind(co))

func _detail(co: CompanyState) -> void:
	var bar := _row(main)
	_button(bar,"‹ 企业列表",_choose.bind(""))
	for i in 4:
		_button(bar,["概况","资产与航次","人事与方针","股权与分红"][i],_choose.bind(selected,i))
	_note(main,"%s   /   ICB 余额 %d Cr · 累计利润 %+d · 已派 %d · %s · %s" % [co.title,state.ledger.cash(selected),co.realized,co.paid,state.equity.title(co.manager),service.POLICIES[co.policy]])
	var fleet := service.assets(state,selected)
	if section == 1 and not asset.is_empty():
		_button(main, "查看企业全部资产", _choose.bind(selected, 1))
	if section in [0,1]:
		if fleet.is_empty():
			_note(main,"空公司 · 请先补资或购买标准货船。")
		for ship in fleet:
			if section == 1 and not asset.is_empty() and asset != ship.id:
				continue
			_note(main,"%s · %s · %s" % [ship.title,ship.route(state),ship.status])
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
					picker.select(picker.item_count-1)
			row.add_child(picker)
			if _shipping_choice >= 0:
				picker.select(_shipping_choice)
			picker.item_selected.connect(func(index: int) -> void: _shipping_choice = index)
			_button(row,"标准货船 · 8 件 · 1,200 Cr",_purchase.bind(co))
		_button(main,"向企业补资",_show_top_up.bind(co))
	if section == 2:
		_note(main,"受托人不获股；报酬已含在运营费中。经理自动经营，只有控股者可任免。")
		for id in ["player"] + service.CANDIDATES:
			var p: PersonState = state.people[id]
			var label := "撤回委托" if id == "player" else "委托给 %s · 风险偏好 %d · %s" % [p.title,p.risk,p.job]
			var policy_index := 0 if p.risk < 35 else (2 if p.risk > 65 else 1)
			_button(main,label,_confirm.bind(label + " / " + service.POLICIES[co.policy if id == "player" else policy_index],service.appoint.bind(state,"player",selected,id))).disabled = co.manager == id or (id != "player" and p.job != "待聘")
		if co.manager == "player":
			var row := _row(main)
			for i in 3:
				_button(row,service.POLICIES[i],_execute.bind(service.policy.bind(state,"player",selected,i,co.expansion)))
			_button(row,"禁止受托扩张" if co.expansion else "允许受托扩张",_execute.bind(service.policy.bind(state,"player",selected,co.policy,not co.expansion)))
	if section == 3:
		for holder in state.equity.owners[selected]:
			_note(main,"%s · %.2f%%" % [state.equity.title(holder),state.equity.owners[selected][holder]/100.0])
		_button(main,"原比例补资",_show_top_up.bind(co))
		_button(main,"星查查",_jump.bind("eye",selected))
		if co.manager == "player":
			var cap := service.distributable(state,co)
			_note(main,"可发 %d Cr · 每 10 周期一次 · 留存 %d Cr" % [cap,service.reserve(state,co)])
			var row := _row(main)
			var amount := _number(row)
			amount.value = floori(cap*0.3) if _payout_choice < 0 else _payout_choice
			amount.value_changed.connect(func(value: float) -> void: _payout_choice = int(value))
			_button(row,"预览派息",_pay.bind(co,amount))

func _note_trip(trip: Dictionary, highlighted: bool = false) -> void:
	var commodity: CommodityDef = state.commodities.get(trip.item)
	var title := commodity.display_name if commodity else "空载"
	var label := _note(main,"%s#%d  %s → %s  /  %s ×%d · 采购 %d + 航费 %d · 卖款 %d · 重建 %d · 净 %+d Cr %s" % [
		"相关航次 · " if highlighted else "", trip.trip, state.wells[trip.from].display_name,
		state.wells[trip.to].display_name,title,trip.qty,trip.cost,trip.fee,trip.sale,
		trip.repair,trip.net,"全损" if trip.loss else ""],18)
	if highlighted:
		label.modulate = Color("#efbb69")

func _pay(co: CompanyState, amount: SpinBox) -> void:
	_confirm("%s 按直接持股派息 %d Cr · 公司余额 %d → %d" % [co.title,amount.value,state.ledger.cash(selected),state.ledger.cash(selected)-amount.value],service.distribute.bind(state,"player",selected,int(amount.value),service.quote(state)))

func _purchase(co: CompanyState) -> void:
	var well: String = state.wells.keys()[picker.selected]
	var cash := state.ledger.cash(selected)
	_confirm("%s 购买并持有标准货船，交付至 %s · 公司 %d → %d Cr，建议另留 %d Cr" % [co.title,state.wells[well].display_name,cash,cash-service.PRICE,service.working_capital(state,co.policy)],service.buy_ship.bind(state,"player",selected,well,service.quote(state)))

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
		step = total / maxi(1,a)
	_note(main,co.title + " · 全体股东合计出资，须为 %d Cr 的整数倍。" % step)
	var row := _row(main)
	var amount := _number(row)
	amount.step = step
	amount.value = step
	_button(row,"预览",_top_up.bind(co,amount))
	_button(row,"取消",_choose.bind(selected,section))

func _top_up(co: CompanyState, amount: SpinBox) -> void:
	var share := roundi(amount.value*state.equity.owners[co.id].player/EquityGraph.TOTAL)
	_confirm("个人出资 %d，余额 %d → %d Cr · 合伙人出资 %d · %s 余额 %d → %d Cr" % [share,state.credits,state.credits-share,amount.value-share,co.title,state.ledger.cash(co.id),state.ledger.cash(co.id)+amount.value],service.top_up.bind(state,"player",co.id,int(amount.value),service.quote(state)))
