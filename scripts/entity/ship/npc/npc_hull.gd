class_name NpcHull
extends RefCounted

## 保护对象碰撞形外扩后的 SDF：圆 / 矩形 / 胶囊。sdf>0 在外。


static func query_body(body: Node, from: Vector2, inflate: float) -> Dictionary:
	var prim := primary_shape(body)
	if prim.is_empty():
		var origin := Vector2.ZERO
		if body is Node2D:
			origin = (body as Node2D).global_position
		return _query_disk(origin, 16.0, from, inflate)
	return query_shape(prim.shape, prim.xf, from, inflate)


static func query_shape(shape: Shape2D, xf: Transform2D, from: Vector2, inflate: float) -> Dictionary:
	inflate = maxf(inflate, 0.0)
	if shape is CircleShape2D:
		var r: float = (shape as CircleShape2D).radius * _max_scale(xf)
		return _query_disk(xf.origin, r, from, inflate)
	if shape is RectangleShape2D:
		return _query_rect(shape as RectangleShape2D, xf, from, inflate)
	if shape is CapsuleShape2D:
		return _query_capsule(shape as CapsuleShape2D, xf, from, inflate)
	return _query_disk(xf.origin, 16.0 * _max_scale(xf), from, inflate)


static func ray_surface(shape: Shape2D, xf: Transform2D, origin: Vector2, dir: Vector2, inflate: float) -> Vector2:
	if dir.length_squared() < 0.0001:
		dir = Vector2.RIGHT
	else:
		dir = dir.normalized()
	var t_lo := 0.0
	var t_hi := 8000.0
	for _i in 28:
		var t := (t_lo + t_hi) * 0.5
		var q := query_shape(shape, xf, origin + dir * t, inflate)
		if float(q.sdf) < 0.0:
			t_lo = t
		else:
			t_hi = t
	return origin + dir * t_hi


static func ray_surface_body(body: Node, origin: Vector2, dir: Vector2, inflate: float) -> Vector2:
	var prim := primary_shape(body)
	if prim.is_empty():
		if dir.length_squared() < 0.0001:
			dir = Vector2.RIGHT
		return origin + dir.normalized() * maxf(inflate, 16.0)
	return ray_surface(prim.shape, prim.xf, origin, dir, inflate)


static func min_half_extent(shape: Shape2D, xf: Transform2D) -> float:
	var scl := xf.get_scale()
	if shape is CircleShape2D:
		return (shape as CircleShape2D).radius * _max_scale(xf)
	if shape is RectangleShape2D:
		var he: Vector2 = (shape as RectangleShape2D).size * 0.5
		return minf(absf(he.x * scl.x), absf(he.y * scl.y))
	if shape is CapsuleShape2D:
		return (shape as CapsuleShape2D).radius * _max_scale(xf)
	return 16.0 * _max_scale(xf)


static func min_half_extent_body(body: Node) -> float:
	var prim := primary_shape(body)
	if prim.is_empty():
		return 16.0
	return min_half_extent(prim.shape, prim.xf)


## 船体物理碰撞（跳过 Area2D 拾取圈）。
static func primary_shape(body: Node) -> Dictionary:
	var found: Array[Dictionary] = []
	_collect_shapes(body, found)
	var best: Dictionary = {}
	var best_r := -1.0
	for item in found:
		var r: float = min_half_extent(item.shape, item.xf)
		if r > best_r:
			best_r = r
			best = item
	return best


static func _collect_shapes(n: Node, found: Array[Dictionary]) -> void:
	if n is Area2D:
		return
	if n is CollisionShape2D:
		var col := n as CollisionShape2D
		if not col.disabled and col.shape != null:
			found.append({"shape": col.shape, "xf": col.global_transform})
	for child in n.get_children():
		if child is Area2D:
			continue
		_collect_shapes(child, found)


static func _query_disk(center: Vector2, radius: float, from: Vector2, inflate: float) -> Dictionary:
	var r := maxf(radius + inflate, 1.0)
	var offset := from - center
	var dist := offset.length()
	var n := Vector2.RIGHT
	if dist > 0.0001:
		n = offset / dist
	return {
		"closest": center + n * r,
		"normal": n,
		"sdf": dist - r,
	}


static func _query_rect(shape: RectangleShape2D, xf: Transform2D, from: Vector2, inflate: float) -> Dictionary:
	var origin := xf.origin
	var rot := xf.get_rotation()
	var scl := xf.get_scale()
	var he: Vector2 = shape.size * 0.5
	he = Vector2(absf(he.x * scl.x), absf(he.y * scl.y))
	var p := (from - origin).rotated(-rot)
	var q := Vector2(absf(p.x) - he.x, absf(p.y) - he.y)
	var sdf_box: float
	var n_local: Vector2
	if q.x > 0.0 and q.y > 0.0:
		var ol := q.length()
		sdf_box = ol
		n_local = q / ol if ol > 0.0001 else Vector2.RIGHT
		n_local = Vector2(n_local.x * signf(p.x), n_local.y * signf(p.y))
	elif q.x > q.y:
		sdf_box = q.x
		n_local = Vector2(_sign_or(p.x, 1.0), 0.0)
	else:
		sdf_box = q.y
		n_local = Vector2(0.0, _sign_or(p.y, 1.0))
	var sdf := sdf_box - inflate
	var n := n_local.rotated(rot)
	if n.length_squared() < 0.0001:
		n = Vector2.RIGHT
	else:
		n = n.normalized()
	return {
		"closest": from - n * sdf,
		"normal": n,
		"sdf": sdf,
	}


static func _query_capsule(shape: CapsuleShape2D, xf: Transform2D, from: Vector2, inflate: float) -> Dictionary:
	var origin := xf.origin
	var rot := xf.get_rotation()
	var scl := xf.get_scale()
	var rad: float = shape.radius * _max_scale(xf)
	var height: float = shape.height * absf(scl.y)
	var half_seg := maxf(height * 0.5 - rad, 0.0)
	var p := (from - origin).rotated(-rot)
	var py := clampf(p.y, -half_seg, half_seg)
	var delta := p - Vector2(0.0, py)
	var dist := delta.length()
	var n_local := Vector2.RIGHT
	var sdf_core: float
	if dist > 0.0001:
		n_local = delta / dist
		sdf_core = dist - rad
	else:
		sdf_core = -rad
	var sdf := sdf_core - inflate
	var n := n_local.rotated(rot)
	if n.length_squared() < 0.0001:
		n = Vector2.RIGHT
	else:
		n = n.normalized()
	return {
		"closest": from - n * sdf,
		"normal": n,
		"sdf": sdf,
	}


static func _max_scale(xf: Transform2D) -> float:
	var scl := xf.get_scale()
	return maxf(absf(scl.x), absf(scl.y))


static func _sign_or(v: float, fallback: float) -> float:
	if absf(v) < 0.0001:
		return fallback
	return signf(v)
