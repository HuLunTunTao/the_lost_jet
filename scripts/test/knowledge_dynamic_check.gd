extends "res://scripts/test/enterprise_checks.gd"

func _run() -> void:
	var s := UniverseState.create_new()
	var kb := s.knowledge()
	var id := s.current_well().primary_station_id
	var old_key := KnowledgeRef.key("station",id)
	kb.toggle(old_key)
	check(s.remove_station(id),"移除旧站")
	check(not kb.can_open(old_key) and not s.markets.has(id),"旧词条与旧行情同步失效")
	var new_st := WellStationDef.new()
	new_st.station_id = id
	new_st.display_name = "启明综合空间站"
	check(not s.add_station(s.current_well_id,new_st),"拒绝复用旧 ID")
	new_st.station_id = s.allocate_station_id()
	check(s.add_station(s.current_well_id,new_st),"新同名站")
	var nk := KnowledgeRef.key("station",new_st.station_id)
	check(kb.can_open(nk) and not kb.favorites.has(nk),"收藏不串站")
	s.set_operator(new_st.station_id,&"red_iron_mining")
	check(kb.entry(nk).links.values().has("company/red_iron_mining"),"实时运营方")
	s.set_operator(new_st.station_id,&"qiming_commerce")
	check(not kb.entry("company/red_iron_mining").links.values().has(nk),"旧反向关系消失")
	check(not kb.can_open("company/spv") and kb.search("离岸 SPV").is_empty(),"不可发现隐藏企业")
	s.equity.revealed = true
	check(kb.can_open("company/spv"),"披露生效")
	s.equity.revealed = false
	check(not kb.can_open("company/spv"),"撤销立即生效")
	done("knowledge_dynamic")
