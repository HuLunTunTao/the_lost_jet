extends "res://scripts/test/enterprise_checks.gd"

const ACTION: StringName = &"open_notification"

func _key(code: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = pressed
	root.push_input(event,true)

func _joy(pressed: bool) -> void:
	var event := InputEventJoypadButton.new()
	event.button_index = JOY_BUTTON_RIGHT_STICK
	event.pressed = pressed
	root.push_input(event,true)

func _mouse(point: Vector2, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.position = point
	event.global_position = point
	root.push_input(event,true)

func _wait_ms(ms: int) -> void:
	var end := Time.get_ticks_msec()+ms
	while Time.get_ticks_msec()<end:
		await process_frame
	await process_frame

func _visible_frame() -> void:
	await _wait_ms(140)

func _blocked_surface(hud: NotificationHud, req: TabletOpenRequest, label: String) -> void:
	var styles: Array[int] = []
	var capture := func(style: int) -> void: styles.append(style)
	hud.item_presented.connect(capture)
	NotificationService.show(label,"",0.5,NotificationHud.Style.URGENT,true,req)
	await _wait_ms(210)
	check(not hud.is_showing() and hud._progress.value==1.0 and styles.is_empty(),label+"：卡片、计时和首次音效均延后")
	_key(KEY_J,true)
	_key(KEY_J,false)
	check(hud.current_title()==label,label+"：阻塞状态不消费动作")
	hud.item_presented.disconnect(capture)

func _run() -> void:
	RpgSession.start_new_session(true)
	await process_frame
	await process_frame
	var station := current_scene as StationInterior
	check(station != null,"实际开局进入站内")
	if not station:
		done("notification_interaction")
		return
	NotificationService.show("被动","无需打开",0.45,NotificationHud.Style.NEUTRAL)
	var hud := NotificationService.peek_hud() as NotificationHud
	await _visible_frame()
	check(hud.layer==49 and hud.is_showing() and hud._progress.visible and hud._progress.value>0 and hud._progress.value<1,"通知层级及实时时间进度")
	check(not hud._key.visible,"被动通知无跳转提示")
	_key(KEY_J,true)
	_key(KEY_J,false)
	check(station.notification_tablet()==null,"被动消息不打开平板")
	NotificationService.show("排队","",0,NotificationHud.Style.CONTROL,false)
	check(hud.current_title()=="被动","排队不顶掉现有通知")
	await _wait_ms(550)
	check(hud.current_title()=="排队" and not hud._progress.visible,"短通知到期展示下一条，无期限不显示倒计时")
	var before: StyleBoxFlat = hud._progress.get_theme_stylebox("fill")
	var neutral := NotificationService._tone(NotificationHud.Style.NEUTRAL)
	var urgent := NotificationService._tone(NotificationHud.Style.URGENT)
	check(neutral.data!=urgent.data and urgent.data.size()>neutral.data.size(),"不同通知音理论波形独立")
	var req := TabletOpenRequest.new(&"codex",&"message","well/qiming_hub")
	NotificationService.show("操作提示","",2.8,NotificationHud.Style.URGENT,true,req)
	await _visible_frame()
	check(hud.current_title()=="操作提示" and hud._key.visible and before.bg_color!=hud._progress.get_theme_stylebox("fill").bg_color,"替换、分类色与行动提示")
	var focus_before := root.gui_get_focus_owner()
	_mouse(Vector2(10,10),true)
	_mouse(Vector2(10,10),false)
	check(station.notification_tablet()==null and root.gui_get_focus_owner()==focus_before,"卡片外点击不触发动作")
	var point := hud._panel.get_global_rect().get_center()
	_mouse(point,true)
	check(hud._mouse_claimed,"卡片按下被保护")
	_mouse(point,false)
	check(not hud._mouse_claimed,"同次释放被消费且清除捕获")
	var tablet := station.notification_tablet()
	check(tablet!=null and tablet.manager.active==&"codex","真实鼠标打开准确应用")
	if tablet:
		NotificationService.show("边缘操作","",3,NotificationHud.Style.TRACK,true,req)
		await _visible_frame()
		check(not hud.is_showing() or not hud._panel.get_global_rect().intersects(tablet.get_tablet_frame_rect()),"平板开着时通知不与触控区重叠")
		var codex := tablet.get_active_app_node() as CodexPage
		codex.search_box.grab_focus()
		await process_frame
		check(codex.search_box.has_focus() and hud.is_showing() and not hud._key.visible,"输入框保焦，隐藏动作提示")
		_key(KEY_J,true)
		_key(KEY_J,false)
		check(codex.search_box.has_focus() and hud.current_title()=="边缘操作","文本输入中的快捷键不会消费消息")
		codex.search_box.release_focus()
		for overlay in ["Tasks","Messages","Menu"]:
			if overlay=="Menu": tablet._menu(&"codex")
			else: tablet._toggle(overlay)
			await _blocked_surface(hud,req,overlay)
			tablet._dismiss()
			await _visible_frame()
			check(hud.is_showing() and hud._progress.value<1.0,overlay+"：解除后从完整时长继续")
		tablet.select_app(&"enterprise")
		var enterprise: Control = tablet.get_active_app_node()
		enterprise._confirm("测试待确认",func() -> void: pass)
		await _blocked_surface(hud,req,"交易式确认")
		enterprise.cancel_pending()
		await _visible_frame()
		check(hud.is_showing(),"取消确认后恢复通知")
	station.close_active_modal()
	await process_frame
	var events := InputMap.action_get_events(ACTION)
	InputMap.action_erase_events(ACTION)
	var key := InputEventKey.new()
	key.physical_keycode = KEY_F7
	InputMap.action_add_event(ACTION,key)
	NotificationService.show("重绑定","",3,NotificationHud.Style.FINANCE,true,req)
	await _visible_frame()
	check(hud._key.visible and hud._key.text.contains("F7"),"提示随当前按键实时变化")
	_key(KEY_J,true)
	_key(KEY_J,false)
	check(station.notification_tablet()==null,"旧按键重映射后不触发")
	_key(KEY_F7,true)
	_key(KEY_F7,false)
	check(station.notification_tablet()!=null,"新按键通过真实路径导航")
	InputMap.action_erase_events(ACTION)
	for event in events: InputMap.action_add_event(ACTION,event)
	station.close_active_modal()
	await process_frame
	hud.clear()
	var pending := RpgSession.state.tablet.messages._add(0,"待处理通知",req,true)
	await _visible_frame()
	check(hud.current_title()=="待处理通知" and hud._key.visible,"实际待处理消息经会话信号展示可操作通知")
	pending.pending = false
	await process_frame
	await process_frame
	check(not hud.is_showing(),"待处理消息取消后自动撤掉旧动作")
	check(RpgSession.enter_gravity_well(&"qiming_hub"),"从站内进入实际重力井")
	await process_frame
	await process_frame
	var ground := current_scene as GravityWellGround
	check(ground!=null,"通知可在真实空间场景中使用")
	if ground:
		NotificationService.show("手柄导航","",3,NotificationHud.Style.SOCIAL,true,req)
		await _visible_frame()
		var rect := hud._panel.get_global_rect()
		check(rect.position.y>=148 and root.get_visible_rect().encloses(rect),"座舱通知位于顶部按钮下且不超视口")
		_joy(true)
		_joy(false)
		var space_tablet := ground.notification_tablet()
		check(space_tablet!=null and space_tablet.manager.active==&"codex","真实 R3 经重力井打开知识库")
	hud.clear()
	done("notification_interaction")
