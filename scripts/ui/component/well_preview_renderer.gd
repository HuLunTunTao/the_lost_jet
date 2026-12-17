class_name WellPreviewRenderer
extends SubViewport

var ids: Array[StringName] = []


func _init() -> void:
	world_2d = World2D.new()


func clear() -> void:
	render_target_update_mode = SubViewport.UPDATE_DISABLED
	for child in $Layers.get_children():
		$Layers.remove_child(child)
		child.free()
	ids.clear()


func configure(snapshot: Dictionary, dimensions: Vector2i, live := false, phase := 0) -> void:
	clear()
	size = dimensions
	var preview: bool = snapshot.kind == &"preview"
	$Sky.visible = preview
	if preview:
		var sky := $Sky as ColorRect
		sky.size = Vector2(size)
		var mat := sky.material as ShaderMaterial
		mat.set_shader_parameter("ambient", snapshot.ambient)
		mat.set_shader_parameter("sector", float(String(snapshot.id).sha256_text().left(6).hex_to_int() % 997))
		mat.set_shader_parameter("visible_sun", 0.0) # 恒星由实际图层绘制。
		var nebula: Dictionary = snapshot.nebula
		var tint: Color = nebula.get("tint", Color.BLACK)
		mat.set_shader_parameter("haze", tint * float(nebula.get("strength", 0.0)) if nebula.get("enabled", false) else Color.BLACK)
	var i := 0
	for d: Dictionary in snapshot.layers:
		var center := Vector2(0.68, 0.52) if preview else Vector2(0.5, 0.5)
		var scale_ratio := 0.82 if not preview else 0.96
		if i > 0:
			center = [Vector2(0.18,0.27),Vector2(0.36,0.32),Vector2(0.24,0.71),Vector2(0.82,0.77)][(i-1)%4]
			scale_ratio = 0.27 if d.kind != "station" else 0.21
		if preview and snapshot.composition.has(d.id):
			var custom: Vector3 = snapshot.composition[d.id]
			center = Vector2(custom.x, custom.y)
			scale_ratio = clampf(custom.z, 0.02, 3.0)
		var diameter := float(mini(size.x, size.y)) * scale_ratio
		var obj: Node2D
		if d.kind == "station":
			var sprite := Sprite2D.new()
			sprite.texture = load(d.texture) if not String(d.texture).is_empty() else null
			if sprite.texture: sprite.scale = Vector2.ONE * diameter / maxf(sprite.texture.get_size().x, sprite.texture.get_size().y)
			obj = sprite
		else:
			var def: Resource = WellStarDef.new() if d.kind == "star" else WellPlanetDef.new()
			var look: Resource = def if d.kind == "star" else def.appearance
			for key in d.look: look.set(key, d.look[key])
			def.id = d.id
			def.diameter = maxf(64.0, diameter)
			obj = WellBodies.instantiate_body(def, not live)
			obj.scale = Vector2.ONE * diameter / def.diameter
			if not live and d.kind == "planet":
				var mat: ShaderMaterial = obj._owned_material()
				if mat:
					mat.set_shader_parameter("fixed_clock", 0.0)
					mat.set_shader_parameter("bake_phase", float(phase) / 16.0)
		obj.position = center * Vector2(size)
		obj.z_index = 2 if i == 0 else 1 - i
		$Layers.add_child(obj)
		if not live: obj.set_process(false)
		ids.append(d.id)
		i += 1
	render_target_update_mode = SubViewport.UPDATE_ALWAYS if live else SubViewport.UPDATE_ONCE
