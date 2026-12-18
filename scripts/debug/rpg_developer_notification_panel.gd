class_name RpgDeveloperNotificationPanel
extends VBoxContainer

## 调试构建下手动触发 NotificationService；路由校验与正式会话一致。
const APP_LABELS := [
	"（无跳转）", "主页", "星图", "贸易", "金融", "企业", "联系人", "待办", "图鉴", "改装",
]
const APP_IDS: Array[StringName] = [
	&"", &"home", &"starmap", &"trade", &"finance", &"enterprise", &"contacts", &"quest", &"codex", &"refit",
]

var session: UniverseState
var on_status: Callable

var _title: LineEdit
var _hint: LineEdit
var _duration: SpinBox
var _style: OptionButton
var _replace: CheckButton
var _route: CheckButton
var _app: OptionButton
var _subject: LineEdit


func _ready() -> void:
	_section("自定义", "字段与 NotificationService.show 一致；带跳转时按 J / 手柄 Select 打开平板目标。")
	_title = _field("标题", "单行主文案")
	_hint = _field("副文案", "可选，显示在标题下方")
	var duration_row := _row()
	_label(duration_row, "显示秒数")
	_duration = SpinBox.new()
	_duration.min_value = 0.0
	_duration.max_value = 30.0
	_duration.step = 0.1
	_duration.value = 2.8
	_duration.allow_lesser = true
	_duration.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	duration_row.add_child(_duration)
	var style_row := _row()
	_label(style_row, "语气 / 色调")
	_style = OptionButton.new()
	for label in NotificationHud.CATEGORY:
		_style.add_item(label)
	_style.selected = NotificationHud.Style.NEUTRAL
	_style.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	style_row.add_child(_style)
	_replace = CheckButton.new()
	_replace.text = "替换最上面一条（不勾选则叠在下面）"
	_replace.button_pressed = true
	add_child(_replace)
	_route = CheckButton.new()
	_route.text = "带平板跳转目标"
	add_child(_route)
	_route.toggled.connect(func(on: bool) -> void:
		_app.disabled = not on
		_subject.editable = on
	)
	var app_row := _row()
	_label(app_row, "应用")
	_app = OptionButton.new()
	for label in APP_LABELS:
		_app.add_item(label)
	_app.disabled = true
	_app.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	app_row.add_child(_app)
	_subject = _field("subject / 参数", "星图填井 ID；贸易填品类；企业填公司 ID；联系人填人物 ID")
	_subject.editable = false
	_button("发送自定义通知", _send_custom)
	_section("典型样例", "一键发送常见形态，便于对照正式玩法与 UI。")
	_button("被动 · 航行动态（无按键）", _example_passive_fleet)
	_button("同时 · 两条叠放（只走第一条倒计时）", _example_queue)
	_button("警报 · 航道风险（紧急音）", _example_urgent)
	_button("交易 · 到站可打开贸易", _example_trade_route)
	_button("星图 · 定位当前井", _example_starmap_route)
	_button("联络 · 打开已知联系人", _example_contacts_route)
	_button("企业 · 打开玩家公司（若已成立）", _example_enterprise_route)


func _section(title: String, detail: String) -> void:
	var heading := Label.new()
	heading.text = title
	heading.add_theme_font_size_override("font_size", 22)
	heading.add_theme_color_override("font_color", Color("#f0c77f"))
	add_child(heading)
	var body := Label.new()
	body.text = detail
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_theme_font_size_override("font_size", 17)
	body.add_theme_color_override("font_color", Color("#9eb8b4"))
	add_child(body)


func _row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	add_child(row)
	return row


func _label(parent: Control, text: String) -> void:
	var label := Label.new()
	label.text = text
	label.custom_minimum_size.x = 104
	parent.add_child(label)


func _field(caption: String, placeholder: String) -> LineEdit:
	var row := _row()
	_label(row, caption)
	var field := LineEdit.new()
	field.placeholder_text = placeholder
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(field)
	return field


func _button(caption: String, action: Callable) -> void:
	var button := Button.new()
	button.text = caption
	button.custom_minimum_size.y = 40
	add_child(button)
	button.pressed.connect(action)


func _send_custom() -> void:
	var title := _title.text.strip_edges()
	if title.is_empty():
		_status("请填写标题")
		return
	var target: TabletOpenRequest = _target_from_form() if _route.button_pressed else null
	_fire(title, _hint.text.strip_edges(), float(_duration.value), _style.selected, _replace.button_pressed, target)


func _target_from_form() -> TabletOpenRequest:
	var index := _app.selected
	if index < 0 or index >= APP_IDS.size() or APP_IDS[index] == &"":
		return null
	return TabletOpenRequest.new(APP_IDS[index], &"notice", _subject.text.strip_edges())


func _fire(
	title: String,
	hint: String,
	duration: float,
	style: int,
	replace: bool,
	raw_target: TabletOpenRequest,
) -> void:
	var target: TabletOpenRequest = null
	var still: Callable = Callable()
	if raw_target != null:
		if session != RpgSession.state:
			_status("当前井会话与 RpgSession 不一致，跳转可能失败")
		target = RpgSession.notice_request(raw_target)
		if not RpgSession.valid_notification_target(target):
			_status("已发送，但当前状态不满足跳转条件（J 可能无效）")
		else:
			_status("已发送 · 可按 J 测试跳转")
		var owner: WeakRef = weakref(session)
		still = func() -> bool:
			return session != null and session == owner.get_ref()
	else:
		_status("已发送被动通知")
	NotificationService.show(title, hint, duration, style, replace, target, still)


func _example_passive_fleet() -> void:
	_fire("商队广播", "快递一号已离港 · 赤铁 → 启明", 3.2, NotificationHud.Style.TRACK, true, null)


func _example_queue() -> void:
	var hud := NotificationService.peek_hud() as NotificationHud
	if hud:
		hud.clear()
	_fire("航道告警", "碎裂缘碎片密度升高", 8.0, NotificationHud.Style.URGENT, false, null)
	_fire("商队回报", "快递一号已离港，前往启明", 6.0, NotificationHud.Style.TRACK, false, null)


func _example_urgent() -> void:
	_fire("航道警报", "碎裂缘高密度碎片流", 4.0, NotificationHud.Style.URGENT, true, null)


func _example_trade_route() -> void:
	if session == null:
		_status("无 UniverseState")
		return
	var market := session.market_for(session.docked_station_id)
	var commodity: StringName = &"ore"
	if market != null:
		for cid: StringName in session.commodities:
			if market.has_commodity(cid):
				commodity = cid
				break
	var req := TabletOpenRequest.new(&"trade", &"notice", String(commodity))
	req.station_id = session.docked_station_id
	_fire("到站贸易", "打开贸易查看 %s 行情" % commodity, 3.0, NotificationHud.Style.FINANCE, true, req)


func _example_starmap_route() -> void:
	if session == null:
		_status("无 UniverseState")
		return
	var well := session.current_well_id
	var req := TabletOpenRequest.new(&"starmap", &"notice", String(well))
	_fire("星图定位", "当前井 %s" % well, 3.0, NotificationHud.Style.TRACK, true, req)


func _example_contacts_route() -> void:
	if session == null:
		_status("无 UniverseState")
		return
	var person_id: StringName = &"xiaohu"
	if session.people.has(person_id) and (session.people[person_id] as PersonState).known:
		pass
	elif session.people.size() > 0:
		for key: String in session.people:
			var person := session.people[key] as PersonState
			if person.known:
				person_id = StringName(key)
				break
	var req := TabletOpenRequest.new(&"contacts", &"notice", String(person_id))
	_fire("新讯息", "来自联系人 %s" % person_id, 4.5, NotificationHud.Style.SOCIAL, true, req)


func _example_enterprise_route() -> void:
	if session == null:
		_status("无 UniverseState")
		return
	var company: String = "player"
	for id: String in session.equity.companies:
		if session.equity.visible(id):
			company = id
			break
	var req := TabletOpenRequest.new(&"enterprise", &"notice", company)
	_fire("企业经营", "打开 %s 概况" % company, 3.5, NotificationHud.Style.FINANCE, true, req)


func _status(message: String) -> void:
	if on_status.is_valid():
		on_status.call(message)
