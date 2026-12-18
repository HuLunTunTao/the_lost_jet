class_name RpgGovernanceDebug
extends VBoxContainer

## 仅在调试面板。命令使用隔离的全新会话，不改正式账户和场景资源。
var original: UniverseState
var sample: UniverseState
var search := LineEdit.new()
var picker := OptionButton.new()
var summary := Label.new()
var well: StringName = &"shattered_rim"

func _ready() -> void:
	add_theme_constant_override("separation", 10)
	search.placeholder_text = "搜索治理区域名、站名或 ID"
	search.clear_button_enabled = true
	search.text_changed.connect(func(_text: String) -> void: _fill_picker())
	add_child(search)
	add_child(picker)
	picker.item_selected.connect(func(i: int): well=picker.get_item_metadata(i); _refresh())
	add_child(summary)
	summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_button("刷新正式会话（只读）", func(): sample=null; _refresh())
	_button("隔离新局 · 快进至申请窗口", _window)
	_button("隔离新局 · 推进 30 周期（观察预算）", _periods.bind(30))
	_button("隔离新局 · ISA 交接至赤铁自治政府", _transfer)
	_fill_picker()

func _fill_picker() -> void:
	var query := search.text.strip_edges().to_lower()
	picker.clear()
	var selected := -1
	for id: StringName in original.governance.regions:
		var definition := original.get_well(id)
		if not definition:
			continue
		if not query.is_empty():
			var haystack := "%s %s %s" % [definition.display_name,definition.station_name,String(id)]
			if not haystack.to_lower().contains(query):
				continue
		picker.add_item(definition.display_name)
		picker.set_item_metadata(picker.item_count-1,id)
		if id == well:
			selected = picker.item_count-1
	if selected < 0 and picker.item_count > 0:
		well = picker.get_item_metadata(0)
		selected = 0
	if selected >= 0:
		picker.select(selected)
	_refresh()

func _button(title: String, callback: Callable) -> void:
	var item := Button.new()
	item.text = title
	add_child(item)
	item.pressed.connect(callback)

func _sample() -> UniverseState:
	if not sample: sample=UniverseState.create_new()
	return sample

func _window() -> void:
	var world := _sample()
	var r := world.governance.region(GovernanceService.RIM)
	var cycles := maxi(0,r.deadline-GovernanceService.WINDOW-world.economy.cycle)
	world.advance_economy(cycles*EconomySimulation.PERIOD)
	_refresh()

func _periods(count: int) -> void:
	_sample().advance_economy(count*EconomySimulation.PERIOD)
	_refresh()

func _transfer() -> void:
	var world := _sample()
	world.governance.force_transfer(world,well,&"iron_civil")
	_refresh()

func _refresh() -> void:
	var world := sample if sample else original
	if picker.item_count == 0:
		summary.text = "没有匹配的治理区域。"
		return
	var r := world.governance.region(well)
	if not r: return
	summary.text = "%s · T+%d · %s · 任期 %d\n截止 T+%d · 实际风险 %d · 金库 %s\n%s" % [
		"隔离试验" if sample else "正式会话",world.economy.cycle,
		world.get_controlling_faction(well).display_name,r.term,r.deadline,world.get_well_danger(well),
		GovernanceMoney.amount(world.ledger.cash(r.treasury)),r.note]
