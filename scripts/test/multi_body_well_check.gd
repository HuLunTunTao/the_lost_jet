extends "res://scripts/test/enterprise_checks.gd"


func _run() -> void:
	var saved := RpgSession.state
	var s := WellTestFixtures.multi()
	var w := s.current_well()
	var clean := UniverseState.create_new()
	check(clean.current_well().planets.size()==1 and clean.current_well().stations.size()==1,"新局的嵌套数组独立")
	check(s.reindex_world().is_empty(),"多站目录有效")
	var bad := w.stations[1].duplicate() as WellStationDef
	bad.station_id = w.station_id
	check(not s.add_station(w.well_id,bad) and s.get_station(w.station_id)==w.primary(),"重复 ID 不覆盖旧索引")
	var market := s.market_for(&"secondary")
	var main := s.market_for(w.station_id)
	var qty := main.stock_of(&"fusion_cell")
	RpgSession.state = s
	SceneManager.change_scene("gravity_well_ground")
	await scene_changed
	var g := current_scene as GravityWellGround
	check(g._station_nodes.size()==3,"真实 Ground 有三座设施")
	var ids := {}
	for layer in g.get_node("CelestialLayer").get_children():
		for body in layer.get_children():
			ids[body.get_meta("body_id")] = true
	check(ids.size()==6 and ids.has(&"moon_2") and ids.has(&"companion"),"真实井两恒星四行星")
	var bodies := g.get_node("CelestialLayer").find_children("*","",true,false)
	var seen_materials := {}
	for node in bodies:
		if node is SpacePlanet or node is SpaceStar:
			var mat: ShaderMaterial = node._owned_material()
			check(not seen_materials.has(mat.get_instance_id()),"多天体材质独立")
			seen_materials[mat.get_instance_id()] = true
	g._player.global_position = Vector2(-80,0)
	check(g._nearest_station()==w.station_id,"重叠区等距按 ID")
	g._on_station_portal_entered(g._player,w.station_id)
	g._on_station_portal_entered(g._player,&"secondary")
	g._on_station_portal_exited(g._player,w.station_id)
	check(g._portal_ids.has(&"secondary"),"退出一站不清除另一站")
	g._player.global_position = Vector2(280,0)
	g.request_dock()
	check(s.docked_station_id == &"secondary" and g._active_modal is TabletShell,"接入副港")
	var app := (g._active_modal as TabletShell).get_active_app_node() as TradePanel
	check(app != null and app._station_id == &"secondary" and app.get_node("Layout/Title").text.contains("副港"),"标题、库存、结算绑定同一站")
	var before := market.stock_of(&"fusion_cell")
	check(s.buy_commodity(app._station_id,&"fusion_cell",1).ok and market.stock_of(&"fusion_cell")==before-1 and main.stock_of(&"fusion_cell")==qty,"副港成交不改主站库存")
	g._player.global_position = w.primary().position
	g._process(0.0)
	check(g._active_modal == null and s.docked_station_id == &"","离开副港不悄悄切换主站")
	var port := s.get_station(&"secondary")
	port.walkable = true
	g._player.global_position = port.position
	g.request_dock()
	await scene_changed
	check(current_scene is StationInterior and s.docked_station_id == port.station_id,"步行副港不重写为主站")
	RpgSession.undock_to_well()
	await scene_changed
	g = current_scene as GravityWellGround
	check(g._player.position.is_equal_approx(port.position+Vector2(430,0)),"从来源站出口离港")
	s.remove_station(port.station_id)
	check(not g._station_nodes.has(port.station_id) and not s.market_for(port.station_id),"移除使站点和交易失效")
	RpgSession.enter_gravity_well(&"empty")
	await scene_changed
	g = current_scene as GravityWellGround
	check(g._station_nodes.is_empty() and g._jump_gate and g._player and not g._traffic.is_processing(),"纯星门井仍能航行")
	RpgSession.state = saved
	done("multi_body_well")
