extends Node2D

## 插画预览使用父节点静帧，运行时才加载对应的分层图集。
@export_file("*.tres") var artwork_path: String
const CANVAS := Vector2(1200, 300)
const DRIFT := [88.0, 48.0, 29.0]
const METEOR_DELAY := [0.0, 3.0, 5.6]
var _art: TabletArtwork
var _frame := -1
var _time := 0.0
@onready var _panel := get_parent() as TextureRect


func _ready() -> void:
	_panel.resized.connect(_fit)
	visibility_changed.connect(_sync_visibility)
	_sync_visibility()


func select_artwork(path: String) -> void:
	if path == artwork_path:
		return
	artwork_path = path
	_art = null
	_sync_visibility()


func _sync_visibility() -> void:
	if not is_visible_in_tree() or DisplayServer.get_name() == "headless":
		set_process(false)
		return
	if not _art:
		_art = load(artwork_path) as TabletArtwork
	_panel.self_modulate.a = 0.0 if _art else 1.0
	set_process(_art != null)
	_fit()
	queue_redraw()


func _fit() -> void:
	var factor := maxf(_panel.size.x / CANVAS.x, _panel.size.y / CANVAS.y)
	if factor <= 0.0:
		return
	scale = Vector2.ONE * factor
	position = (_panel.size - CANVAS * factor) * 0.5


func _process(_delta: float) -> void:
	# 使用真实时钟，所有同源插画共用相位，后台不提交绘制。
	var tick := Time.get_ticks_msec()
	var frame := int(tick * 0.03)
	if frame != _frame:
		_frame = frame
		_time = tick * 0.001
		queue_redraw()


func _swing(seconds: float) -> float:
	return 0.5 - 0.5 * cos(PI * seconds)


func _draw() -> void:
	if not _art:
		return
	draw_rect(Rect2(Vector2.ZERO, CANVAS), Color("#080f16"))
	for layer: Dictionary in _art.layers:
		var pose := Transform2D.IDENTITY
		var opacity := 1.0
		var repeat_sky := false
		for op: Array in layer.ops:
			var index := int(op[1])
			var origin := Vector2(op[2], op[3])
			var basis := Transform2D(op[4], Vector2.ONE * float(op[5]), 0.0, origin)
			var move := Vector2.ZERO
			var angle := 0.0
			var zoom := Vector2.ONE
			var t := _time + index * 0.37
			match op[0]:
				"drift":
					repeat_sky = true
					move.x = -CANVAS.x * fposmod((_time + 35.0 + index * 2.0) / float(DRIFT[index]), 1.0)
					opacity = 0.72 + 0.28 * _swing(t / (1.4 + index * 0.3))
				"meteor":
					var phase := fposmod((_time + float(METEOR_DELAY[index])) / 8.0, 1.0)
					opacity = clampf(minf(phase / 0.05, (0.16 - phase) / 0.11), 0.0, 1.0)
					move.x = lerpf(-130, 390, phase / 0.16)
				"bob":
					var u := _swing(t / 5.1)
					move = Vector2(-50, 12).lerp(Vector2(68, -5), u)
					angle = lerpf(-5, 8, u)
				"probe":
					var u := _swing(t / 4.0)
					move = Vector2(-26, 1).lerp(Vector2(46, -7), u)
					angle = lerpf(-2, 4, u)
				"cross":
					var u := _swing(t / 6.0)
					move = Vector2(-60, 16).lerp(Vector2(85, -23), u)
					angle = lerpf(-3, 3, u)
				"debris":
					var u := _swing(t / 4.7)
					move = Vector2(-26, 8).lerp(Vector2(37, -22), u)
					angle = lerpf(-8, 17, u)
				"tilt":
					angle = lerpf(-5, 7, _swing(t / 5.0))
				"scan":
					angle = lerpf(-9, 13, _swing(t / 3.6))
				"drive":
					move.x = lerpf(-92, 116, _swing(t / 7.0))
				"roll":
					angle = lerpf(-293, 369, _swing(t / 7.0))
				"turn":
					angle = fposmod(t, 32.0) * 360.0 / 32.0
				"jets":
					zoom.x = lerpf(0.65, 1.12, _swing(t / 0.55))
				"surge":
					zoom = Vector2(0.88, 0.72).lerp(Vector2(1.1, 1.1), _swing(t / 2.2))
				"pulse":
					opacity = lerpf(0.16, 1.0, _swing(t / 1.2))
				"current":
					opacity = lerpf(0.48, 1.0, _swing(t / 1.5))
				"ripple":
					var u := fposmod((_time + index * 0.6) / 1.8, 1.0)
					zoom *= lerpf(0.65, 2.2, u)
					opacity = (1.0 - u) * 0.85
				"wave":
					var u := fposmod((_time + index * 0.6) / 2.5, 1.0)
					basis.origin = Vector2(layer.pos[0], layer.pos[1]) + Vector2(layer.region[2], layer.region[3]) * 0.5
					move = Vector2(-28, 7).lerp(Vector2(90, -16), u)
					zoom *= lerpf(0.78, 1.24, u)
					opacity = minf(u / 0.35, (1.0 - u) / 0.65)
				"dust":
					var u := fposmod(t / 1.5, 1.0)
					move = Vector2(-90, -24) * u
					opacity = minf(u / 0.3, (1.0 - u) / 0.7)
			# 图集已经含静态父变换，将局部关键帧还原到原稿画布空间。
			pose = pose * basis * Transform2D(deg_to_rad(angle), zoom, 0.0, move) * basis.affine_inverse()
		if opacity <= 0.0:
			continue
		if layer.has("ellipse"):
			_orbit(layer.ellipse, pose)
			continue
		draw_set_transform_matrix(pose)
		var r: Array = layer.region
		var source := Rect2(r[0], r[1], r[2], r[3])
		var target := Rect2(Vector2(layer.pos[0], layer.pos[1]), source.size)
		var tint := Color(1, 1, 1, opacity)
		draw_texture_rect_region(_art.atlas, target, source, tint)
		if repeat_sky:
			target.position.x += CANVAS.x
			draw_texture_rect_region(_art.atlas, target, source, tint)
	draw_set_transform_matrix(Transform2D.IDENTITY)


func _orbit(data: Array, pose: Transform2D) -> void:
	var radii := Vector2(data[0], data[1])
	var center := Vector2(data[6], data[7])
	draw_set_transform_matrix(pose * Transform2D(data[8], Vector2.ONE * float(data[9]), 0.0, center))
	var circumference := PI * (3 * (radii.x + radii.y) - sqrt((3 * radii.x + radii.y) * (radii.x + 3 * radii.y)))
	var dashes := maxi(1, roundi(circumference / 160.0))
	var start := fposmod(_time / float(data[4]), 1.0) * 2.0
	var ink := Color.from_string(data[5], Color.WHITE)
	for i in dashes:
		var angle := TAU * (i + start) / dashes
		if data[3] <= 1:
			draw_circle(radii * Vector2.from_angle(angle), float(data[2]) * 0.5, ink)
		else:
			var points := PackedVector2Array()
			for j in 9:
				points.append(radii * Vector2.from_angle(angle + TAU * float(data[3]) * j / (8.0 * circumference)))
			draw_polyline(points, ink, data[2], true)
