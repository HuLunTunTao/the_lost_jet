extends "res://scripts/test/enterprise_checks.gd"

func _side(which: MouseButton) -> void:
	for pressed in [true,false]:
		var event := InputEventMouseButton.new()
		event.button_index = which
		event.pressed = pressed
		root.push_input(event,true)

func _run() -> void:
	var s := UniverseState.create_new()
	var shell: TabletShell = load("res://scene/ui/component/tablet/tablet_shell.tscn").instantiate()
	shell.setup(s)
	root.add_child(shell)
	await process_frame
	await process_frame
	shell.select_app(&"starmap")
	await process_frame
	shell._navigate(GovernanceMoney.request(&"qiming_hub"))
	await process_frame
	var back := shell.status.get_node("Nav/Back") as Button
	var forward := shell.status.get_node("Nav/Forward") as Button
	check(back.text=="〈 返回" and forward.text=="前进 〉","统一返回与前进按钮")
	check(shell.manager.active==&"governance" and forward.disabled,
		"从星图进入治理后只有返回可用")
	var governance := shell.get_active_app_node() as RegionalDashboard
	governance._show(&"influence")
	await process_frame
	check(governance.pane==&"influence","治理子面板打开")
	_side(MOUSE_BUTTON_XBUTTON1)
	await process_frame
	check(shell.manager.active==&"governance" and governance.pane.is_empty(),
		"鼠标后退键先收起子面板")
	back.pressed.emit()
	await process_frame
	check(shell.manager.active==&"starmap","标题栏返回按钮回到来源星图")
	check(not forward.disabled,"返回后前进按钮启用")
	_side(MOUSE_BUTTON_XBUTTON2)
	await process_frame
	check(shell.manager.active==&"governance" and forward.disabled,
		"鼠标前进键恢复治理页")
	_side(MOUSE_BUTTON_XBUTTON1)
	await process_frame
	check(shell.manager.active==&"starmap","鼠标后退键在非知识库页面生效")
	forward.pressed.emit()
	await process_frame
	check(shell.manager.active==&"governance","标题栏前进按钮恢复治理页")
	shell._toggle("Tasks")
	await process_frame
	check(shell.overlay.visible,"任务面板打开")
	_side(MOUSE_BUTTON_XBUTTON1)
	await process_frame
	check(not shell.overlay.visible and shell.manager.active==&"governance",
		"鼠标后退键优先关闭浮层")
	shell.restore_time()
	shell.queue_free()
	await process_frame
	done("tablet_navigation")
