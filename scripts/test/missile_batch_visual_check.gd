extends "res://scripts/test/automated_check_tree.gd"

const ScriptScene := preload("res://scene/entity/ship/homing_missile.tscn")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var host := Node2D.new()
	root.add_child(host)
	current_scene = host
	var reference = ScriptScene.instantiate()
	host.add_child(reference)
	reference.setup(Vector2(150, 200), Vector2.RIGHT, 0, 0, 0.0, CombatDamage.Type.EXPLOSIVE, 0.0, null, null)
	reference.set_physics_process(false)
	var sprite := reference.get_node("AnimatedSprite2D") as AnimatedSprite2D
	sprite.pause()
	var batch = load("res://scripts/entity/ship/missile_batch.gd").new()
	host.add_child(batch)
	batch.launch(Vector2(450, 200), Vector2.RIGHT, 0, 0, 0.0, CombatDamage.Type.EXPLOSIVE, 0.0, null, null)
	batch.set_physics_process(false)
	var checked: Array[int] = []
	var failure := false
	var directory := "res://.godot/perf_runs/missile_proxy/visual"
	DirAccess.make_dir_recursive_absolute(directory)
	for attempt in 1000:
		await process_frame
		var frame := -1
		var index := 0
		for child in batch.get_children():
			if child is MultiMeshInstance2D:
				if child.multimesh.visible_instance_count == 1:
					frame = index
				index += 1
		if frame < 0 or frame in checked:
			continue
		batch.set_process(false)
		sprite.frame = frame
		await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		var bg := image.get_pixel(90, 140)
		var foreground := 0
		var different := 0
		for y in range(140, 260):
			for x in range(90, 210):
				var a := image.get_pixel(x, y)
				var b := image.get_pixel(x + 300, y)
				if a != bg or b != bg:
					foreground += 1
					if maxf(maxf(absf(a.r - b.r), absf(a.g - b.g)), maxf(absf(a.b - b.b), absf(a.a - b.a))) > 0.01:
						different += 1
		image.save_png(directory + "/frame_%d.png" % frame)
		print("missile_batch_visual_frame: frame=%d foreground=%d different=%d" % [frame, foreground, different])
		if foreground == 0 or float(different) / foreground > 0.03:
			failure = true
		checked.append(frame)
		batch.set_process(true)
		if checked.size() == 3:
			break
	if failure or checked.size() != 3:
		push_error("missile_batch_visual_check: rendering mismatch or missing animation frames")
		finish_check(1)
	else:
		print("missile_batch_visual_check: OK all 3 atlas frames")
		finish_check(0)
