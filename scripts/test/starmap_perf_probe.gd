extends SceneTree

## 只采集可见窗口；静止指标与交互回放使用独立运行，不把 headless 视为性能证据。
func _initialize() -> void: _run.call_deferred()

func _run() -> void:
	if DisplayServer.get_name()=="headless": printerr("需要真实前台窗口"); quit(2); return
	var mode:=OS.get_environment("STARMAP_PERF_MODE")
	var interaction:=OS.get_environment("STARMAP_PERF_INTERACTION")=="1"
	var v:=preload("res://scene/test/starmap_200_test.tscn").instantiate()
	root.add_child(v)
	current_scene=v
	await process_frame
	var p:StarmapPanel=v._map
	p.show_motion=mode in ["motion","badges"]
	p.show_badges=mode=="badges"
	p.animate_markers=mode!="static"
	p._map_canvas.get_node("Starfield").material.set_shader_parameter("twinkle",1.0 if p.show_motion else 0.0)
	v._test_traffic(12 if p.show_motion else 0)
	p._stop_live()
	p._zoom=3.5
	p.refresh()
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps=0
	var warm:=Time.get_ticks_usec()
	while Time.get_ticks_usec()-warm<5000000: await process_frame
	var samples:=PackedFloat64Array()
	var start:=Time.get_ticks_usec()
	var last:=start
	var focused:=true
	var draws:=0
	var current_draw:=RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
	var peak_nodes:=0
	var peak_texture_bytes:=0
	var frame:=0
	var next_step:=0.0
	while Time.get_ticks_usec()-start<45000000:
		await process_frame
		var now:=Time.get_ticks_usec()
		var elapsed:=float(now-start)/1e6
		focused=focused and DisplayServer.window_is_focused()
		samples.append(float(now-last)/1000.0)
		last=now
		frame+=1
		current_draw=RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
		if current_draw>0: draws+=1
		peak_nodes=maxi(peak_nodes,get_node_count())
		peak_texture_bytes=maxi(peak_texture_bytes,int(Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED)))
		if interaction and elapsed>=next_step:
			next_step+=0.25
			var step:=int(round(next_step*4))
			match step%16:
				0: p._fit_map()
				1,2,3,4: p._zoom_at(p._map_canvas.size*0.5,1.5)
				5,6: p._pan+=Vector2(48,-22);p._layout_well_buttons()
				7,8,9: p._select_well(StringName("well_%03d" % ((step*13)%200)))
				10: v._configure_layout(2)
				11: v._configure_layout(1)
				12: p.hide()
				13: p.show()
	samples.sort()
	var valid:=focused and draws==frame and DisplayServer.window_get_size()==Vector2i(2200,1200)
	var result:={"mode":mode,"interaction":interaction,"valid":valid,"focused":focused,"draw_frames":draws,"frames":frame,"resolution":str(DisplayServer.window_get_size()),"fps":float(frame)*1e6/(last-start),"p95_ms":samples[ceili(samples.size()*0.95)-1],"peak_nodes":peak_nodes,"peak_texture_bytes":peak_texture_bytes,"queue_peak":p._visuals.stats.peak_queue,"cache":p._visuals.stats,"renderer":RenderingServer.get_current_rendering_method(),"version":Engine.get_version_info().string}
	print("STARMAP_PERF ",JSON.stringify(result))
	quit(0 if valid else 2)
