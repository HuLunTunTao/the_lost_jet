class_name WellTestFixtures
extends RefCounted

static func chain() -> UniverseState:
	var state := UniverseState.create_new()
	state.universe_key = "fixture/jump-chain/v1"
	for id: String in ["A","B","C","D","E","F","G","H","X","Y","Z"]:
		var well := GravityWellDef.new()
		well.install_default_gate()
		well.well_id = StringName(id)
		well.display_name = id
		well.map_position = Vector2(id.unicode_at(0)-65,0)
		state.wells[well.well_id] = well
	for pair: String in ["AB","BC","CD","DE","EF","FG","GH","XY"]:
		state.wells[pair[0]].connected_wells.append(StringName(pair[1]))
		state.wells[pair[1]].connected_wells.append(StringName(pair[0]))
	state.wells.H.connected_wells.append(&"Z")
	state.current_well_id = &"A"
	state.docked_station_id = &""
	state.last_well_entry_mode = &"jump_gate"
	state.reindex_world()
	return state


static func multi() -> UniverseState:
	var state := UniverseState.create_new()
	state.universe_key = "fixture/multi/v1"
	var w := state.current_well()
	w.pirate_count = 0
	w.patrol_count = 0
	for i in 3:
		var planet := w.planets[0].duplicate_deep() as WellPlanetDef
		planet.id = StringName("moon_%d" % i)
		planet.diameter = 400.0 + 200*i
		planet.offset += Vector2(1050*i, -670*(i+1))
		planet.appearance.ocean_color = Color.from_hsv(float(i)/3.0,0.7,0.8)
		w.planets.append(planet)
	var star := w.stars[0].duplicate_deep() as WellStarDef
	star.id = &"companion"
	star.dark_color = Color.DARK_BLUE
	star.position += Vector2(1250, -170)
	w.stars.append(star)
	var port := WellStationDef.new()
	port.station_id = &"secondary"
	port.display_name = "副港终端"
	port.position = Vector2(200,0)
	port.company_id = &"red_iron_mining"
	var closed := WellStationDef.new()
	closed.station_id = &"sealed"
	closed.display_name = "无人设施"
	closed.position = Vector2(-690,-220)
	closed.dockable = false
	w.stations.append(port)
	w.stations.append(closed)
	var m := StationMarketState.new()
	m.station_id = port.station_id
	m.station_name = port.display_name
	m.company_id = port.company_id
	for cid in state.commodities:
		m.configure_entry(cid, 20, 8, 8)
	state.markets[port.station_id] = m
	var empty := GravityWellDef.new()
	empty.install_default_gate()
	empty.well_id = &"empty"
	empty.display_name = "空井"
	empty.connected_wells.append(w.well_id)
	w.connected_wells.append(empty.well_id)
	state.wells[empty.well_id] = empty
	state.reindex_world()
	state.docked_station_id = &""
	state.last_station_id = w.station_id
	return state
