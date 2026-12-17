extends "res://scripts/test/enterprise_checks.gd"

const SHELL := preload("res://scene/ui/component/tablet/tablet_shell.tscn")


func _joy(button: JoyButton, pressed: bool = true) -> void:
	var event := InputEventJoypadButton.new()
	event.button_index = button
	event.pressed = pressed
	root.push_input(event, true)


func _run() -> void:
	var s := UniverseState.create_new()
	for file in [
		"01-lunar",
		"02-transit",
		"03-binary",
		"04-voyager",
		"05-signal",
		"06-orbit",
		"07-horizon",
		"08-return",
		"09-pulsar",
		"10-sails"
	]:
		var illustration := load("res://resource/ui/tablet/motion/%s.tres" % file) as TabletArtwork
		check(
			illustration != null and illustration.atlas != null and not illustration.layers.is_empty(), "动效资源 " + file
		)
	var before := Engine.time_scale
	var shell := SHELL.instantiate() as TabletShell
	shell.setup(s)
	root.add_child(shell)
	await process_frame
	await process_frame
	check(shell.active_app_id() == &"home", "首次进入桌面")
	check(shell.desktop.get_node("Grid").get_child_count() == 3, "默认图标去重")
	shell._menu(&"enterprise")
	shell._action(&"Pin")
	check(s.pins.size() == 4 and not s.tablet.desktop.has(&"enterprise"), "固定到 Dock")
	var original := s.pins.duplicate()
	shell._menu(&"finance")
	shell._action(&"Move")
	shell._back()
	check(original == s.pins, "取消整理")
	shell._menu(&"finance")
	shell._action(&"Move")
	shell._swap(&"enterprise")
	check(s.pins.has(&"finance") and s.tablet.desktop.has(&"enterprise"), "跨区交换")
	shell.select_app(&"enterprise")
	var app := shell.get_active_app_node()
	app._register()
	app.company_name.text = "流星航运"
	shell.select_app(&"finance")
	check(not app.can_process() and not app.visible, "后台页面暂停")
	_joy(JOY_BUTTON_LEFT_SHOULDER)
	_joy(JOY_BUTTON_LEFT_SHOULDER, false)
	check(shell.get_active_app_node() == app and app.company_name.text == "流星航运", "肩键恢复草稿")
	_joy(JOY_BUTTON_LEFT_SHOULDER)
	shell._shoulder -= 351
	shell._process(0.01)
	_joy(JOY_BUTTON_LEFT_SHOULDER, false)
	check(shell.dock.is_ancestor_of(root.gui_get_focus_owner()) and shell.active_app_id() == &"enterprise", "长按聚焦 Dock")
	_joy(JOY_BUTTON_B)
	_joy(JOY_BUTTON_Y)
	check(shell.inbox.is_visible_in_tree(), "消息快捷键")
	_joy(JOY_BUTTON_B)
	check(not shell.overlay.visible, "返回关闭抽屉")
	shell.restore_time()
	shell.queue_free()
	await process_frame
	check(is_equal_approx(Engine.time_scale, before), "关闭恢复时间")
	shell = SHELL.instantiate()
	shell.setup(s)
	root.add_child(shell)
	await process_frame
	check(shell.active_app_id() == &"enterprise" and shell.get_active_app_node().company_name.text == "流星航运", "重新打开恢复")
	await process_frame
	var dock_rect: Rect2 = shell.dock.get_global_rect()
	var pinned := shell.dock.get_node("Pinned/starmap") as Button
	var launcher_rect := pinned.get_global_rect()
	var system_rect: Rect2 = shell.dock.get_node("home").get_global_rect()
	var enterprise := shell.dock.get_node("Running/enterprise") as Button
	var temporary_rect := enterprise.get_global_rect()
	for id in [&"profile", &"social", &"contacts", &"starmap", &"finance"]:
		shell.select_app(id)
		await process_frame
		check(shell.dock.get_global_rect() == dock_rect, "页面切换改变 Dock 位置")
		check(
			shell.dock.get_node("Pinned/starmap") == pinned and pinned.get_global_rect() == launcher_rect, "固定图标发生重建或移动"
		)
		check(shell.dock.get_node("home").get_global_rect() == system_rect, "Home 位置漂移")
		check(
			shell.dock.get_node("Running/enterprise") == enterprise and enterprise.get_global_rect() == temporary_rect,
			"最近使用顺序导致图标跳动"
		)
	await create_timer(0.3, true, false, true).timeout
	check(
		shell.manager.host.position.is_zero_approx() and is_equal_approx(shell.manager.host.modulate.a, 1.0),
		"快速切换后过渡未复位"
	)
	check(shell.dock.get_node("Running").get_child_count() <= 3, "临时应用容量")
	shell._toggle("Tasks")
	check(shell.tasks.get_node("Cards").get_child_count() == 6, "多任务完整列表")
	shell._close_all()
	check(s.tablet.running.is_empty() and shell.active_app_id() == &"home", "关闭全部应用")
	s.credits = 60000
	for i in 7:
		var result := s.enterprise.register(s, "player", "航运%d" % i, 4000, s.enterprise.quote(s))
		check(result.ok, "登记测试企业")
		check(s.enterprise.buy_ship(s, "player", result.id, "qiming_hub", s.enterprise.quote(s)).ok, "购船")
		s.enterprise.assets(s, result.id)[0].waiting_repair = true
	shell._refresh()
	shell._refresh()
	check(s.tablet.messages.unread(&"enterprise") == 7, "七条提醒完整且无重复")
	shell._read_all()
	check(s.tablet.messages.unread() == 0 and s.tablet.messages.entries[0].pending, "已读独立于待办")
	var row: Dictionary = s.tablet.messages.entries[0]
	s.economy.fleet.ships[row.target.vessel].waiting_repair = false
	shell._refresh()
	check(not row.pending, "异常解除")
	shell.restore_time()
	shell.queue_free()
	await process_frame
	for i in 5:
		shell = SHELL.instantiate()
		shell.setup(s, {"initial_app": &"starmap", "can_jump": true})
		root.add_child(shell)
		await process_frame
		check(shell.active_app_id() == &"starmap", "交互直达")
		shell.restore_time()
		shell.queue_free()
		await process_frame
	check(is_equal_approx(Engine.time_scale, before), "连续开关不改变时间")
	done("tablet")
