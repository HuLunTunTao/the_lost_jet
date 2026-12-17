extends VBoxContainer

var s: UniverseState
var shell: TabletShell
var last_id: StringName
func _ready() -> void:
	if OS.get_environment("AUTOMATED_TEST_MUTE_AUDIO") == "1": AudioServer.set_bus_mute(0,true)
	%World.add_item("正式资料副本")
	%World.add_item("200 井 / 2000 实体")
	%World.add_item("长文与缺图")
	%World.item_selected.connect(_reset)
	%Danger.pressed.connect(func() -> void: s.set_danger(s.current_well_id,(s.get_well_danger(s.current_well_id)+1)%3))
	%Intel.pressed.connect(func() -> void: s.equity.revealed = not s.equity.revealed; s.knowledge_changed.emit())
	%Port.pressed.connect(_station)
	%Reset.pressed.connect(func() -> void: _reset(%World.selected))
	_reset(0)

func _reset(i: int) -> void:
	if is_instance_valid(shell):
		remove_child(shell)
		shell.queue_free()
	s = [UniverseState.create_new,KnowledgeFixtures.large,KnowledgeFixtures.long_text][i].call()
	last_id = &""
	shell = load("res://scene/ui/component/tablet/tablet_shell.tscn").instantiate()
	shell.size_flags_vertical = Control.SIZE_EXPAND_FILL
	shell.setup(s)
	add_child(shell)
	shell.select_app(&"codex")

func _station() -> void:
	if last_id != &"":
		s.remove_station(last_id)
		last_id = &""
	else:
		var st := WellStationDef.new()
		st.station_id = s.allocate_station_id()
		st.display_name = "临时转运站"
		if s.add_station(s.current_well_id,st): last_id = st.station_id
