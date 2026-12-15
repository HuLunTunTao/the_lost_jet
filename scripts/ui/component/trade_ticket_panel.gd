class_name TradeTicketPanel
extends PanelContainer

## 交易单：列表选中商品后，在这里设定买卖方向与数量并查看逐件定价明细。
## 行情只通过 UniverseState 的只读预览获取，本组件不自行推算价格或改动市场。

signal trade_completed(message: String)

const INK := Color("#ffe9bb")
const MUTED := Color("#a2b9b8")
const MINT := Color("#92cbb0")
const AMBER := Color("#efbb69")
const DANGER := Color("#ff8867")

var _state: UniverseState
var _station_id: StringName = &""
var _selected: StringName = &""
var _buy_mode: bool = true
var _quantity: int = 1
var _formula_open: bool = false

var _empty_label: Label
var _body_scroll: ScrollContainer
var _name_label: Label
var _market_label: Label
var _buy_mode_btn: Button
var _sell_mode_btn: Button
var _qty_edit: LineEdit
var _minus_btn: Button
var _plus_btn: Button
var _max_btn: Button
var _limit_label: Label
var _detail_box: VBoxContainer
var _breakdown_box: VBoxContainer
var _total_label: Label
var _after_label: Label
var _next_label: Label
var _formula_toggle: Button
var _formula_label: Label
var _last_quote: Array = []
var _requote := false
var _confirm_btn: Button
var _feedback_label: Label


func setup(state: UniverseState, station_id: StringName) -> void:
	_state = state
	_station_id = station_id


func _ready() -> void:
	custom_minimum_size = Vector2(340.0, 0.0)
	size_flags_horizontal = Control.SIZE_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	_build()
	refresh()


func selected_commodity() -> StringName:
	return _selected


func select_commodity(commodity_id: StringName) -> void:
	if _selected == commodity_id:
		return
	_requote = false
	_selected = commodity_id
	_quantity = 1
	_clear_feedback()
	refresh()


func refresh() -> void:
	if _empty_label == null:
		return
	if _state == null or _selected == &"":
		_show_empty()
		return
	var market := _state.market_for(_station_id)
	var def := _state.commodities.get(_selected) as CommodityDef
	if market == null or def == null or not market.has_commodity(_selected):
		_show_empty()
		return
	var quote := _preview()
	if not bool(quote.get("ok", false)):
		_show_empty()
		return

	_last_quote = _signature(quote)
	var max_qty := int(quote.get("max", 0))
	var actual_qty := int(quote.get("quantity", 0))
	if max_qty > 0:
		_quantity = clampi(actual_qty, 1, max_qty)
	else:
		# 上限为 0 时仍保留一个可编辑的 1，但确认按钮保持禁用。
		_quantity = 1
	_sync_quantity_edit()

	_empty_label.visible = false
	_body_scroll.visible = true
	_confirm_btn.visible = true

	_name_label.text = def.display_name
	_market_label.text = "站内库存 %d  ·  目标库存 %d  ·  你持有 %d" % [
		market.stock_of(_selected),
		market.target_stock_of(_selected),
		_state.cargo_qty(_selected),
	]
	_buy_mode_btn.theme_type_variation = &"Active" if _buy_mode else &""
	_sell_mode_btn.theme_type_variation = &"Active" if not _buy_mode else &""

	_minus_btn.disabled = max_qty <= 0 or _quantity <= 1
	_plus_btn.disabled = max_qty <= 0 or _quantity >= max_qty
	_max_btn.disabled = max_qty <= 0 or _quantity >= max_qty

	if _buy_mode:
		var limits: Dictionary = quote.get("limits", {})
		_limit_label.text = "最多可买 %d 件（库存 %d · 货舱可装 %d · 信用点可买 %d）" % [
			max_qty,
			int(limits.get("stock", 0)),
			int(limits.get("space", 0)),
			int(limits.get("credit", 0)),
		]
	else:
		_limit_label.text = "最多可卖 %d 件（持有 %d 件）" % [max_qty, _state.cargo_qty(_selected)]

	_detail_box.visible = actual_qty > 0
	if actual_qty > 0:
		_fill_breakdown(quote)
		_total_label.text = "合计 %d 信用点  ·  均价 %.1f" % [int(quote["total"]), float(quote["average"])]
		_after_label.text = "成交后：库存 %d → %d，持有 %d → %d\n货舱 %d → %d，信用点 %d → %d" % [
			int(quote["stock_before"]),
			int(quote["stock_after"]),
			_state.cargo_qty(_selected),
			int(quote["held_after"]),
			_state.used_cargo(),
			int(quote["used_cargo_after"]),
			_state.credits,
			int(quote["credits_after"]),
		]
		if _buy_mode:
			if int(quote["stock_after"]) <= 0:
				_next_label.text = "站点库存已清空"
			else:
				_next_label.text = "下一件买入价 %d，卖出价 %d" % [
					int(quote["next_buy_price"]),
					int(quote["next_sell_price"]),
				]
		else:
			_next_label.text = "下一件卖出价 %d" % int(quote["next_sell_price"])

	var action := "买入" if _buy_mode else "卖出"
	if actual_qty <= 0:
		_confirm_btn.disabled = true
		_confirm_btn.text = "暂无可%s数量" % action
	else:
		_confirm_btn.disabled = false
		if _buy_mode:
			_confirm_btn.text = "确认买入 %d 件  -%d" % [actual_qty, int(quote["total"])]
		else:
			_confirm_btn.text = "确认卖出 %d 件  +%d" % [actual_qty, int(quote["total"])]

	_formula_label.text = _build_formula_text(quote, market)
	_formula_label.visible = _formula_open
	_formula_toggle.text = "收起价格说明" if _formula_open else "价格如何计算？"


func _preview() -> Dictionary:
	if _buy_mode:
		return _state.preview_buy(_station_id, _selected, _quantity)
	return _state.preview_sell(_station_id, _selected, _quantity)


func _current_max() -> int:
	if _state == null or _selected == &"":
		return 0
	if _buy_mode:
		return int(_state.buy_limits(_station_id, _selected).get("max", 0))
	return _state.cargo_qty(_selected)


func _set_mode(is_buy: bool) -> void:
	if _buy_mode == is_buy:
		return
	_buy_mode = is_buy
	_quantity = 1
	_clear_feedback()
	refresh()


func _change_quantity(delta: int) -> void:
	if _state == null or _selected == &"":
		return
	var max_qty := _current_max()
	if max_qty <= 0:
		return
	_quantity = clampi(_quantity + delta, 1, max_qty)
	refresh()


func _use_max_quantity() -> void:
	if _state == null or _selected == &"":
		return
	var max_qty := _current_max()
	if max_qty <= 0:
		return
	_quantity = max_qty
	refresh()


func _on_qty_text_changed(new_text: String) -> void:
	var filtered := _digits_only(new_text)
	if filtered != new_text:
		_qty_edit.text = filtered
		_qty_edit.caret_column = filtered.length()


func _commit_quantity_text() -> void:
	if _qty_edit == null:
		return
	var raw := _qty_edit.text.strip_edges()
	var parsed := 1
	var valid := raw.is_valid_int()
	if valid:
		parsed = int(raw)
	var max_qty := _current_max()
	var action := "买" if _buy_mode else "卖"
	if max_qty <= 0:
		_quantity = 1
		_set_feedback("当前没有可%s的数量" % action, AMBER)
	elif not valid or parsed < 1:
		_quantity = 1
		_set_feedback("数量需为大于 0 的整数，已重置为 1", AMBER)
	elif parsed > max_qty:
		_quantity = max_qty
		_set_feedback("最多可%s %d 件，数量已调整" % [action, max_qty], AMBER)
	else:
		_quantity = parsed
	_sync_quantity_edit()
	refresh()


func _sync_quantity_edit() -> void:
	if _qty_edit != null and _qty_edit.text != str(_quantity):
		_qty_edit.text = str(_quantity)


func _digits_only(text: String) -> String:
	var filtered := ""
	for index in text.length():
		var code := text.unicode_at(index)
		if code >= 48 and code <= 57:
			filtered += str(code - 48)
	return filtered.substr(0, 5)


func _signature(quote: Dictionary) -> Array:
	return [quote.get("total"), quote.get("quantity"), quote.get("max")]


func check_requote() -> void:
	if _selected != &"" and _last_quote != _signature(_preview()):
		_requote = true


func _do_trade() -> void:
	check_requote()
	if _requote:
		_requote = false
		refresh()
		_set_feedback("行情已更新，请核对新报价并再次确认", AMBER)
		return
	if _state == null or _selected == &"":
		return
	var def := _state.commodities.get(_selected) as CommodityDef
	if def == null:
		return
	if _buy_mode:
		_execute_buy(_quantity, def)
	else:
		_execute_sell(_quantity, def)


func _execute_buy(qty: int, def: CommodityDef) -> void:
	var res := _state.buy_commodity(_station_id, _selected, qty)
	if not bool(res.get("ok", false)):
		_set_feedback(String(res.get("reason", "购买失败")), DANGER)
		return
	var msg := "购入 %d 组「%s」，花费 %d 信用点" % [qty, def.display_name, int(res.get("spent", 0))]
	_set_feedback(msg, MINT)
	_quantity = 1
	refresh()
	trade_completed.emit(msg)


func _execute_sell(qty: int, def: CommodityDef) -> void:
	var res := _state.sell_commodity(_station_id, _selected, qty)
	if not bool(res.get("ok", false)):
		_set_feedback(String(res.get("reason", "出售失败")), DANGER)
		return
	var msg := "售出 %d 组「%s」，入账 %d 信用点" % [qty, def.display_name, int(res.get("gain", 0))]
	_set_feedback(msg, MINT)
	_quantity = 1
	refresh()
	trade_completed.emit(msg)


func _show_empty() -> void:
	if _empty_label == null:
		return
	_empty_label.visible = true
	_body_scroll.visible = false
	_confirm_btn.visible = false
	_confirm_btn.disabled = true
	_feedback_label.text = ""


func _set_feedback(text: String, color: Color) -> void:
	if _feedback_label == null:
		return
	_feedback_label.text = text
	_feedback_label.add_theme_color_override("font_color", color)


func _clear_feedback() -> void:
	if _feedback_label != null:
		_feedback_label.text = ""


func _fill_breakdown(quote: Dictionary) -> void:
	for child in _breakdown_box.get_children():
		_breakdown_box.remove_child(child)
		child.queue_free()
	var unit_index := 1
	var rows: Array = quote.get("rows", [])
	for row in rows:
		var qty := int(row.get("quantity", 0))
		if qty <= 0:
			continue
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", 8)
		_breakdown_box.add_child(line)

		var range_label := Label.new()
		range_label.text = "第 %d 件" % unit_index if qty == 1 else "第 %d–%d 件" % [unit_index, unit_index + qty - 1]
		range_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		range_label.add_theme_font_size_override("font_size", 18)
		range_label.add_theme_color_override("font_color", MUTED)
		line.add_child(range_label)

		var unit_label := Label.new()
		unit_label.text = "单价 %d" % int(row.get("unit_price", 0))
		unit_label.add_theme_font_size_override("font_size", 18)
		unit_label.add_theme_color_override("font_color", INK)
		line.add_child(unit_label)

		var subtotal_label := Label.new()
		subtotal_label.text = "小计 %d" % int(row.get("subtotal", 0))
		subtotal_label.custom_minimum_size.x = 78.0
		subtotal_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		subtotal_label.add_theme_font_size_override("font_size", 18)
		subtotal_label.add_theme_color_override("font_color", INK)
		line.add_child(subtotal_label)
		unit_index += qty


func _build_formula_text(quote: Dictionary, market: StationMarketState) -> String:
	var target := int(quote.get("target_stock", 1))
	var stock_before := int(quote.get("stock_before", 0))
	var base_price := int(quote.get("base_price", 0))
	var bias := float(quote.get("bias", 1.0))
	var multiplier := float(quote.get("multiplier", 1.0))
	var current_buy := market.buy_price(_selected)
	var current_sell := market.sell_price(_selected)
	var lines := PackedStringArray()
	lines.append("价格系数 = clamp((目标库存 + 4) / (库存 + 4) * 企业偏差, 0.45, 1.90)")
	lines.append("当前 = clamp((%d + 4) / (%d + 4) * %.2f, 0.45, 1.90) = %.3f" % [
		target,
		stock_before,
		bias,
		multiplier,
	])
	lines.append("买入价 = round(基准价 %d * %.3f) = %d" % [base_price, multiplier, current_buy])
	lines.append("卖出价 = floor(买入价 * 0.92) = %d" % current_sell)
	if _buy_mode:
		lines.append("每买入 1 件库存减 1，下一件按新库存重新定价，所以件数越多单价越高；上表明细就是逐件计算的结果。")
	else:
		lines.append("每卖出 1 件库存加 1，下一件按新库存重新定价，所以件数越多卖价越低；上表明细就是逐件计算的结果。")
	lines.append("目标库存是站方为定价设定的理想库存，只影响价格，不限制买卖，也不随交易变化。")
	return "\n".join(lines)


func _on_formula_toggled() -> void:
	_formula_open = not _formula_open
	_formula_label.visible = _formula_open
	_formula_toggle.text = "收起价格说明" if _formula_open else "价格如何计算？"


func _small_button(text: String) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.custom_minimum_size = Vector2(40.0, 44.0)
	btn.add_theme_font_size_override("font_size", 20)
	return btn


func _build() -> void:
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 10)
	add_child(root)

	var title := Label.new()
	title.text = "交易单"
	title.add_theme_font_size_override("font_size", 26)
	title.add_theme_color_override("font_color", INK)
	root.add_child(title)

	_empty_label = Label.new()
	_empty_label.text = "在左侧选择商品"
	_empty_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_empty_label.add_theme_color_override("font_color", MUTED)
	_empty_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_empty_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(_empty_label)

	_body_scroll = ScrollContainer.new()
	_body_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(_body_scroll)

	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 8)
	_body_scroll.add_child(body)

	_name_label = Label.new()
	_name_label.add_theme_font_size_override("font_size", 26)
	_name_label.add_theme_color_override("font_color", INK)
	body.add_child(_name_label)

	_market_label = Label.new()
	_market_label.add_theme_font_size_override("font_size", 18)
	_market_label.add_theme_color_override("font_color", MUTED)
	_market_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(_market_label)

	var mode_row := HBoxContainer.new()
	mode_row.add_theme_constant_override("separation", 8)
	body.add_child(mode_row)

	_buy_mode_btn = Button.new()
	_buy_mode_btn.text = "买入"
	_buy_mode_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_buy_mode_btn.custom_minimum_size.y = 44.0
	_buy_mode_btn.pressed.connect(_set_mode.bind(true))
	mode_row.add_child(_buy_mode_btn)

	_sell_mode_btn = Button.new()
	_sell_mode_btn.text = "卖出"
	_sell_mode_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sell_mode_btn.custom_minimum_size.y = 44.0
	_sell_mode_btn.pressed.connect(_set_mode.bind(false))
	mode_row.add_child(_sell_mode_btn)

	var qty_row := HBoxContainer.new()
	qty_row.add_theme_constant_override("separation", 6)
	body.add_child(qty_row)

	var qty_caption := Label.new()
	qty_caption.text = "数量"
	qty_caption.add_theme_color_override("font_color", MUTED)
	qty_row.add_child(qty_caption)

	_minus_btn = _small_button("-")
	_minus_btn.pressed.connect(_change_quantity.bind(-1))
	qty_row.add_child(_minus_btn)

	_qty_edit = LineEdit.new()
	_qty_edit.text = "1"
	_qty_edit.max_length = 5
	_qty_edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_qty_edit.select_all_on_focus = true
	_qty_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_qty_edit.custom_minimum_size = Vector2(56.0, 44.0)
	_qty_edit.add_theme_font_size_override("font_size", 22)
	_qty_edit.add_theme_color_override("font_color", INK)
	_qty_edit.add_theme_color_override("caret_color", INK)
	_qty_edit.add_theme_color_override("selection_color", Color(0.42, 0.94, 0.75, 0.35))
	var edit_normal := StyleBoxFlat.new()
	edit_normal.bg_color = Color(0.03, 0.085, 0.11, 1.0)
	edit_normal.border_color = Color(0.2039, 0.3255, 0.3529, 1.0)
	edit_normal.set_border_width_all(1)
	edit_normal.set_corner_radius_all(5)
	edit_normal.set_content_margin_all(4)
	_qty_edit.add_theme_stylebox_override("normal", edit_normal)
	var edit_focus := edit_normal.duplicate() as StyleBoxFlat
	edit_focus.border_color = MINT
	_qty_edit.add_theme_stylebox_override("focus", edit_focus)
	_qty_edit.text_changed.connect(_on_qty_text_changed)
	_qty_edit.text_submitted.connect(func(_text: String) -> void: _commit_quantity_text())
	_qty_edit.focus_exited.connect(_commit_quantity_text)
	qty_row.add_child(_qty_edit)

	_plus_btn = _small_button("+")
	_plus_btn.pressed.connect(_change_quantity.bind(1))
	qty_row.add_child(_plus_btn)

	_max_btn = _small_button("最大")
	_max_btn.pressed.connect(_use_max_quantity)
	qty_row.add_child(_max_btn)

	_limit_label = Label.new()
	_limit_label.add_theme_font_size_override("font_size", 18)
	_limit_label.add_theme_color_override("font_color", MUTED)
	_limit_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(_limit_label)

	_detail_box = VBoxContainer.new()
	_detail_box.add_theme_constant_override("separation", 6)
	body.add_child(_detail_box)

	var breakdown_title := Label.new()
	breakdown_title.text = "成交明细（逐件定价）"
	breakdown_title.add_theme_font_size_override("font_size", 18)
	breakdown_title.add_theme_color_override("font_color", AMBER)
	_detail_box.add_child(breakdown_title)

	_breakdown_box = VBoxContainer.new()
	_breakdown_box.add_theme_constant_override("separation", 4)
	_detail_box.add_child(_breakdown_box)

	_total_label = Label.new()
	_total_label.add_theme_font_size_override("font_size", 18)
	_total_label.add_theme_color_override("font_color", INK)
	_detail_box.add_child(_total_label)

	_after_label = Label.new()
	_after_label.add_theme_font_size_override("font_size", 18)
	_after_label.add_theme_color_override("font_color", MUTED)
	_after_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail_box.add_child(_after_label)

	_next_label = Label.new()
	_next_label.add_theme_font_size_override("font_size", 18)
	_next_label.add_theme_color_override("font_color", MUTED)
	_next_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail_box.add_child(_next_label)

	_formula_toggle = Button.new()
	_formula_toggle.text = "价格如何计算？"
	_formula_toggle.flat = true
	_formula_toggle.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_formula_toggle.add_theme_font_size_override("font_size", 18)
	_formula_toggle.add_theme_color_override("font_color", MINT)
	_formula_toggle.add_theme_color_override("font_hover_color", INK)
	_formula_toggle.add_theme_color_override("font_pressed_color", INK)
	_formula_toggle.pressed.connect(_on_formula_toggled)
	body.add_child(_formula_toggle)

	_formula_label = Label.new()
	_formula_label.add_theme_font_size_override("font_size", 18)
	_formula_label.add_theme_color_override("font_color", MUTED)
	_formula_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_formula_label.visible = false
	body.add_child(_formula_label)

	_confirm_btn = Button.new()
	_confirm_btn.custom_minimum_size = Vector2(0.0, 48.0)
	_confirm_btn.add_theme_font_size_override("font_size", 20)
	_confirm_btn.pressed.connect(_do_trade)
	root.add_child(_confirm_btn)

	_feedback_label = Label.new()
	_feedback_label.add_theme_font_size_override("font_size", 18)
	_feedback_label.add_theme_color_override("font_color", MINT)
	_feedback_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root.add_child(_feedback_label)
