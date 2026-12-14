class_name TradePanel
extends Control

## 大宗商品动态交易面板：按站点实时库存浮动定价，支持买卖并同步任务进度。

const UI_FONT: Font = preload("res://resource/font/fusion-pixel-10px-monospaced-zh_hans.ttf")

signal closed
signal transaction_completed(message: String)

var _state: UniverseState
var _station_id: StringName = &""
var _embedded: bool = false

var _summary_label: Label
var _feedback_label: Label
var _rows_box: VBoxContainer


func setup(state: UniverseState, station_id: StringName, embedded: bool = false) -> void:
	_state = state
	_station_id = station_id
	_embedded = embedded


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var host: Control
	if _embedded:
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		size_flags_vertical = Control.SIZE_EXPAND_FILL
		host = self
	else:
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var dim := ColorRect.new()
		dim.color = Color(0.01, 0.02, 0.05, 0.72)
		add_child(dim)
		dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

		var center := CenterContainer.new()
		add_child(center)
		center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

		var frame := PanelContainer.new()
		frame.custom_minimum_size = Vector2(1060.0, 660.0)
		var style := StyleBoxFlat.new()
		style.bg_color = Color(0.03, 0.06, 0.13, 0.96)
		style.border_color = Color(0.42, 0.94, 0.75, 0.9)
		style.set_border_width_all(2)
		style.set_corner_radius_all(10)
		style.set_content_margin_all(20)
		frame.add_theme_stylebox_override("panel", style)
		center.add_child(frame)
		host = frame

	var vbox := VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 12)
	host.add_child(vbox)
	if _embedded:
		vbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var header := HBoxContainer.new()
	vbox.add_child(header)

	var market := _state.market_for(_station_id)
	var title := Label.new()
	title.text = "%s · 大宗商品交易所" % (market.station_name if market != null else "空间站")
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_override("font", UI_FONT)
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", Color(0.48, 0.96, 0.78, 1.0))
	header.add_child(title)

	if not _embedded:
		var close_btn := Button.new()
		close_btn.text = "关闭 [Esc]"
		close_btn.add_theme_font_override("font", UI_FONT)
		close_btn.add_theme_font_size_override("font_size", 18)
		close_btn.pressed.connect(func() -> void: closed.emit())
		header.add_child(close_btn)

	_summary_label = Label.new()
	_summary_label.add_theme_font_override("font", UI_FONT)
	_summary_label.add_theme_font_size_override("font_size", 19)
	_summary_label.add_theme_color_override("font_color", Color(0.92, 0.96, 1.0, 1.0))
	vbox.add_child(_summary_label)

	var col_header := Label.new()
	col_header.text = "商品名称                站点库存        买入价      卖出价      我的货舱      操作"
	col_header.add_theme_font_override("font", UI_FONT)
	col_header.add_theme_font_size_override("font_size", 16)
	col_header.add_theme_color_override("font_color", Color(0.62, 0.76, 0.88, 1.0))
	vbox.add_child(col_header)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(scroll)

	_rows_box = VBoxContainer.new()
	_rows_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows_box.add_theme_constant_override("separation", 10)
	scroll.add_child(_rows_box)

	_feedback_label = Label.new()
	_feedback_label.add_theme_font_override("font", UI_FONT)
	_feedback_label.add_theme_font_size_override("font_size", 18)
	_feedback_label.add_theme_color_override("font_color", Color(1.0, 0.86, 0.45, 1.0))
	_feedback_label.text = "提示：库存越低价格越高，买卖会实时推动行情浮动。"
	vbox.add_child(_feedback_label)

	refresh()


func refresh() -> void:
	if _state == null or _rows_box == null:
		return
	var market := _state.market_for(_station_id)
	if market == null:
		return
	_summary_label.text = "信用点: %d   |   货舱容量: %d / %d   |   所属企业: %s" % [
		_state.credits,
		_state.used_cargo(),
		_state.cargo_capacity(),
		String(market.company_id),
	]
	for child in _rows_box.get_children():
		_rows_box.remove_child(child)
		child.queue_free()

	for cid in [&"red_iron_ore", &"fusion_cell", &"compute_chip", &"synth_milk_tea"]:
		if not market.has_commodity(cid):
			continue
		var def := _state.commodities[cid] as CommodityDef
		var row := PanelContainer.new()
		var rstyle := StyleBoxFlat.new()
		rstyle.bg_color = Color(0.06, 0.1, 0.18, 0.92)
		rstyle.border_color = Color(0.22, 0.45, 0.65, 0.55)
		rstyle.set_border_width_all(1)
		rstyle.set_corner_radius_all(6)
		rstyle.set_content_margin_all(10)
		row.add_theme_stylebox_override("panel", rstyle)
		_rows_box.add_child(row)

		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", 12)
		row.add_child(line)

		var mult := market.price_multiplier(cid)
		var price_color := Color(0.45, 0.96, 0.65, 1.0) if mult <= 0.92 else (Color(1.0, 0.58, 0.45, 1.0) if mult >= 1.15 else Color(0.92, 0.95, 1.0, 1.0))
		var info := Label.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.text = "%s\n库存 %d/%d  |  买 %d  |  卖 %d  |  持有 %d" % [
			def.display_name,
			market.stock_of(cid),
			market.target_stock_of(cid),
			market.buy_price(cid),
			market.sell_price(cid),
			_state.cargo_qty(cid),
		]
		info.add_theme_font_override("font", UI_FONT)
		info.add_theme_font_size_override("font_size", 18)
		info.add_theme_color_override("font_color", price_color)
		line.add_child(info)

		_add_trade_btn(line, "买1", func() -> void: _do_buy(cid, 1))
		_add_trade_btn(line, "买4", func() -> void: _do_buy(cid, 4))
		_add_trade_btn(line, "卖1", func() -> void: _do_sell(cid, 1))
		_add_trade_btn(line, "全卖", func() -> void: _do_sell(cid, maxi(1, _state.cargo_qty(cid))))


func _add_trade_btn(parent: HBoxContainer, label: String, cb: Callable) -> void:
	var btn := Button.new()
	btn.text = label
	btn.custom_minimum_size = Vector2(64.0, 42.0)
	btn.add_theme_font_override("font", UI_FONT)
	btn.add_theme_font_size_override("font_size", 17)
	btn.pressed.connect(cb)
	parent.add_child(btn)


func _do_buy(cid: StringName, qty: int) -> void:
	var res := _state.buy_commodity(_station_id, cid, qty)
	if bool(res.get("ok", false)):
		var def := _state.commodities[cid] as CommodityDef
		var msg := "购入 %d 组「%s」，花费 %d 信用点" % [qty, def.display_name, int(res["spent"])]
		_feedback_label.text = msg
		transaction_completed.emit(msg)
	else:
		_feedback_label.text = String(res.get("reason", "购买失败"))
	refresh()


func _do_sell(cid: StringName, qty: int) -> void:
	var res := _state.sell_commodity(_station_id, cid, qty)
	if bool(res.get("ok", false)):
		var def := _state.commodities[cid] as CommodityDef
		var msg := "售出 %d 组「%s」，入账 %d 信用点" % [qty, def.display_name, int(res["gain"])]
		_feedback_label.text = msg
		transaction_completed.emit(msg)
	else:
		_feedback_label.text = String(res.get("reason", "出售失败"))
	refresh()
