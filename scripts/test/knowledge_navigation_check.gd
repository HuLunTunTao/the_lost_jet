extends "res://scripts/test/enterprise_checks.gd"

func _run() -> void:
	var s := WellTestFixtures.multi()
	var shell: TabletShell = load("res://scene/ui/component/tablet/tablet_shell.tscn").instantiate()
	s.docked_station_id = &"qiming_station"
	shell.setup(s,{"station_id":s.docked_station_id,"allow_trade":true,"allow_refit":true})
	root.add_child(shell)
	await process_frame
	shell.select_app(&"starmap")
	var map := shell.get_active_app_node() as StarmapPanel
	map.get_node("%Destination").pressed.emit()
	var page := shell.get_active_app_node() as CodexPage
	check(page != null and page.subject=="well/qiming_hub","真实星图名称进入井页")
	if page:
		var key := "planet/qiming_hub/planet"
		var button := page.body.find_child("Entry_"+key.sha256_text().left(18)+"_*",false,false) as LinkButton
		check(button != null,"井页有实体链接")
		if button: button.pressed.emit()
		check(page.subject==key,"星球页")
		page.get_node("%Back").pressed.emit()
		check(page.subject=="well/qiming_hub","返回井页")
		page.get_node("%Back").pressed.emit()
		check(shell.get_active_app_node()==map,"返回原星图")
		map.get_node("%Bodies/Planets/Value").pressed.emit()
		check(page.filter_id=="planet","类型筛选深链")
		page.get_node("%Back").pressed.emit()
		shell.select_app(&"codex")
		page._go("","home")
		page.search_box.text = "电池"
		page.search_box.text_submitted.emit("电池")
		check(page.mode == "search" and page.query == "电池","中文搜索入口")
		page._go("commodity/fusion_cell")
		page._go("mechanic/trade")
		page.get_node("%Back").pressed.emit()
		page.get_node("%Back").pressed.emit()
		check(page.mode=="search" and page.query=="电池","搜索返回恢复")
		shell.select_app(&"trade")
		var trade := shell.get_active_app_node() as TradePanel
		trade._select_commodity(&"fusion_cell")
		trade._ticket._change_quantity(1)
		var qty := trade._ticket._quantity
		var balance := s.credits
		trade._ticket._name_label.pressed.emit()
		check(page.subject=="commodity/fusion_cell" and s.credits==balance,"交易商品链接不成交")
		var m := s.market_for(s.docked_station_id)
		m.entries[&"fusion_cell"]["stock"] = 80
		s.market_changed.emit()
		page.get_node("%Back").pressed.emit()
		check(shell.get_active_app_node()==trade and trade._ticket._quantity==qty and trade._ticket._requote,"票据保留数量并要求重新报价")
		trade._ticket._name_label.pressed.emit()
		s.docked_station_id = &""
		page.get_node("%Back").pressed.emit()
		check(shell.manager.active != &"trade","失效服务跳过")
		s.docked_station_id = &"qiming_station"
		shell.select_app(&"refit")
		var refit := shell.get_active_app_node() as RefitPanel
		var link := refit._weapon_shop_box.find_children("*","LinkButton",true,false)[0] as KnowledgeLink
		link.pressed.emit()
		check(page.subject.begins_with("weapon/") and s.credits==balance,"改装型号链接不购买")
		var n0 := page.get_child_count()
		var measurements := PackedInt64Array()
		for i in 100:
			var begin := Time.get_ticks_usec()
			page._go("well/qiming_hub" if i%2 else "commodity/fusion_cell")
			measurements.append(Time.get_ticks_usec()-begin)
			if i%5 == 0:
				shell.select_app(&"home")
				shell.select_app(&"codex")
			await process_frame
		measurements.sort()
		print("knowledge_navigation page-text headless P95 us=",measurements[94])
		check(page.get_child_count()<=n0+1 and shell.manager.history.size()<=50,"切页 100 次、挂起恢复 20 次")
	shell.queue_free()
	await process_frame
	done("knowledge_navigation")
