extends "res://scripts/test/governance_test_kit.gd"

const PATH := "res://scene/ui/component/tablet/tablet_shell.tscn"
var _screen: TabletShell

func _run() -> void:
	var s := UniverseState.create_new()
	var company := charter_company(s,"向晨运输")
	var r := charter_open(s)
	var starting_term := r.term
	_screen = load(PATH).instantiate() as TabletShell
	_screen.setup(s)
	root.add_child(_screen)
	await process_frame
	_screen.select_app(&"starmap")
	await process_frame
	var map := _screen.get_active_app_node() as StarmapPanel
	map._select_well(GovernanceService.RIM)
	await process_frame
	var summary := map.get_node("%Governance") as RegionSummary
	check(summary.visible and summary.get_node("%Tax").text.contains("1%"), "星图显示实际税率")
	summary.get_node("%Open").pressed.emit()
	await process_frame
	var gov := _screen.get_active_app_node() as RegionalDashboard
	if not gov:
		check(false,"星图治理入口")
		done("governance_ui")
		return
	check(gov.well_id==r.well and not gov.get_node("%Policy").visible,"公开只读")
	gov.get_node("%ShowCharter").pressed.emit()
	await process_frame
	check(gov.pane==&"charter","申请面板")
	gov.get_node("%Charter/Offer").pressed.emit()
	await process_frame
	check(gov.pane==&"confirm" and gov.get_node("%ConfirmCash").text.contains("300"),"付款结构")
	var old_balance := s.ledger.cash(company)
	_screen._back()
	check(gov.pane==&"charter" and s.ledger.cash(company)==old_balance,"就地取消")
	gov.get_node("%Charter/Offer").pressed.emit()
	gov.get_node("%Confirm").pressed.emit()
	await process_frame
	check(r.reservation.get("company")==company and not gov.get_node("%Policy").visible,"付费不立刻取得治理权")
	advance(s,r.deadline-s.economy.cycle)
	await process_frame
	check(r.holder==company and gov.get_node("%Policy").visible,"到期后治理编辑栏")
	var editor := gov.get_node("%Policy") as RegionalPolicyEditor
	editor.get_node("%Rate").value = 4
	editor.get_node("%Apply").pressed.emit()
	await process_frame
	check(r.pending.rate==400 and r.tax_bps!=400,"政策通过真实控件排程")
	advance(s,1)
	check(r.tax_bps==400,"政策同步")
	gov.get_node("%ShowLedger").pressed.emit()
	await process_frame
	check(gov.get_node("%LedgerRows").get_child_count()<=12,"财政流水按页")
	_screen._back()
	gov.get_node("%ShowDelegates").pressed.emit()
	var picker := gov.get_node("%Delegation/Officer") as OptionButton
	check(picker.item_count>1,"具名负责人候选")
	if picker.item_count>1:
		picker.select(1)
		picker.item_selected.emit(1)
		gov.get_node("%Delegation/Assign").pressed.emit()
		check(not r.administrator.is_empty(),"委任按钮生效")
		gov.get_node("%ShowDelegates").pressed.emit()
		picker.select(0)
		picker.item_selected.emit(0)
		gov.get_node("%Delegation/Assign").pressed.emit()
		check(r.administrator.is_empty(),"撤任按钮生效")
	_screen._navigate(GovernanceMoney.request(r.well,starting_term))
	await process_frame
	gov = _screen.get_active_app_node() as RegionalDashboard
	check(not gov.get_node("%Policy").visible and gov.get_node("%Feedback").text.contains("旧任期"),"旧消息不保留权限")
	gov.get_node("%Chart").grab_focus()
	var chart := gov.get_node("%Chart") as FiscalChart
	var key := InputEventAction.new()
	key.action = &"ui_left"
	key.pressed = true
	var index := chart.selected
	chart._gui_input(key)
	check(chart.has_focus() and chart.selected==maxi(0,index-1),"键盘图表可用")
	await _capture("governance-review")
	await _narrow(s)
	_invoice(s)
	_screen.restore_time()
	_screen.queue_free()
	done("governance_ui")

func _capture(name_text: String) -> void:
	var output := OS.get_environment("GOVERNANCE_SCREENSHOT_DIR")
	if output.is_empty() or DisplayServer.get_name()=="headless":
		return
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	image.save_png(output.path_join(name_text+".png"))

func _narrow(s: UniverseState) -> void:
	var list := load("res://scene/ui/component/tablet/app/governance/region_detail.tscn") as PackedScene
	var dashboard := list.instantiate() as RegionalDashboard
	dashboard.setup(s,_screen.manager._visual_service())
	dashboard.theme = _screen.theme
	var stage := Control.new()
	stage.size = Vector2(690, 680)
	root.add_child(stage)
	stage.add_child(dashboard)
	dashboard.size = stage.size
	for i in 3:
		await process_frame
	var host := dashboard.get_node("%Scroll") as ScrollContainer
	var body := dashboard.get_node("%Main") as VBoxContainer
	check(dashboard.get_node("%Metrics").columns==2 and dashboard.get_node("%Columns").vertical,
		"窄内容区变两列及纵向分区")
	check(body.size.x <= host.size.x+1.0,"窄区无横向内容溢出")
	for i in 200:
		var well := GravityWellDef.new()
		well.well_id = StringName("sim_%03d" % i)
		s.wells[well.well_id]=well
	dashboard.refresh()
	check(dashboard.get_node("%RegionPicker").item_count==5,"200 非治理井不批量创建财政页")
	await _capture("governance-narrow")
	stage.queue_free()

func _invoice(s: UniverseState) -> void:
	var ticket := (load("res://scene/ui/component/tablet/app/trade/ticket.tscn") as PackedScene).instantiate() as TradeTicketPanel
	s.docked_station_id=&"qiming_station"
	s.cargo[&"fusion_cell"]=2
	ticket.setup(s,&"qiming_station")
	root.add_child(ticket)
	ticket.select_commodity(&"fusion_cell")
	ticket._set_mode(false)
	var preview := s.preview_sell(&"qiming_station",&"fusion_cell",1)
	var cash := s.credits
	ticket._confirm_btn.pressed.emit()
	var actual := ticket.get_node("%LastSale")
	check(actual.visible and s.credits==cash+preview.receipt.net and actual.get_node("Rows/NetRow/Net").text==GovernanceMoney.amount(preview.receipt.net),
		"实际玩家按钮成交、票据与账本净额一致")
	actual.get_node("Rows/TaxRow/TaxToggle").pressed.emit()
	check(actual.get_node("Rows/Allocation").visible,"税行可展开分成")
	ticket.queue_free()
