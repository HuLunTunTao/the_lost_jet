extends Control

## F6 使用独立星域，不读写玩家存档。I-19、I-20、J-19、J-20构成独立航网。
enum LayoutMode { MANUAL, MIXED, AUTO }

const COLUMNS := 20
const COUNT := 200
const PLANETS := [
	preload("res://resource/ui/starmap/qiming.png"),
	preload("res://resource/ui/starmap/iron.png"),
	preload("res://resource/ui/starmap/rim.png"),
	preload("res://resource/ui/starmap/jade.png"),
	preload("res://resource/ui/starmap/amber.png"),
	preload("res://resource/ui/starmap/ice.png"),
]
const STATION := preload("res://resource/sprite/station/space_station.png")
var _state := UniverseState.new()
@onready var _map: StarmapPanel = $Layout/Starmap
@onready var _hops: LineEdit = $Layout/Tools/Hops


func _enter_tree() -> void:
	if OS.get_environment("AUTOMATED_TEST_MUTE_AUDIO") == "1":
		AudioServer.set_bus_mute(0, true)
	var rng := RandomNumberGenerator.new()
	rng.seed = 47201
	var wells: Array[GravityWellDef] = []
	for i in COUNT:
		var well := GravityWellDef.new()
		var x := i % COLUMNS
		var y := floori(float(i) / COLUMNS)
		well.well_id = StringName("well_%03d" % i)
		well.display_name = "%s-%02d" % [String.chr(65 + y), x + 1]
		well.map_position = Vector2(x + rng.randf_range(-0.19, 0.19), y + rng.randf_range(-0.21, 0.21))
		# 不消耗生成航道的随机序列，保证可与旧测试图对照。
		var variant := int(well.well_id.hash()) % PLANETS.size()
		var planet := WellPlanetDef.new()
		planet.id = &"planet"
		planet.still = PLANETS[variant]
		planet.appearance.atmosphere_inner_color = Color.from_hsv(fmod(variant * 0.37 + 0.56, 1.0), 0.69, 0.96)
		well.planets.append(planet)
		var sun := WellStarDef.new()
		sun.id = &"star"
		well.stars.append(sun)
		well.visual.icon_target_id = planet.id
		well.visual.preview_focus_id = planet.id
		if i != 199:
			var station := WellStationDef.new()
			station.station_id = StringName("%s_port" % well.well_id)
			station.display_name = well.display_name + " 轨道站"
			station.walkable = i % 4 == 0
			station.company_id = [&"qiming_commerce", &"red_iron_mining", &"shattered_freeport"][i % 3]
			well.stations.append(station)
			well.primary_station_id = station.station_id
			if i % 7 == 1:
				well.visual.icon_target_id = station.station_id
			well.controlling_faction_id = [&"north", &"south"][i % 2]
		well.subtitle = "外围独立航网" if _isolated(i) else "主航网"
		well.summary = "%s 在当地航行通告中登记为%s节点。" % [well.display_name, well.subtitle]
		well.danger_level = rng.randi_range(0, 2)
		wells.append(well)
		_state.wells[well.well_id] = well
		if x > 0:
			_link(wells, i, i - 1)
		if y > 0:
			_link(wells, i, i - COLUMNS)
			if x > 0 and rng.randf() < 0.35:
				_link(wells, i, i - COLUMNS - 1)
			if x < COLUMNS - 1 and rng.randf() < 0.35:
				_link(wells, i, i - COLUMNS + 1)
	_state.universe_key = "fixture/200/47201/v1"
	for key: StringName in [&"north", &"south"]:
		var faction := WellFactionDef.new()
		faction.id = key
		faction.badge = preload("res://resource/ui/starmap/badges/north.svg") if key == &"north" else preload("res://resource/ui/starmap/badges/south.svg")
		faction.display_name = "北环议会" if key == &"north" else "南岸同盟"
		faction.color = Color.SKY_BLUE if key == &"north" else Color.CORAL
		_state.factions[key] = faction
	_state.reindex_world()
	_state.current_well_id = wells[109].well_id
	_state.docked_station_id = &""
	_configure_layout($Layout/Tools/LayoutMode.selected)
	$Layout/Starmap.setup(_state, true, true, int($Layout/Tools/Hops.text))


func _isolated(index: int) -> bool:
	return index >= COUNT - 2 * COLUMNS and index % COLUMNS >= COLUMNS - 2


func _link(wells: Array[GravityWellDef], a: int, b: int) -> void:
	if _isolated(a) == _isolated(b):
		wells[a].connected_wells.append(wells[b].well_id)
		wells[b].connected_wells.append(wells[a].well_id)


func _configure_layout(mode: int) -> void:
	# 保留边界和少数内部锚点，让两种模式使用同一份航道与原始坐标。
	var i := 0
	for well: GravityWellDef in _state.wells.values():
		var edge := i < COLUMNS or i >= COUNT - COLUMNS or i % COLUMNS in [0, COLUMNS - 1]
		var anchor := edge or _isolated(i) or i % 17 == 0
		well.auto_layout = mode == LayoutMode.AUTO or (mode == LayoutMode.MIXED and not anchor)
		i += 1
	if is_node_ready():
		_map.relayout()


func _ready() -> void:
	$Layout/Tools/LayoutMode.item_selected.connect(_configure_layout)
	$Layout/Tools/Icons.toggled.connect(_map.set_icons_visible)
	_map.set_icons_visible($Layout/Tools/Icons.button_pressed)
	_hops.text_submitted.connect(_apply)
	$Layout/Tools/Apply.pressed.connect(func() -> void: _apply(_hops.text))
	$Layout/Tools/Unlimited.pressed.connect(_set_range.bind(StarmapReach.UNLIMITED))
	$Layout/Tools/Gate.toggled.connect(_map.set_jump_available)
	_map.jump_requested.connect(_jump)
	$Layout/Tools/Debug.toggled.connect(func(on:bool): $Layout/Debug.visible = on)
	$Layout/Debug/Badges.toggled.connect(func(on:bool): _map.show_badges = on; _map.refresh())
	$Layout/Debug/Motion.toggled.connect(func(on:bool): _map.show_motion = on; _map._map_canvas.get_node("Starfield").material.set_shader_parameter("twinkle",1.0 if on else 0.0); _map._stop_live(); _map.refresh())
	$Layout/Debug/Traffic.item_selected.connect(func(index:int): _test_traffic([0,6,12][index]))
	$Layout/Debug/Control.pressed.connect(func():
		var id := _map._selected_well_id
		_state.set_control(id,&"south" if _state.get_controlling_faction(id) == _state.factions.north else &"north"))
	$Layout/Debug/Paint.pressed.connect(func():
		var w := _state.get_well(_map._selected_well_id)
		w.planets[0].appearance.ocean_color = w.planets[0].appearance.ocean_color.inverted()
		_state.well_changed.emit(w.well_id,UniverseState.Change.ICON | UniverseState.Change.PREVIEW))
	$Layout/Debug/Build.pressed.connect(func():
		var w := _state.get_well(_map._selected_well_id)
		var id := StringName(str(w.well_id)+"_relay")
		if _state.get_station(id): _state.remove_station(id)
		else:
			var relay := WellStationDef.new()
			relay.station_id = id
			relay.display_name = "测试中继站"
			_state.add_station(w.well_id,relay))
	$Layout/Debug/Cache.pressed.connect(func():
		_map._visuals.clear_test_cache()
		_map._stop_live()
		_map.refresh())
	_summary()


func _test_traffic(count: int) -> void:
	var ships := _state.economy.fleet.ships
	ships.clear()
	for i in count:
		var c := ConvoyState.new()
		var well := _state.get_well(StringName("well_%03d" % (i*7)))
		c.id = StringName("fixture_%02d" % i)
		c.origin = well.well_id
		c.destination = well.connected_wells[0]
		c.phase = ConvoyState.Phase.JUMPING
		c.remaining = fmod(float(i),ConvoyState.JUMP_SECONDS)
		ships[c.id] = c


func _process(delta: float) -> void:
	for c: ConvoyState in _state.economy.fleet.ships.values():
		c.remaining = fposmod(c.remaining-delta,ConvoyState.JUMP_SECONDS)
	if is_node_ready() and $Layout/Debug.visible:
		var v := _map._visuals
		$Layout/Debug/Stats.text = "命中 %d / 排队 %d / 动态 %d / 交通 %d / 图标预算 %d MiB" % [v.stats.memory+v.stats.disk,v._queue.size(),_map._active_icons.size(),_map._map_canvas._traffic.rows.size(),v.limits[&"icon"] >> 20]


func _apply(value: String) -> void:
	var digits := value.strip_edges()
	if not digits.is_valid_int() or int(digits) <= 0 or str(int(digits)) != digits.lstrip("+0"):
		$Layout/Tools/Summary.text = "请输入有效的正整数，或点击无限"
		return
	_set_range(int(digits))


func _set_range(hops: int) -> void:
	_hops.text = "" if hops == StarmapReach.UNLIMITED else str(hops)
	_map.set_jump_range(hops)
	_summary()


func _jump(target: StringName) -> void:
	if _map.can_depart_to(target):
		_state.current_well_id = target
		_map.remeasure()
		_summary()


func _summary() -> void:
	var count := 0
	for id in _state.wells:
		if id != _state.current_well_id and _map.can_reach(id):
			count += 1
	$Layout/Tools/Summary.text = "当前位置 %s    可达目的地 %d / %d    独立航网 4 井" % [
		_state.current_well().display_name, count, COUNT - 1,
	]
