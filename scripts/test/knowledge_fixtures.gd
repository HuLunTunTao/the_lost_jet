class_name KnowledgeFixtures
extends RefCounted

static func large() -> UniverseState:
	var s := UniverseState.create_new()
	for i in 200:
		var w := GravityWellDef.new()
		w.install_default_gate()
		w.well_id = StringName("research_%03d" % i)
		w.display_name = "勘探区 %03d" % i
		w.map_position = Vector2((i % 20)*100.0,floori(i/20.0)*100.0)
		for j in 8:
			var p := WellPlanetDef.new()
			p.id = StringName("p%d" % j)
			p.display_name = "伴星 %d" % j
			w.planets.append(p)
		var star := WellStarDef.new()
		star.id = &"sun"
		star.display_name = "主星"
		w.stars.append(star)
		s.wells[w.well_id] = w
	s.reindex_world()
	return s

static func long_text() -> UniverseState:
	var s := UniverseState.create_new()
	var n := KnowledgeNotes.new()
	n.summary = "没有专属图像也能查阅。"
	var sec := KnowledgeSection.new()
	sec.anchor = &"long"
	sec.title = "港务摘记"
	sec.body = "货单、交接记录和修船排期分别登记。请在泊位变更后核对最新编号。\n".repeat(48)
	n.sections.append(sec)
	var w := WellPlanetDef.new()
	w.id = &"long_example"
	w.display_name = "长文与缺图样本"
	w.codex_notes = n
	s.current_well().planets.append(w)
	s.reindex_world()
	return s
