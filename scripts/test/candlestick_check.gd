extends "res://scripts/test/automated_check_tree.gd"

const CHART := preload("res://scene/ui/component/charts/candlestick_chart.tscn")
const COUNT := 100000
var failures := 0
var chart: CandlestickChart

func _initialize() -> void:
	_run.call_deferred()

func check(ok: bool, note: String) -> void:
	if not ok:
		failures += 1
		push_error(note)

func _mouse(point: Vector2, button: MouseButton, down: bool) -> void:
	var event := InputEventMouseButton.new()
	event.position = chart.plot.get_global_transform_with_canvas() * point
	event.button_index = button
	event.pressed = down
	root.push_input(event, true)

func _run() -> void:
	chart = CHART.instantiate()
	root.add_child(chart)
	chart.size = Vector2(1050, 500)
	await process_frame
	check(chart.set_bars([]), "empty")
	check(chart.append_bar({"open":1,"high":1,"low":1,"close":1}), "flat")
	check(not chart.set_bars([{"open":NAN}]) and chart.series.size() == 1, "reject atomic")
	var data := []
	for i in COUNT:
		var value := 90.0 + (i % 71)
		data.append({"open":value, "high":value+2, "low":value-2, "close":value+1,
			"event":"test" if i % 7001 == 0 else ""})
	var started := Time.get_ticks_usec()
	check(chart.set_bars(data), "load")
	print("index_usec=", Time.get_ticks_usec()-started)
	var prior := chart.series
	_cancelled(data)
	chart.cancel_load()
	await process_frame
	check(is_same(prior, chart.series), "pending import replaced live data")
	var frames := Engine.get_process_frames()
	var loaded := await chart.set_bars_async(data)
	check(loaded and Engine.get_process_frames() > frames, "incremental import")
	print("async_frames=", Engine.get_process_frames()-frames)
	for i in 80:
		var first := (i * 2531) % COUNT
		var end := mini(first + i * 7 + 1, COUNT)
		var bar := chart.series.aggregate(first, end)
		var high := -INF
		var low := INF
		var events := 0
		for j in range(first, end):
			high = maxf(high, data[j].high)
			low = minf(low, data[j].low)
			events += int(data[j].event != "")
		check(bar.open == data[first].open and bar.close == data[end-1].close and bar.high == high and bar.low == low and bar.event_count == events, "aggregate")
	chart.fit_all()
	await process_frame
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		check(chart.drawn_bars > 0 and chart.drawn_bars < 300, "visible count")
		var point := chart._area.position + chart._area.size * 0.3
		var before := chart._index_at(point.x)
		_mouse(point, MOUSE_BUTTON_WHEEL_UP, true)
		check(chart.span < COUNT and absi(before - chart._index_at(point.x)) <= 1, "zoom anchor")
		_mouse(point, MOUSE_BUTTON_LEFT, true)
		_mouse(point, MOUSE_BUTTON_LEFT, false)
		check(chart.selected >= 0, "selection")
		var locked := chart.selected
		var start_left := chart.left
		_mouse(point, MOUSE_BUTTON_LEFT, true)
		var drag := InputEventMouseMotion.new()
		drag.position = chart.plot.get_global_transform_with_canvas() * (point - Vector2(60, 0))
		drag.button_mask = MOUSE_BUTTON_MASK_LEFT
		root.push_input(drag, true)
		_mouse(point - Vector2(60,0), MOUSE_BUTTON_LEFT, false)
		check(chart.left > start_left and chart.selected == locked, "drag must not select")
		var peak := 0
		var redraws := [0]
		chart.plot.draw.connect(func() -> void: redraws[0] += 1)
		for frame in 72:
			for i in 32:
				chart.zoom_at(0.98 if frame % 24 < 12 else 1.0/0.98, 0.3)
			await RenderingServer.frame_post_draw
			peak = maxi(peak, chart.drawn_bars)
		print("zoom_operations=2304 plot_draws=", redraws[0], " peak_bars=", peak)
		check(peak <= 300 and redraws[0] <= 73 and locked == chart.selected, "coalescing")
		var prior_draws: int = redraws[0]
		for i in 8:
			var motion := InputEventMouseMotion.new()
			motion.position = chart.plot.get_global_transform_with_canvas() * (point + Vector2(i*4, 0))
			root.push_input(motion, true)
			await RenderingServer.frame_post_draw
		check(redraws[0] == prior_draws, "hover repainted plot")
	chart.reset_view()
	chart.jump_event(-1)
	check(chart.selected == 98014, "previous event")
	chart.pan_to(50, 30)
	check(chart.append_bar(data[0]) and chart.left == 50, "history anchoring")
	chart.reset_view()
	check(chart.update_last({"open":1,"high":300,"low":-1,"close":30}), "replace")
	check(chart.series.aggregate(0, COUNT+1).high == 300, "last high")
	check(chart.update_last(data[0]) and chart.series.aggregate(0, COUNT+1).high == 162, "lower high")
	check(chart.set_bars(data.slice(0, 64)), "reset series")
	check(chart.update_last({"open":1,"high":300,"low":-1,"close":30}), "replace full block")
	check(chart.series.aggregate(0,64).high == 300, "parent summary")
	print("candlestick_check failures=", failures, " muted=", AudioServer.is_bus_mute(0))
	finish_check(1 if failures else 0)

func _cancelled(data: Array) -> void:
	var loaded := await chart.set_bars_async(data, 1, false, 250)
	check(not loaded, "stale result")
