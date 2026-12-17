class_name PortTerminalPanel
extends Control

## 非步行站点（赤铁矿带 / 碎星边缘黑市）停靠时弹出的精简港口接驳终端。

const UI_FONT: Font = preload("res://resource/font/fusion-pixel-12px-monospaced-zh_hans.ttf")

signal repaired
signal closed

var _state: UniverseState
var _station: WellStationDef
var _trade: TradePanel
var _repair_btn: Button
var _status_lbl: Label


func setup(state: UniverseState, id: StringName) -> void:
	_state = state
	_station = state.station_in(state.current_well_id, id)


func _ready() -> void:
	if not _station or not _station.dockable or _state.docked_station_id != _station.station_id:
		queue_free()
		return
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_ALWAYS

	var dim := ColorRect.new()
	dim.color = Color(0.01, 0.02, 0.05, 0.78)
	add_child(dim)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var center := CenterContainer.new()
	add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var frame := PanelContainer.new()
	frame.custom_minimum_size = Vector2(1100.0, 700.0)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.04, 0.06, 0.12, 0.96)
	style.border_color = Color(1.0, 0.68, 0.28, 0.9)
	style.set_border_width_all(2)
	style.set_corner_radius_all(10)
	style.set_content_margin_all(20)
	frame.add_theme_stylebox_override("panel", style)
	center.add_child(frame)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	frame.add_child(vbox)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	vbox.add_child(header)

	var title := Label.new()
	title.text = "港口接驳终端 · %s" % _station.display_name
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_override("font", UI_FONT)
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", Color(1.0, 0.82, 0.42, 1.0))
	header.add_child(title)

	_repair_btn = Button.new()
	_repair_btn.add_theme_font_override("font", UI_FONT)
	_repair_btn.add_theme_font_size_override("font_size", 18)
	_repair_btn.pressed.connect(_on_repair_pressed)
	header.add_child(_repair_btn)

	var close_btn := Button.new()
	close_btn.text = "断开接驳出港 [Esc]"
	close_btn.add_theme_font_override("font", UI_FONT)
	close_btn.add_theme_font_size_override("font_size", 18)
	close_btn.pressed.connect(func() -> void: closed.emit())
	header.add_child(close_btn)

	var greeting := Label.new()
	greeting.text = _station.greeting
	greeting.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	greeting.add_theme_font_override("font", UI_FONT)
	greeting.add_theme_font_size_override("font_size", 17)
	greeting.add_theme_color_override("font_color", Color(0.8, 0.88, 0.96, 1.0))
	vbox.add_child(greeting)

	_trade = preload("res://scene/ui/component/tablet/app/trade/trade.tscn").instantiate()
	_trade.setup(_state, _station.station_id, true)
	_trade.transaction_completed.connect(func(_msg: String) -> void: _refresh_repair())
	vbox.add_child(_trade)

	_status_lbl = Label.new()
	_status_lbl.add_theme_font_override("font", UI_FONT)
	_status_lbl.add_theme_font_size_override("font_size", 16)
	_status_lbl.add_theme_color_override("font_color", Color(0.65, 0.92, 0.78, 1.0))
	vbox.add_child(_status_lbl)

	_refresh_repair()


func _refresh_repair() -> void:
	var cost := _state.repair_cost()
	_repair_btn.disabled = cost <= 0
	_repair_btn.text = "舰体完好" if cost <= 0 else "快速维修 (%d 信用点)" % cost


func _on_repair_pressed() -> void:
	var res := _state.repair_active_ship()
	if bool(res.get("ok", false)):
		_status_lbl.text = "船体已修复至满耐久，花费 %d 信用点" % int(res["spent"])
		repaired.emit()
	else:
		_status_lbl.text = String(res.get("reason", "无法维修"))
	_refresh_repair()
	if _trade != null:
		_trade.refresh()
