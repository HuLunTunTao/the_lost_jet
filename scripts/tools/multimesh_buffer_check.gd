extends SceneTree

## 核对 Godot 4.8 TRANSFORM_2D + color 的 MultiMesh buffer 布局（12 float / 实例）。
## MultiMesh RID 要挂到树里的 MultiMeshInstance2D 才会真正分配。

func _initialize() -> void:
	var host := Node2D.new()
	root.add_child(host)
	var inst := MultiMeshInstance2D.new()
	host.add_child(inst)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_2D
	mm.use_colors = true
	var quad := QuadMesh.new()
	quad.size = Vector2(8, 8)
	mm.mesh = quad
	mm.instance_count = 1
	inst.multimesh = mm
	process_frame.connect(func() -> void:
		var t := Transform2D(Vector2(2.0, 0.25), Vector2(-0.5, 1.5), Vector2(11.0, -7.0))
		var c := Color(0.2, 0.4, 0.6, 0.8)
		mm.set_instance_transform_2d(0, t)
		mm.set_instance_color(0, c)
		var native: PackedFloat32Array = mm.buffer
		print("native_buffer_size=%s" % native.size())
		print("native_buffer=%s" % native)
		var packed := PackedFloat32Array()
		packed.resize(maxi(native.size(), 12))
		if native.size() >= 12:
			for i in native.size():
				packed[i] = native[i]
		else:
			packed[0] = t.x.x
			packed[1] = t.x.y
			packed[2] = 0.0
			packed[3] = t.origin.x
			packed[4] = t.y.x
			packed[5] = t.y.y
			packed[6] = 0.0
			packed[7] = t.origin.y
			packed[8] = c.r
			packed[9] = c.g
			packed[10] = c.b
			packed[11] = c.a
		RenderingServer.multimesh_set_buffer(mm.get_rid(), packed)
		var got := mm.get_instance_transform_2d(0)
		var got_c := mm.get_instance_color(0)
		var ok := got.origin.distance_to(t.origin) <= 0.01
		ok = ok and got.x.distance_to(t.x) <= 0.01 and got.y.distance_to(t.y) <= 0.01
		ok = ok and absf(got_c.r - c.r) <= 0.01 and absf(got_c.a - c.a) <= 0.01
		print("roundtrip origin=%s x=%s y=%s color=%s ok=%s" % [got.origin, got.x, got.y, got_c, ok])
		quit(0 if ok else 1)
	, CONNECT_ONE_SHOT)
