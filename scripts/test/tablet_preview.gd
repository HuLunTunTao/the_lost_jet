extends Control


func _ready() -> void:
	if OS.get_environment("AUTOMATED_TEST_MUTE_AUDIO") == "1":
		AudioServer.set_bus_mute(0, true)
	var state := UniverseState.create_new()
	var tablet := preload("res://scene/ui/component/tablet/tablet_shell.tscn").instantiate() as TabletShell
	tablet.setup(
		state, {"station_id": state.docked_station_id, "allow_trade": true, "allow_refit": true, "allow_repair": true}
	)
	tablet.closed.connect(get_tree().quit)
	add_child(tablet)
	if "--tablet-captures" in OS.get_cmdline_user_args():
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://.godot/qa"))
		state.docked_station_id = state.current_well().station_id
		await get_tree().create_timer(0.3, true, false, true).timeout
		for id in [
			&"home", &"enterprise", &"finance", &"starmap", &"contacts", &"profile", &"social", &"trade", &"refit"
		]:
			tablet.select_app(id)
			await _capture(id)
			if id == &"home":
				await _capture("home_motion")
				for key in ["binary", "horizon", "orbit"]:
					tablet._action(&"Wallpaper")
					await _capture(key)
		tablet._toggle("Tasks")
		await _capture("tasks")
		tablet._toggle("Messages")
		await _capture("messages")
		print("Preview muted=", AudioServer.is_bus_mute(0))
		get_tree().quit()


func _capture(id: String) -> void:
	await get_tree().create_timer(0.26, true, false, true).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://.godot/qa/" + id + ".png")
