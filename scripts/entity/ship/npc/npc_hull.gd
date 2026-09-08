class_name NpcHull
extends RefCounted

## 保护对象碰撞形外扩后的 SDF：圆 / 矩形 / 胶囊。sdf>0 在外。

const _Probe := preload("res://scripts/debug/perf_probe.gd")

static var cache_enabled: bool = true
static var _shape_cache: Dictionary = {}
static var _list_cache: Dictionary = {}
static var _extent_cache: Dictionary = {}


static func clear_cache() -> void:
	_shape_cache.clear()
	_list_cache.clear()
	_extent_cache.clear()


static func invalidate(body: Node) -> void:
	if body == null:
		return
	var id := body.get_instance_id()
	_shape_cache.erase(id)
	_list_cache.erase(id)
	_extent_cache.erase(id)


static func bump_epoch(body: Node) -> void:
	if body == null or not is_instance_valid(body):
		return
	body.set_meta(&"hull_geom_epoch", int(body.get_meta(&"hull_geom_epoch", 0)) + 1)
	invalidate(body)


## 计算物体相对自身原点的最远碰撞包围半径。
static func hull_extent_radius(body: Node) -> float:
	if body == null or not is_instance_valid(body):
		return 16.0
	var id := body.get_instance_id()
	if cache_enabled and _extent_cache.has(id):
		var item: Dictionary = _extent_cache[id]
		if int(body.get_meta(&"hull_geom_epoch", 0)) == int(item.get("epoch", 0)):
			return float(item.get("radius", 16.0))
	var origin := Vector2.ZERO
	if body is Node2D:
		origin = (body as Node2D).global_position
	var shapes := shape_list(body)
	var max_ext := 16.0
	if shapes.is_empty():
		if body.has_method("hull_radius"):
			max_ext = float(body.call("hull_radius"))
	else:
		for s in shapes:
			max_ext = maxf(max_ext, _shape_extent(s.shape, s.xf, origin))
	if cache_enabled:
		_extent_cache[id] = {
			"radius": max_ext,
			"epoch": int(body.get_meta(&"hull_geom_epoch", 0)),
		}
	return max_ext


static func query_body(body: Node, from: Vector2, inflate: float) -> Dictionary:
	var shapes := shape_list(body)
	if shapes.is_empty():
		var origin := Vector2.ZERO
		if body is Node2D:
			origin = (body as Node2D).global_position
		return _query_disk(origin, 16.0, from, inflate)
	if shapes.size() == 1:
		var item: Dictionary = shapes[0]
		return query_shape(item.shape, item.xf, from, inflate)
	var best_q: Dictionary = {}
	var min_sdf := INF
	for item in shapes:
		var q: Dictionary = query_shape(item.shape, item.xf, from, inflate)
		var s: float = float(q.get("sdf", INF))
		if s < min_sdf:
			min_sdf = s
			best_q = q
	return best_q


static func query_shape(shape: Shape2D, xf: Transform2D, from: Vector2, inflate: float) -> Dictionary:
	_Probe.bump(&"hull.query_shape")
	inflate = maxf(inflate, 0.0)
	if shape is CircleShape2D:
		var r: float = (shape as CircleShape2D).radius * _max_scale(xf)
		return _query_disk(xf.origin, r, from, inflate)
	if shape is RectangleShape2D:
		return _query_rect(shape as RectangleShape2D, xf, from, inflate)
	if shape is CapsuleShape2D:
		return _query_capsule(shape as CapsuleShape2D, xf, from, inflate)
	return _query_disk(xf.origin, 16.0 * _max_scale(xf), from, inflate)


static func sdf_shape(shape: Shape2D, xf: Transform2D, from: Vector2, inflate: float) -> float:
	inflate = maxf(inflate, 0.0)
	if shape is CircleShape2D:
		var r: float = (shape as CircleShape2D).radius * _max_scale(xf) + inflate
		return from.distance_to(xf.origin) - maxf(r, 1.0)
	if shape is RectangleShape2D:
		return _sdf_rect(shape as RectangleShape2D, xf, from, inflate)
	if shape is CapsuleShape2D:
		return _sdf_capsule(shape as CapsuleShape2D, xf, from, inflate)
	return from.distance_to(xf.origin) - maxf(16.0 * _max_scale(xf) + inflate, 1.0)


static func ray_surface(shape: Shape2D, xf: Transform2D, origin: Vector2, dir: Vector2, inflate: float) -> Vector2:
	if dir.length_squared() < 0.0001:
		dir = Vector2.RIGHT
	else:
		dir = dir.normalized()
	if sdf_shape(shape, xf, origin, inflate) >= 0.0:
		return origin
	if shape is CircleShape2D:
		var r: float = (shape as CircleShape2D).radius * _max_scale(xf) + inflate
		r = maxf(r, 1.0)
		var oc := origin - xf.origin
		var b := oc.dot(dir)
		var c := oc.dot(oc) - r * r
		var disc := b * b - c
		if disc < 0.0:
			return xf.origin + dir * r
		var t := -b + sqrt(disc)
		if t < 0.0:
			t = -b - sqrt(disc)
		return origin + dir * maxf(t, 0.0)
	var t_lo := 0.0
	var t_hi := 8000.0
	for _i in 28:
		var t := (t_lo + t_hi) * 0.5
		if sdf_shape(shape, xf, origin + dir * t, inflate) < 0.0:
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
	var started := _Probe.begin()
	_Probe.bump(&"hull.primary_shape")
	var best: Dictionary = {}
	if body == null or not is_instance_valid(body):
		_Probe.end(&"NpcHull.primary_shape", started)
		return best
	if cache_enabled:
		best = _cached_primary(body)
		if not best.is_empty():
			_Probe.bump(&"hull.primary_shape.cache_hit")
			_Probe.end(&"NpcHull.primary_shape", started)
			return best
	_Probe.bump(&"hull.primary_shape.scan")
	var found: Array[Dictionary] = []
	_collect_shapes(body, found)
	var best_r := -1.0
	for item in found:
		var r: float = min_half_extent(item.shape, item.xf)
		if r > best_r:
			best_r = r
			best = item
	if cache_enabled and not best.is_empty() and best.get("node") is CollisionShape2D:
		var col := best["node"] as CollisionShape2D
		_shape_cache[body.get_instance_id()] = {
			"col": col,
			"shape": col.shape,
			"scale": col.global_scale,
			"disabled": col.disabled,
			"epoch": int(body.get_meta(&"hull_geom_epoch", 0)),
		}
	_Probe.end(&"NpcHull.primary_shape", started)
	return best


## 建筑/站体全部物理碰撞形。缓存 CollisionShape2D 节点，每次读当前 global_transform。
static func shape_list(body: Node) -> Array:
	var started := _Probe.begin()
	if body == null or not is_instance_valid(body):
		_Probe.end(&"NpcHull.shape_list", started)
		return []
	if cache_enabled:
		var cached: Variant = _cached_list(body)
		if cached != null:
			_Probe.bump(&"hull.shape_list.cache_hit")
			_Probe.end(&"NpcHull.shape_list", started)
			return cached as Array
	_Probe.bump(&"hull.shape_list.scan")
	var found: Array[Dictionary] = []
	_collect_shapes(body, found)
	if cache_enabled:
		var cols: Array = []
		for item in found:
			cols.append(item.get("node"))
		_list_cache[body.get_instance_id()] = {
			"cols": cols,
			"epoch": int(body.get_meta(&"hull_geom_epoch", 0)),
		}
	_Probe.end(&"NpcHull.shape_list", started)
	return found


static func _cached_list(body: Node) -> Variant:
	var id := body.get_instance_id()
	if not _list_cache.has(id):
		return null
	var cached: Dictionary = _list_cache[id]
	if int(body.get_meta(&"hull_geom_epoch", 0)) != int(cached.get("epoch", 0)):
		_list_cache.erase(id)
		return null
	var cols: Array = cached.get("cols", [])
	var items: Array = []
	for col_v in cols:
		if not (col_v is CollisionShape2D) or not is_instance_valid(col_v):
			_list_cache.erase(id)
			return null
		var col := col_v as CollisionShape2D
		if col.disabled or col.shape == null:
			_list_cache.erase(id)
			return null
		items.append({"shape": col.shape, "xf": col.global_transform, "node": col})
	return items


static func _cached_primary(body: Node) -> Dictionary:
	var id := body.get_instance_id()
	if not _shape_cache.has(id):
		return {}
	var cached: Dictionary = _shape_cache[id]
	var col: CollisionShape2D = cached.get("col") as CollisionShape2D
	if col == null or not is_instance_valid(col):
		_shape_cache.erase(id)
		return {}
	if col.disabled != bool(cached.get("disabled", false)):
		_shape_cache.erase(id)
		return {}
	if col.shape != cached.get("shape"):
		_shape_cache.erase(id)
		return {}
	if int(body.get_meta(&"hull_geom_epoch", 0)) != int(cached.get("epoch", 0)):
		_shape_cache.erase(id)
		return {}
	if not col.disabled and col.shape != null:
		return {"shape": col.shape, "xf": col.global_transform, "node": col}
	_shape_cache.erase(id)
	return {}


static func _collect_shapes(n: Node, found: Array[Dictionary], root: Node = null) -> void:
	if n is Area2D:
		return
	if root == null:
		root = n
	elif n is Combatant:
		return
	if n is CollisionShape2D:
		var col := n as CollisionShape2D
		if not col.disabled and col.shape != null:
			found.append({"shape": col.shape, "xf": col.global_transform, "node": col})
	for child in n.get_children():
		if child is Area2D:
			continue
		if child is Combatant:
			continue
		_collect_shapes(child, found, root)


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


static func _sdf_rect(shape: RectangleShape2D, xf: Transform2D, from: Vector2, inflate: float) -> float:
	var rot := xf.get_rotation()
	var scl := xf.get_scale()
	var he: Vector2 = shape.size * 0.5
	he = Vector2(absf(he.x * scl.x), absf(he.y * scl.y))
	var p := (from - xf.origin).rotated(-rot)
	var q := Vector2(absf(p.x) - he.x, absf(p.y) - he.y)
	if q.x > 0.0 and q.y > 0.0:
		return q.length() - inflate
	return maxf(q.x, q.y) - inflate


static func _sdf_capsule(shape: CapsuleShape2D, xf: Transform2D, from: Vector2, inflate: float) -> float:
	var rot := xf.get_rotation()
	var scl := xf.get_scale()
	var rad: float = shape.radius * _max_scale(xf)
	var height: float = shape.height * absf(scl.y)
	var half_seg := maxf(height * 0.5 - rad, 0.0)
	var p := (from - xf.origin).rotated(-rot)
	var py := clampf(p.y, -half_seg, half_seg)
	var delta := p - Vector2(0.0, py)
	var dist := delta.length()
	var sdf_core: float = -rad if dist <= 0.0001 else dist - rad
	return sdf_core - inflate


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


static func _shape_extent(shape: Shape2D, xf: Transform2D, origin: Vector2) -> float:
	var scl := xf.get_scale()
	var maxs := maxf(absf(scl.x), absf(scl.y))
	if shape is CircleShape2D:
		return origin.distance_to(xf.origin) + (shape as CircleShape2D).radius * maxs
	if shape is RectangleShape2D:
		var he: Vector2 = (shape as RectangleShape2D).size * 0.5
		var farthest := 0.0
		for sx in [-1.0, 1.0]:
			for sy in [-1.0, 1.0]:
				var p := xf * Vector2(he.x * sx, he.y * sy)
				farthest = maxf(farthest, origin.distance_to(p))
		return farthest
	if shape is CapsuleShape2D:
		var cap := shape as CapsuleShape2D
		var along := cap.height * 0.5
		var a := xf * Vector2(0.0, -along)
		var b := xf * Vector2(0.0, along)
		return maxf(origin.distance_to(a), origin.distance_to(b)) + cap.radius * maxs
	if shape is ConvexPolygonShape2D:
		var farthest_p := 0.0
		for v in (shape as ConvexPolygonShape2D).points:
			farthest_p = maxf(farthest_p, origin.distance_to(xf * v))
		return farthest_p
	return origin.distance_to(xf.origin) + 16.0 * maxs
