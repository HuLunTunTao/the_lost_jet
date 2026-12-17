extends "res://scripts/test/enterprise_checks.gd"

func _side(which: MouseButton) -> void:
	for pressed in [true,false]:
		var e := InputEventMouseButton.new()
		e.button_index = which
		e.pressed = pressed
		root.push_input(e,true)

func _run() -> void:
	var s := UniverseState.create_new()
	var shell: TabletShell = load("res://scene/ui/component/tablet/tablet_shell.tscn").instantiate()
	shell.setup(s)
	root.add_child(shell)
	await process_frame
	await process_frame
	shell.select_app(&"starmap")
	var map := shell.get_active_app_node() as StarmapPanel
	map._select_well(&"shattered_rim")
	var map_diagram := map.get_node("Layout/Side/Portrait") as FieldDiagram
	var well := s.get_well(&"shattered_rim")
	var visuals := map._visuals
	var well_slot := visuals._slot(well.well_id,&"preview")
	check(map_diagram._preview_kind==&"preview" and well_slot.snap.layers.size()>1 and map_diagram.still != well.planets[0].still,"星图用原 Shader 构图，不以行星作占位")
	map.get_node("%Destination").pressed.emit()
	var page := shell.get_active_app_node() as CodexPage
	check(page.subject=="well/shattered_rim" and page.image.visible and page.image.kind=="well" and page.image._visuals==visuals and page.image.still == visuals.detail_texture_for(page.image,well.well_id,&"preview"),"碎星边缘两处共用 Shader 预览及缓存")
	var well_key := page.subject
	var star_key := KnowledgeRef.key("star",well.stars[0].id,well.well_id)
	var planet_key := KnowledgeRef.key("planet",well.planets[0].id,well.well_id)
	page._go(star_key)
	var star := well.stars[0]
	var star_id := StringName(star_key)
	var star_slot := visuals._slot(star_id,&"star")
	check(page.image.visible and page.image._preview_kind==&"star" and star_slot.key!=well_slot.key and star_slot.snap.focus==star.id,"恒星走单星独立快照与缓存键")
	var other := s.get_well(&"qiming_hub")
	var other_id := StringName(KnowledgeRef.key("star",other.stars[0].id,other.well_id))
	check(visuals._slot(other_id,&"star").key!=star_slot.key,"缓存键按井及恒星 ID 区分")
	var renderer := WellVisualService.RENDERER.instantiate() as WellPreviewRenderer
	root.add_child(renderer)
	renderer.configure(star_slot.snap,Vector2i(512,512))
	var rendered := renderer.get_node("Layers").get_child(0) as SpaceStar
	var material := rendered._owned_material()
	check(material.shader.resource_path=="res://resource/shader/space/star.gdshader" and rendered.corona_color==star.corona_color and is_equal_approx(rendered.noise_scale,star.noise_scale) and rendered.animation_speed==0.0,"真实 Shader 节点、日冕噪声参数与冻结动画")
	renderer.queue_free()
	star.noise_scale += 0.125
	s.touch_appearance(well.well_id)
	check(visuals._slot(star_id,&"star").key!=star_slot.key and not visuals._current(star_slot),"外观变化产生新缓存，丢弃旧回调")
	if DisplayServer.get_name() == "headless":
		var fail_slot := visuals._slot(well.well_id,&"preview")
		fail_slot.failed = true
		check(visuals.detail_texture(well.well_id,&"preview")==null and visuals.get_preview(well.well_id)!=null,"失败时详情拒绝焦点对象旧占位，原调用兼容")
		fail_slot.failed = false
	page._go("commodity/fusion_cell")
	check(page.image.visible and page.image.kind=="commodity" and page.image._item=="fusion_cell","聚变电池示意图")
	_side(MOUSE_BUTTON_XBUTTON1)
	check(page.subject==star_key and shell.manager.forward_history.size()==1,"侧键释放不会再次后退")
	_side(MOUSE_BUTTON_XBUTTON1)
	check(page.subject==well_key and shell.manager.forward_history.size()==2,"第二次后退恢复井词条")
	_side(MOUSE_BUTTON_XBUTTON1)
	check(shell.get_active_app_node()==map,"侧键可返回来源星图")
	_side(MOUSE_BUTTON_XBUTTON2)
	check(shell.get_active_app_node()==page and page.subject==well_key,"可由星图侧键前进至原井")
	page._go(planet_key)
	check(page.image.kind=="planet" and page.image.still==well.planets[0].still,"独立行星保持原图")
	_side(MOUSE_BUTTON_XBUTTON2)
	check(page.subject==planet_key and shell.manager.forward_history.is_empty(),"历史分叉清空前进")
	for id in ["red_iron_ore","compute_chip","synth_milk_tea"]:
		page._go("commodity/"+id)
		check(page.image.visible and page.image._item==id,"商品图鉴 "+id)
	var st := WellStationDef.new()
	st.station_id = s.allocate_station_id()
	st.display_name = "临时站"
	check(s.add_station(well.well_id,st),"加入动态站")
	var st_key := KnowledgeRef.key("station",st.station_id)
	page._go(well_key)
	var updated := visuals.descriptor(well.well_id,&"preview")
	check(updated.layers.any(func(layer: Dictionary) -> bool: return layer.id==st.station_id),"动态实体更新共享预览快照")
	page._go(st_key)
	page._go("commodity/fusion_cell")
	_side(MOUSE_BUTTON_XBUTTON1)
	_side(MOUSE_BUTTON_XBUTTON1)
	check(page.subject==well_key,"前进记录包含动态站")
	check(s.remove_station(st.station_id),"回收测试站")
	_side(MOUSE_BUTTON_XBUTTON2)
	check(page.subject=="commodity/fusion_cell","前进跳过已失效的实体")
	page.get_node("%Star").pressed.emit()
	page._go("","home")
	check(page.get_node("%Heading").get_child_count()==1 and page.body.get_node_or_null("HomeGrid") is GridContainer,"首页有档案页首和分类卡片")
	check(page.body.find_child("Card_"+"commodity/fusion_cell".sha256_text().left(18),true,false) != null,"最近阅读可以有同一商品")
	page.get_node("%Saved").pressed.emit()
	check(page.mode=="saved" and page.body.find_child("Card_"+"commodity/fusion_cell".sha256_text().left(18),true,false)!=null,"收藏在独立可达的视图")
	page._go("commodity/fusion_cell")
	page.get_node("%Star").pressed.emit()
	page._go("","saved")
	check(page.body.find_child("Card_"+"commodity/fusion_cell".sha256_text().left(18),true,false)==null,"取消后独立收藏夹刷新")
	page._go("星域与天体","group")
	var boxes := page.body.find_children("*","OptionButton",true,false)
	check(boxes.size()==2,"星域分类的筛选器")
	if not boxes.is_empty():
		var box := boxes[0] as OptionButton
		check(box.get_theme_stylebox("normal","OptionButton") is StyleBoxFlat and box.get_popup().get_theme_stylebox("panel","PopupMenu") == CodexPage.TABLET_THEME.get_stylebox("panel","PopupMenu"),"展开菜单及选择器本体使用平板主题")
	page._go("星域与天体","group","star")
	var row := page.body.find_child("Card_"+star_key.sha256_text().left(18),true,false) as Button
	check(row != null and row.custom_minimum_size.y<=36 and row.find_children("*","Button",true,false).is_empty(),"筛选结果是紧凑整行，无内嵌按钮")
	if row:
		var title := row.find_child("Title",true,false) as Label
		var meta := row.find_child("Metadata",true,false) as Label
		check(title.text==star.display_name and meta.text==well.display_name and not page.image.visible and not is_instance_valid(page.image._visuals),"单类仅正式名称与所属井，无重复类型或列表缩略图")
		row.pressed.emit()
		check(page.subject==star_key,"整行可跳到星条目")
	var running: Array = s.tablet.running.duplicate()
	var before_focus := page.get_node("%Search") as Control
	before_focus.grab_focus()
	shell.dock.get_node("tasks").pressed.emit()
	check(shell.overlay.visible and shell._panel=="Tasks","真实运行中应用入口")
	var back := shell.tasks.get_node("Actions/Return") as Button
	check(back.visible and back.focus_mode==Control.FOCUS_ALL and not back.disabled,"可用键盘和手柄聚焦返回")
	back.pressed.emit()
	check(not shell.overlay.visible and s.tablet.running==running and shell.get_active_app_node()==page and before_focus.has_focus(),"退出任务页不关闭应用，正常恢复焦点")
	# Break the responsive thresholds by sizing the actual control, not
	# just resizing the external window (the project uses viewport stretch).
	var responsive := load("res://scene/ui/component/tablet/app/codex/codex.tscn").instantiate() as CodexPage
	responsive.setup(s)
	root.add_child(responsive)
	responsive.size = Vector2(900,700)
	await process_frame
	check(responsive.body.get_node("HomeGrid").columns==1 and not responsive.get_node("%Directory").visible,"900 宽：单列分类和可收起目录")
	responsive.get_node("%Catalog").pressed.emit()
	check(responsive.get_node("%Directory").visible,"窄屏目录可打开")
	responsive.mode = "entry"
	responsive.subject = well_key
	responsive.refresh()
	check(responsive.get_node("%Info").get_parent()==responsive.get_node("%Columns") and responsive.image.size.x<=900,"窄屏单栏图文")
	responsive.size = Vector2(1440,800)
	await process_frame
	check(responsive.get_node("%Info").get_parent()==responsive.get_node("%Aside") and responsive.get_node("%Aside").visible,"宽屏恢复独立图文栏")
	responsive.queue_free()
	shell.queue_free()
	await process_frame
	done("knowledge_refresh")
