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


static func _body_extent(d: Dictionary) -> float:
	var kind := String(d.get("kind", ""))
	var diam := float(d.get("diameter", 64.0))
	if kind == "station":
		return 220.0
	if kind == "star":
		return maxf(diam, 120.0)
	return maxf(diam, 64.0)


static func _layout_z(d: Dictionary) -> int:
	match String(d.get("kind", "")):
		"star": return 0
		"planet": return 10
		"station": return 20
		_: return 5


static func _auto_layout(snapshot: Dictionary) -> Dictionary:
	var layers: Array = snapshot.get("layers", [])
	if layers.is_empty():
		return {}
	var min_p := Vector2(INF, INF)
	var max_p := Vector2(-INF, -INF)
	for d: Dictionary in layers:
		var p: Vector2 = d.get("position", Vector2.ZERO)
		var pad := _body_extent(d) * 0.55
		min_p = min_p.min(p - Vector2(pad, pad))
		max_p = max_p.max(p + Vector2(pad, pad))
	var span := max_p - min_p
	var center_well := (min_p + max_p) * 0.5
	var half := maxf(maxf(span.x, span.y) * 0.5, 120.0)
	var margin := 0.07
	var usable := 1.0 - margin * 2.0
	var short_span := half * 2.0
	var out := {}
	for d: Dictionary in layers:
		var p: Vector2 = d.get("position", Vector2.ZERO)
		var rel := (p - center_well) / short_span
		var norm := Vector2(0.5, 0.5) + rel * usable
		norm = norm.clamp(Vector2(margin, margin), Vector2(1.0 - margin, 1.0 - margin))
		var extent := _body_extent(d)
		var scale_ratio := clampf(extent / (short_span * 1.05), 0.035, 0.62)
		if String(d.get("kind")) == "station":
			scale_ratio = clampf(scale_ratio * 1.15, 0.08, 0.28)
		out[d.id] = {"center": norm, "scale_ratio": scale_ratio}
	return out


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
	var auto := _auto_layout(snapshot) if preview else {}
	var i := 0
	for d: Dictionary in snapshot.layers:
		var center := Vector2(0.68, 0.52) if preview else Vector2(0.5, 0.5)
		var scale_ratio := 0.82 if not preview else 0.96
		if preview and snapshot.composition.has(d.id):
			var custom: Vector3 = snapshot.composition[d.id]
			center = Vector2(custom.x, custom.y)
			scale_ratio = clampf(custom.z, 0.02, 3.0)
		elif preview and auto.has(d.id):
			var mapped: Dictionary = auto[d.id]
			center = mapped.center
			scale_ratio = mapped.scale_ratio
		elif i > 0:
			center = [Vector2(0.18,0.27),Vector2(0.36,0.32),Vector2(0.24,0.71),Vector2(0.82,0.77)][(i-1)%4]
			scale_ratio = 0.27 if d.kind != "station" else 0.21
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
				var pmat: ShaderMaterial = obj._owned_material()
				if pmat:
					pmat.set_shader_parameter("fixed_clock", 0.0)
					pmat.set_shader_parameter("bake_phase", float(phase) / 16.0)
		obj.position = center * Vector2(size)
		obj.z_index = _layout_z(d) + i
		$Layers.add_child(obj)
		if not live: obj.set_process(false)
		ids.append(d.id)
		i += 1
	render_target_update_mode = SubViewport.UPDATE_ALWAYS if live else SubViewport.UPDATE_ONCE