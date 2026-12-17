class_name TabletAppManager
extends Node

signal navigate(request: TabletOpenRequest)
signal notice(text: String)
signal jump_requested(target: StringName)

## 设备安装的应用，顺序决定新会话的桌面初始排列。
@export var installed: Array[TabletAppDefinition] = []
var definitions: Dictionary = {}
var views: Dictionary = {}
var previews: Dictionary = {}
var active: StringName = &"home"
var state: UniverseState
var session: TabletSessionState
var host: PanelContainer
var options: Dictionary
var history: Array[TabletOpenRequest] = []


func setup(s: UniverseState, parent: PanelContainer, opts: Dictionary) -> void:
	state = s
	session = s.tablet
	host = parent
	options = opts
	for definition in installed:
		var id: StringName = definition.id
		definitions[id] = definition
		if not definition.service and not state.pins.has(id) and not session.desktop.has(id):
			session.desktop.append(id)
	for id in state.pins.duplicate():
		if not definitions.has(id) or definitions[id].service:
			state.pins.erase(id)
		session.desktop.erase(id)
	for id in session.running.duplicate():
		if not available(id) or (definitions[id].service and session.service_station != state.docked_station_id):
			session.close(id)
	session.service_station = state.docked_station_id


func available(id: StringName) -> bool:
	if id == &"home":
		return true
	if not definitions.has(id):
		return false
	if not definitions[id].service:
		return true
	return (
		options.get("allow_" + String(id), false)
		and state.docked_station_id != &""
		and state.docked_station_id == options.get("station_id")
	)


func snapshot(capture: bool = false) -> void:
	if not views.has(active):
		return
	var view: Control = views[active]
	session.pages[active] = TabletApp.snapshot(active, view)
	if capture and DisplayServer.get_name() != "headless" and view.is_visible_in_tree():
		var frame := get_viewport().get_texture().get_image()
		if frame != null and not frame.is_empty():
			var region := Rect2i(host.get_global_rect()).intersection(Rect2i(Vector2i.ZERO, frame.get_size()))
			if region.has_area():
				var thumbnail := frame.get_region(region)
				thumbnail.resize(384, 196)
				previews[active] = ImageTexture.create_from_image(thumbnail)


func open(req: TabletOpenRequest) -> void:
	var id := req.app
	if not available(id):
		return
	if active != id and views.has(active):
		snapshot()
		TabletApp.suspend(views[active])
	active = id
	host.visible = id != &"home"
	if id == &"home":
		state.last_tablet_app = id
		return
	session.activate(id)
	if not definitions[id].service:
		state.last_tablet_app = id
	if not req.previous.is_empty():
		session.pages[id] = req.previous
		if views.has(id):
			var replaced: Control = views[id]
			host.remove_child(replaced)
			replaced.queue_free()
			views.erase(id)
	var fresh := not views.has(id)
	var data: Dictionary = session.pages.get(id, {})
	if fresh:
		var new_view := _create(id)
		for key in TabletApp.FIELDS.get(id, []):
			if data.has(key) and not (id == &"starmap" and options.get("can_jump", false)):
				new_view.set(key, data[key])
		views[id] = new_view
		host.add_child(new_view)
	var view: Control = views[id]
	if id == &"starmap":
		view.set_jump_range(state.active_jump_range())
	TabletApp.resume(id, view, data, fresh)
	if not req.subject.is_empty():
		match id:
			&"enterprise", &"contacts":
				view.selected = req.subject
				view.asset = req.vessel
				view.section = 1 if not req.vessel.is_empty() else 0
				view.trip_target = req.trip
				view.mode = str(id)
				view.clear_query()
				view.cancel_pending()
				if id == &"contacts" and not req.page.is_empty():
					view.reveal_offer.call_deferred(req.page)
			&"finance":
				if req.page == &"stock":
					view.select_tab(0)
					view.select_stock(req.subject)
				else:
					view.select_tab(1)
					view.select_company(req.subject)
			&"trade":
				view._select_commodity(req.subject)


func _create(id: StringName) -> Control:
	var view: Control = definitions[id].scene.instantiate()
	match id:
		&"starmap":
			view.setup(state, options.get("can_jump", false), true, state.active_jump_range())
			view.jump_requested.connect(jump_requested.emit)
		&"trade":
			view.setup(state, options.station_id, true)
			view.transaction_completed.connect(_trade)
		&"refit":
			view.setup(state, true)
			view.refit_changed.connect(notice.emit)
		&"enterprise", &"contacts":
			view.state = state
			view.navigate.connect(_link)
			view.notice.connect(notice.emit)
		&"profile":
			view._state = state
		&"finance":
			view.state = state
			view.changed.connect(notice.emit)
			view.manage_requested.connect(_manage)
		&"social":
			view.state = state
			view.finance_requested.connect(_finance)
	return view


func _trade(text: String) -> void:
	var target := TabletOpenRequest.new(&"trade", &"message", views.trade._selected)
	target.station_id = options.station_id
	session.messages.receipt(state, text, target)
	notice.emit(text)


func _manage(company: StringName) -> void:
	navigate.emit(TabletOpenRequest.new(&"enterprise", &"link", company))


func _link(id: StringName, subject: String, ship: String, trip: int) -> void:
	if id == &"eye":
		_finance(subject, true)
	else:
		navigate.emit(TabletOpenRequest.new(id, &"link", subject, ship, trip))


func _finance(id: StringName, graph: bool) -> void:
	var req := TabletOpenRequest.new(&"finance", &"link", id)
	req.page = &"eye" if graph else &"stock"
	navigate.emit(req)


func close(id: StringName) -> void:
	if views.has(id):
		var node: Control = views[id]
		host.remove_child(node)
		node.queue_free()
		views.erase(id)
	session.close(id)
	previews.erase(id)
	if state.last_tablet_app == id:
		state.last_tablet_app = &"home"
	if active == id:
		active = &"home"
		host.hide()


func cycle(step: int) -> StringName:
	var order := session.running
	if order.is_empty():
		return active
	if active == &"home":
		return session.recent[0]
	return order[posmod(order.find(active) + step, order.size())]
