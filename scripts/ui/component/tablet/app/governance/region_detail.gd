class_name RegionalDashboard
extends VBoxContainer

signal navigate(request: TabletOpenRequest)
signal knowledge_requested(key: String, filter: String)
signal back_requested

const ROW := preload("res://scene/ui/component/tablet/app/governance/ledger_row.tscn")
var well_id: StringName = &"qiming_hub"
var pane: StringName
var state: UniverseState
var visuals: WellVisualService
var _region: RegionalState
var _focused_term := 0
var _show_stale := false
var _offer: Dictionary = {}
var _candidate_company: StringName
var _company_query := ""
var _ledger_page := 0
var _treasury_cache := ""
var _director: StringName
var _strategy := 1

func setup(s: UniverseState, images: WellVisualService) -> void:
	state = s
	visuals = images

func _ready() -> void:
	%Back.pressed.connect(func(): if not panel_back(): back_requested.emit())
	%Holder.pressed.connect(_holder)
	%ShowCharter.pressed.connect(_show.bind(&"charter"))
	%ShowLedger.pressed.connect(_show.bind(&"ledger"))
	%ShowDelegates.pressed.connect(_show.bind(&"delegates"))
	(%Policy as RegionalPolicyEditor).apply_requested.connect(_save_policy)
	(%Chart as FiscalChart).sample_changed.connect(_sample)
	%Charter.get_node("Offer").pressed.connect(_quote)
	%Charter.get_node("Register").pressed.connect(_register)
	%Charter.get_node("Company").item_selected.connect(_pick_company)
	%Charter.get_node("Find").text_changed.connect(_filter_companies)
	%Delegation.get_node("Officer").item_selected.connect(_pick_director)
	%Delegation.get_node("Strategy").item_selected.connect(func(i: int): _strategy = i)
	%Delegation.get_node("Assign").pressed.connect(_assign)
	%Confirm.pressed.connect(_confirm)
	%Cancel.pressed.connect(_show.bind(&""))
	%Prev.pressed.connect(_ledger_step.bind(-1))
	%Next.pressed.connect(_ledger_step.bind(1))
	for entry in ["全部收支","仅收入","仅支出"]:
		%LedgerFilter.add_item(entry)
	%LedgerFilter.item_selected.connect(func(_i: int): _ledger_page = 0; _ledger())
	for entry in ["商业优先  ·  1%","均衡  ·  3%","收益优先  ·  5%"]:
		%Delegation.get_node("Strategy").add_item(entry)
	%RegionPicker.item_selected.connect(_pick_region)
	state.market_changed.connect(refresh)
	visibility_changed.connect(refresh)
	resized.connect(_layout)
	_layout()
	refresh()

func _layout() -> void:
	%Metrics.columns = 2 if size.x < 850.0 else 4
	(%Columns as BoxContainer).vertical = size.x < 920.0
	%Portrait.visible = size.x >= 760.0

func open_request(req: TabletOpenRequest) -> void:
	var next := req.well_id if not req.well_id.is_empty() else StringName(req.subject)
	if state.get_well(next):
		well_id = next
		_focused_term = req.term_id
		_show_stale = req.term_id > 0 and (not state.governance.region(next) or state.governance.region(next).term > req.term_id)
		if not req.company_id.is_empty(): _candidate_company = req.company_id
		pane = &"" if _show_stale else req.page
		_offer.clear()
		_treasury_cache = ""
	refresh()
	if not pane.is_empty(): _focus_sheet.call_deferred()

func refresh() -> void:
	if not is_inside_tree() or not is_visible_in_tree():
		return
	var well := state.get_well(well_id)
	if not well:
		well_id = state.current_well_id
		well = state.current_well()
	if not well:
		return
	_region = state.governance.region(well_id)
	_set_picker()
	%Title.text = well.display_name
	%Title.tooltip_text = well.display_name
	(%Portrait as FieldDiagram).configure(state,KnowledgeRef.key("well",well_id),visuals)
	var faction := state.get_controlling_faction(well_id)
	%Holder.text = faction.display_name if faction else "暂无治理主体"
	%Holder.tooltip_text = %Holder.text
	%Holder.disabled = not faction
	%Badge.texture = faction.badge if faction and faction.badge else GovernanceService.NEUTRAL
	%RiskValue.text = GovernanceMoney.risk(state.get_well_danger(well_id))
	%RateValue.text = GovernanceMoney.percent(state.governance.basis_points(well_id))
	var transit := _region != null and _region.deadline >= 0
	%Authority.text = "ISA  /  企业特许" if transit else ("地方政府  /  正式治权" if _region else "公开航行区域")
	%TermMeter.visible = transit
	if transit:
		var left := maxi(0,_region.deadline-state.economy.cycle)
		%Term.text = "任期 %02d  ·  剩余 %d 周期" % [_region.term,left]
		%TermMeter.value = 100.0*left/maxi(1,_region.deadline-_region.start)
	else:
		%Term.text = "长期治权" if _region else "暂无地方税与财政活动"
	%GrossValue.text = GovernanceMoney.amount(_region.activity.gross if _region else 0)
	%BalanceValue.text = GovernanceMoney.amount(state.governance.treasury_balance(state,well_id)) if _region else "—"
	if _focused_term > 0 and _region and _focused_term < _region.term:
		_show_stale = true
	if _show_stale:
		%Feedback.text = "此入口对应旧任期。当前区域为只读；请从当前星图重新进入。"
	elif _region and _focused_term > _region.term:
		%Feedback.text = "预约尚未生效，现任仍在管理此区域。"
	var editable := not _show_stale and state.governance.can_manage(state,_region)
	%ShowLedger.visible = editable
	%Policy.visible = editable
	%ShowDelegates.visible = not _show_stale and transit and state.governance.majority(state,_region.holder)
	%ShowCharter.visible = transit or well_id == GovernanceService.RIM
	if editable:
		(%Policy as RegionalPolicyEditor).bind(state,_region)
	var rows: Array[Dictionary] = []
	if _region:
		rows = _region.periods
		var last: Dictionary = rows.back() if not rows.is_empty() else {}
		var actual := int(last.get("actual",-1))
		var label_text := "计划 %s档  ·  %s / 期" % [GovernanceService.SERVICE[_region.service],GovernanceMoney.amount(GovernanceService.COST[_region.service])]
		if actual >= 0:
			label_text += "\n上期实付 %s · %s档" % [GovernanceMoney.amount(last.cost),GovernanceService.SERVICE[actual]]
		%ServiceStatus.text = label_text
		%Context.text = ("后台风险已改善；实地单位变化在下次进井应用。" if _region.improvement else "风险随实付安保变化，连续五期充足可降一档。")
		if _region.improvement and well.danger_level == 0:
			%Context.text = "本井基础风险已是最低；投入不会进一步降低。"
		(%Distribution as FiscalSplit).bind(_region.activity.retained,_region.activity.share)
	else:
		%ServiceStatus.text = "无公共财政"
		%Context.text = "这处航行区域目前不征收地方交易税。"
		(%Distribution as FiscalSplit).bind(0,0)
	var count := mini(12,rows.size())
	var past := mini(12, maxi(0,rows.size()-12))
	if past >= 12:
		var newer := _sum(rows.slice(-12),"gross")
		var older := _sum(rows.slice(-24,-12),"gross")
		%Samples.text = "近 12 期  ·  与前 12 期差 %s" % GovernanceMoney.amount(newer-older)
	else:
		%Samples.text = "近 12 期  ·  已结算 %d / 12 期" % count
	(%Chart as FiscalChart).bind(rows,state.economy.cycle,well_id)
	if pane == &"ledger" and not editable or pane == &"delegates" and not %ShowDelegates.visible:
		pane = &""
		%Feedback.text = "当前任期权限已失效，已返回区域概览。"
	if pane == &"confirm" and (_show_stale or not _region or _region.term != _offer.get("term",0)):
		pane = &"charter"
		_offer.clear()
		%Feedback.text = "报价任期已结束，请重新查看。"
	_update_pane()

func _set_picker() -> void:
	if %RegionPicker.item_count == 0:
		for id in state.governance.regions:
			%RegionPicker.add_item(state.get_well(id).display_name)
			%RegionPicker.set_item_metadata(%RegionPicker.item_count-1,id)
	for i in %RegionPicker.item_count:
		if %RegionPicker.get_item_metadata(i) == well_id:
			%RegionPicker.select(i)
			return
	%RegionPicker.select(-1)

func _pick_region(i: int) -> void:
	well_id = %RegionPicker.get_item_metadata(i)
	_focused_term = 0
	_show_stale = false
	_treasury_cache = ""
	%Feedback.text = ""
	_show(&"")

func _sum(rows: Array, key: String) -> int:
	var total := 0
	for row in rows: total += int(row[key])
	return total

func _holder() -> void:
	var ref := state.governance.holder_ref(well_id)
	if ref.is_empty():
		var profile := state.get_controlling_faction(well_id)
		if profile: ref = KnowledgeRef.key("faction",profile.id)
	if not ref.is_empty(): knowledge_requested.emit(ref,"")

func _sample(row: Dictionary) -> void:
	%Point.text = "当前样本暂无已结算数据" if row.is_empty() else "T+%d  ·  %s  ·  %d 趟交付  ·  税率 %s" % [
		row.cycle,GovernanceMoney.amount(row.gross),row.arrivals,GovernanceMoney.percent(row.rate)]

func _show(next: StringName) -> void:
	pane = next
	if next != &"confirm": _offer.clear()
	_update_pane()
	if next != &"": _focus_sheet.call_deferred()

func panel_back() -> bool:
	if pane.is_empty():
		return false
	_show(&"charter" if pane == &"confirm" else &"")
	return true

func _focus_sheet() -> void:
	if not is_visible_in_tree(): return
	match pane:
		&"charter": %Charter.get_node("Find").grab_focus()
		&"ledger": %LedgerFilter.grab_focus()
		&"delegates": %Delegation.get_node("Officer").grab_focus()
		&"confirm": %Cancel.grab_focus()

func _update_pane() -> void:
	%Sheet.visible = not pane.is_empty()
	%Charter.visible = pane == &"charter"
	%Treasury.visible = pane == &"ledger"
	%Delegation.visible = pane == &"delegates"
	%ConfirmTitle.visible = pane == &"confirm"
	%ConfirmCash.visible = %ConfirmTitle.visible
	%ConfirmTerms.visible = %ConfirmTitle.visible
	%Confirm.visible = %ConfirmTitle.visible
	%Cancel.visible = not pane.is_empty()
	match pane:
		&"charter": _charter()
		&"ledger": _ledger()
		&"delegates": _delegate_panel()

func _register() -> void:
	var request := TabletOpenRequest.new(&"enterprise",&"link","player")
	request.page = &"register"
	navigate.emit(request)

func _filter_companies(value: String) -> void:
	_company_query = value.strip_edges()
	_charter()

func _pick_company(i: int) -> void:
	_candidate_company = %Charter.get_node("Company").get_item_metadata(i)
	_charter(false)

func _charter(rebuild := true) -> void:
	if not _region:
		return
	var ids: Array[StringName] = []
	for id in state.equity.investments("player"):
		if state.enterprise.company(state,id) and (_company_query.is_empty() or state.equity.title(id).containsn(_company_query)):
			ids.append(id)
	ids.sort()
	if rebuild:
		%Charter.get_node("Company").clear()
		var index := 0
		for id in ids:
			%Charter.get_node("Company").add_item(state.equity.title(id))
			%Charter.get_node("Company").set_item_metadata(%Charter.get_node("Company").item_count-1,id)
			if id == _candidate_company: index = %Charter.get_node("Company").item_count-1
		if not ids.is_empty():
			%Charter.get_node("Company").select(index)
			_candidate_company = ids[index]
	var terms := "每任 %d 周期 · %s 分成" % [GovernanceService.TERM_LENGTH,GovernanceMoney.percent(GovernanceService.SHARE)]
	if not _region.reservation.is_empty():
		terms += "\n下一任已预约 · " + state.equity.title(_region.reservation.company)
	elif state.governance.is_open(_region,state.economy.cycle):
		terms += "\n申请开放至 T+%d（不含）" % _region.deadline
	elif _region.deadline >= 0:
		terms += "\nT+%d 开放申请" % (_region.deadline-GovernanceService.WINDOW)
	%Charter.get_node("CharterTerms").text = terms
	var q := state.governance.qualification(state,_candidate_company) if not ids.is_empty() else {}
	%Charter.get_node("SelectInfo").text = "请选择付款企业" if q.is_empty() else state.equity.title(q.id)
	%Charter.get_node("ControlRow/Control").text = "直属过半" if q.get("control",false) else "需直属过半"
	%Charter.get_node("ShipsRow/Ships").text = "%d / 1" % int(q.get("ships",0))
	%Charter.get_node("TripsRow/Trips").text = "%d / 3" % int(q.get("trips",0))
	%Charter.get_node("CashRow/Cash").text = "—" if q.is_empty() else ("缺 " + GovernanceMoney.amount(q.shortfall) if q.shortfall else GovernanceMoney.amount(q.cash-GovernanceService.PRICE))
	%Charter.get_node("Fees/Fee").text = GovernanceMoney.amount(GovernanceService.PRICE)
	var recent := _region.periods.slice(-12)
	if not recent.is_empty():
		var low := AccountLedger.LIMIT
		var high := 0
		for sample in recent:
			var estimate := GovernanceService.portion(sample.tax,GovernanceService.SHARE)*GovernanceService.TERM_LENGTH
			low = mini(low,estimate)
			high = maxi(high,estimate)
		%Charter.get_node("Estimate").text = "%d 期样本：按最低/最高单期推算，任期分成 %s ～ %s。无收益保证。" % [
			recent.size(),GovernanceMoney.amount(low),GovernanceMoney.amount(high)]
	else:
		%Charter.get_node("Estimate").text = "历史样本不足。分成不保证覆盖特许费。"
	%Charter.get_node("Register").visible = state.equity.investments("player").keys().all(func(id): return not state.enterprise.company(state,id))
	%Charter.get_node("Offer").disabled = _show_stale or not bool(q.get("ok",false)) or not state.governance.is_open(_region,state.economy.cycle) or not _region.reservation.is_empty()

func _quote() -> void:
	var quote := state.governance.charter_quote(state,well_id,_candidate_company)
	if not quote.ok:
		%Feedback.text = quote.reason
		return
	_offer = quote
	%ConfirmTitle.text = "确认由企业支付特许费"
	%ConfirmCash.text = "%s  ·  %s" % [state.equity.title(quote.company),GovernanceMoney.amount(quote.fee)]
	%ConfirmCash.tooltip_text = %ConfirmCash.text
	%ConfirmTerms.text = "付款后余额 %s。T+%d 接任，T+%d 截止，分成 %s。付款不立即授予治理权。" % [
		GovernanceMoney.amount(state.ledger.cash(quote.company)-quote.fee),quote.start,quote.end,GovernanceMoney.percent(quote.share)]
	_show(&"confirm")

func _confirm() -> void:
	if _offer.is_empty():
		return
	var exact := _offer
	_offer = {}
	var result := state.governance.reserve_charter(state,exact)
	%Feedback.text = result.reason
	_show(&"" if result.ok else &"charter")

func _save_policy(term: int, version: int, bps: int, budget: int) -> void:
	var result := state.governance.policy(state,well_id,&"player",term,version,bps,budget)
	%Feedback.text = result.reason
	if result.ok:
		(%Policy as RegionalPolicyEditor).accepted()
		refresh()

func _ledger_step(step: int) -> void:
	_ledger_page = maxi(0,_ledger_page+step)
	_ledger()

func _ledger() -> void:
	if not state.governance.can_manage(state,_region) or _show_stale:
		return
	var data := state.governance.transactions(state,_region,_ledger_page,%LedgerFilter.selected)
	var stamp := "%s/%d/%d/%d" % [well_id, _ledger_page, %LedgerFilter.selected, state.ledger.sequence]
	if stamp == _treasury_cache:
		return
	_treasury_cache = stamp
	for child in %LedgerRows.get_children():
		%LedgerRows.remove_child(child)
		child.queue_free()
	for row: Dictionary in data:
		var line := ROW.instantiate() as TreasuryRow
		%LedgerRows.add_child(line)
		line.bind(row,_region.treasury)
	%Prev.disabled = _ledger_page <= 0
	%Next.disabled = state.governance.transactions(state,_region,_ledger_page+1,%LedgerFilter.selected).is_empty()

func _pick_director(index: int) -> void:
	_director = %Delegation.get_node("Officer").get_item_metadata(index)

func _delegate_panel() -> void:
	if not _region:
		return
	%Delegation.get_node("Current").text = ("当前由企业亲管" if _region.administrator.is_empty() else state.people[_region.administrator].title) + " · " + _region.note
	var selected := 0
	%Delegation.get_node("Officer").clear()
	%Delegation.get_node("Officer").add_item("企业亲管（撤销地区负责人）")
	%Delegation.get_node("Officer").set_item_metadata(0,&"")
	for id: String in state.governance.delegates(state,_region):
		var p: PersonState = state.people[id]
		%Delegation.get_node("Officer").add_item(p.title + "  ·  " + p.job)
		var row: int = %Delegation.get_node("Officer").item_count-1
		%Delegation.get_node("Officer").set_item_metadata(row,p.id)
		if p.id == _director: selected = row
	%Delegation.get_node("Officer").select(selected)
	%Delegation.get_node("Strategy").select(_strategy)

func _assign() -> void:
	var result := state.governance.assign(state,well_id,_region.term,_director,_strategy)
	%Feedback.text = result.reason
	if result.ok: _show(&"")
