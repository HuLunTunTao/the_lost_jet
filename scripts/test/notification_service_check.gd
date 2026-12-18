extends SceneTree

## Headless：NotificationHud 立即替换、定时淡出。

const _Assert := preload("res://scripts/test/check_assert.gd")

const HUD_SCENE: PackedScene = preload("res://scene/ui/hud/notification_hud.tscn")
const HUD := preload("res://scripts/ui/hud/notification_hud.gd")

var _failures: PackedStringArray = []


func _initialize() -> void:
	var host := Node2D.new()
	host.name = "NotifyHost"
	root.add_child(host)
	var hud = HUD_SCENE.instantiate()
	host.add_child(hud)
	process_frame.connect(_after_ready.bind(hud), CONNECT_ONE_SHOT)


func _after_ready(hud: Node) -> void:
	_failures.append_array(await _check_hud(hud))
	hud.queue_free()
	_finish()


func _check_hud(hud: Node) -> PackedStringArray:
	var failures: PackedStringArray = []
	await process_frame
	hud.push("第一条", "", 0.0, HUD.Style.TRACK, true)
	await process_frame
	hud.push("第二条", "", 0.0, HUD.Style.CONTROL, true)
	await process_frame
	_Assert.keep(not (hud.current_title() != "第二条"), "replace should update title immediately, got '%s'" % hud.current_title(), failures)
	hud.push("淡出测试", "", 0.05, HUD.Style.NEUTRAL, true)
	var limit := Time.get_ticks_msec() + 400
	while Time.get_ticks_msec() < limit:
		await process_frame
	await process_frame
	_Assert.keep(not (hud.is_showing()), "timed notification should fade out", failures)
	return failures


func _finish() -> void:
	if _failures.is_empty():
		print("notification_service_check: OK")
		quit(0)
	else:
		for line in _failures:
			push_error("notification_service_check: " + line)
		quit(1)
