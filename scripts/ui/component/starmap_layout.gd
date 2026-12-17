extends RefCounted

## 固定井保留原坐标。自动井按航道邻接关系排布，结果只供当前星图使用。
static func arrange(wells: Dictionary) -> Dictionary:
	var ids := wells.keys()
	ids.sort()
	var fixed := {}
	var movable: Array[StringName] = []
	var bounds := Rect2()
	for id in ids:
		var well := wells[id] as GravityWellDef
		if well.auto_layout:
			movable.append(id)
		else:
			bounds = Rect2(well.map_position, Vector2.ZERO) if fixed.is_empty() else bounds.expand(well.map_position)
			fixed[id] = well.map_position
	if movable.is_empty():
		return fixed

	# 用锚点跨度估计间距，兼容像素和归一化坐标。无锚点时使用单位间距。
	var gap := bounds.size.length() / sqrt(float(ids.size()))
	if bounds.get_area() > 0.0:
		gap = maxf(gap * 0.5, sqrt(bounds.get_area() / ids.size()))
	if gap <= 0.00001:
		gap = 1.0
	var positions := fixed.duplicate()
	var links := {}
	for id in ids:
		links[id] = []
	for id in ids:
		var well := wells[id] as GravityWellDef
		for other in well.connected_wells:
			if other != id and links.has(other) and not links[id].has(other):
				# 仅布局把单向航道视作相邻，不修改实际通行方向。
				links[id].append(other)
				links[other].append(id)

	if fixed.is_empty():
		positions = _seed_components(ids, links)

	# 没有固定邻居时使用确定性的螺旋起点，孤立的井也有独立位置。
	for i in movable.size():
		var id := movable[i]
		if positions.has(id):
			continue
		var center := Vector2.ZERO
		var count := 0
		for other in links[id]:
			if positions.has(other):
				center += positions[other]
				count += 1
		var direction := Vector2.from_angle(i * 2.39996323)
		if count > 0:
			positions[id] = center / count + direction * gap
		else:
			positions[id] = bounds.get_center() + direction * gap * sqrt(i + 1.0)

	# 有多个锚点时先让边界位置传到内部，避免初始随机偏移把相邻航线拉成交叉。
	if fixed.size() >= 3:
		for iteration in 24:
			for id in movable:
				if links[id].is_empty():
					continue
				var center := Vector2.ZERO
				for other in links[id]:
					center += positions[other]
				positions[id] = center / links[id].size()

	# 相连节点互相牵引，邻近节点排斥。最后几轮只分离重叠点。
	for step in 64:
		var cells := {}
		for id in ids:
			var cell := Vector2i((positions[id] / gap).floor())
			if not cells.has(cell):
				cells[cell] = []
			cells[cell].append(id)
		var next := positions.duplicate()
		for id in movable:
			var point: Vector2 = positions[id]
			var shift := Vector2.ZERO
			if step < 40 and not links[id].is_empty():
				for other in links[id]:
					shift += positions[other] - point
				shift *= 0.42 / links[id].size()
			var cell := Vector2i((point / gap).floor())
			for y in range(cell.y - 1, cell.y + 2):
				for x in range(cell.x - 1, cell.x + 2):
					for other in cells.get(Vector2i(x, y), []):
						if other == id:
							continue
						var delta: Vector2 = point - positions[other]
						var distance := delta.length()
						if distance < gap:
							var away := delta / distance if distance > 0.0 else (Vector2.RIGHT if id < other else Vector2.LEFT)
							shift += away * (gap - distance) * 0.45
			next[id] = point + shift.limit_length(gap * (0.22 if step >= 40 else 0.4))
		positions = next
	return positions


# 仅用于布局的无向距离。按广度优先顺序插入，末项即最远节点之一。
static func _distances(links: Dictionary, start: StringName) -> Dictionary:
	var queue: Array[StringName] = [start]
	var distances := {start: 0}
	var head := 0
	while head < queue.size():
		var id := queue[head]
		head += 1
		for other in links[id]:
			if not distances.has(other):
				distances[other] = distances[id] + 1
				queue.append(other)
	return distances


# 以相距较远的两点为横轴，扣除横向距离后再寻找纵轴。断开的航网分开摆放。
static func _seed_components(ids: Array, links: Dictionary) -> Dictionary:
	var result := {}
	var left := 0.0
	var top := 0.0
	var row_height := 0.0
	var row_limit := sqrt(ids.size()) * 2.0
	for start in ids:
		if result.has(start):
			continue
		var a: StringName = _distances(links, start).keys().back()
		var from_a := _distances(links, a)
		var b: StringName = from_a.keys().back()
		var from_b := _distances(links, b)
		var axis := {}
		for id in from_a:
			axis[id] = (from_a[id] - from_b[id] + from_a[b]) * 0.5
		var c := _transverse(from_a, axis, a)
		var from_c := _distances(links, c)
		var d := _transverse(from_c, axis, c)
		var from_d := _distances(links, d)
		if left > 0 and left + from_a[b] > row_limit:
			left = 0.0
			top += row_height + 3.0
			row_height = 0.0
		var i := 0
		var height := 0.0
		for id in from_a:
			var y: float = from_c[id] - from_d[id] - absf(axis[id] - axis[c]) + absf(axis[id] - axis[d])
			# 同跳数节点的小偏移打破对称，避免所有节点落在一条线上。
			result[id] = Vector2(left + axis[id], top + y * 0.5) + Vector2.from_angle(i * 2.39996323) * 0.25
			height = maxf(height, absf(y))
			i += 1
		row_height = maxf(row_height, height)
		left += from_a[b] + 3.0
	return result


static func _transverse(distances: Dictionary, axis: Dictionary, origin: StringName) -> StringName:
	var best := origin
	var maximum := 0.0
	for id in distances:
		var score: float = distances[id] - absf(axis[id] - axis[origin])
		if score > maximum:
			maximum = score
			best = id
	return best
