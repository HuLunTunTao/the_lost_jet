class_name EnemyIndicator
extends Node2D

## 玩家周围的敌人方位：环 + 箭头。
## 环强度由最近敌人距离在 [distance_a, distance_b] 之间插值；
## 受击时再叠一层更高的闪白，和“附近有敌人”的警戒区分开。

const RING_SHADER := preload("res://resource/shader/fx/hit_flash_ring.gdshader")
const RING_MATERIAL := preload("res://resource/shader/fx/hit_flash_ring_material.tres")
const ARROW_TEXTURE := preload("res://resource/icon/enemy_arrow.png")
const _SHIP_GROUP := &"plane"

@export var nearby_range: float = 2000.0
## 远端起报距离：敌人大于此距离时环完全透明。
@export var distance_a: float = 1200.0
## 近端满报距离：敌人小于此距离时环达到警戒最大强度。
@export var distance_b: float = 320.0
@export var max_arrows: int = 8
@export var ring_radius: float = 275.75
@export var arrow_radius: float = 296.0
@export var arrow_height_px: float = 38.5
@export var arrow_modulate: Color = Color(0.92, 0.18, 0.16, 0.61)
@export var flash_duration: float = 0.14
## 受击时的环强度，应高于警戒最大值。
@export var hit_intensity: float = 1.0
@export var hidden_when_idle: bool = true

var _owner_ship: Ship
var _ring: Sprite2D
var _arrows: Array[Sprite2D] = []
var _flash_tween: Tween
var _ring_material: ShaderMaterial
var _base_proximity_intensity: float = 0.7
var _proximity_intensity: float = 0.0
var _flashing: bool = false


func _ready() -> void:
	_build_ring()
	_build_arrows()
	_apply_idle_look()
	set_process(false)


func bind_ship(ship: Ship) -> void:
	if _owner_ship != null and _owner_ship.took_hit.is_connected(_on_owner_took_hit):
		_owner_ship.took_hit.disconnect(_on_owner_took_hit)
	_owner_ship = ship
	if _owner_ship != null:
		_owner_ship.took_hit.connect(_on_owner_took_hit)
	set_process(_owner_ship != null)


func _process(_delta: float) -> void:
	if _owner_ship == null or not is_instance_valid(_owner_ship):
		_apply_idle_look()
		return
	_sync_screen_position()
	_update_from_enemies()


func _build_ring() -> void:
	_ring = Sprite2D.new()
	_ring.name = "Ring"
	_ring.centered = true
	_ring.texture = _make_white_square()
	_ring_material = RING_MATERIAL.duplicate() as ShaderMaterial
	if _ring_material == null:
		_ring_material = ShaderMaterial.new()
		_ring_material.shader = RING_SHADER
	_ring.material = _ring_material
	var raw_intensity: Variant = _ring_material.get_shader_parameter("intensity")
	if raw_intensity != null:
		_base_proximity_intensity = float(raw_intensity)
	add_child(_ring)
	_layout_ring()


func _layout_ring() -> void:
	if _ring == null:
		return
	var tex_size := _ring.texture.get_size()
	_ring.scale = Vector2.ONE * ((ring_radius * 2.0) / tex_size.x)


func _build_arrows() -> void:
	for i in max_arrows:
		var arrow := Sprite2D.new()
		arrow.name = "Arrow_%d" % i
		arrow.texture = ARROW_TEXTURE
		arrow.centered = true
		arrow.visible = false
		_layout_arrow(arrow)
		add_child(arrow)
		_arrows.append(arrow)


func _layout_arrow(arrow: Sprite2D) -> void:
	var tex_h := float(ARROW_TEXTURE.get_height())
	arrow.scale = Vector2.ONE * (arrow_height_px / tex_h)
	arrow.modulate = arrow_modulate


func _make_white_square() -> ImageTexture:
	var image := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	image.fill(Color.WHITE)
	return ImageTexture.create_from_image(image)


func _update_from_enemies() -> void:
	var origin := _owner_ship.global_position
	var enemies := _collect_nearby_enemies(origin, nearby_range)
	if enemies.is_empty():
		_proximity_intensity = 0.0
		if not _flashing:
			_apply_idle_look()
		return

	var nearest_dist := float(enemies[0].distance)
	_proximity_intensity = _base_proximity_intensity * _alert_factor(nearest_dist)
	if not _flashing:
		_set_ring_intensity(_proximity_intensity)
	visible = true

	var show_count := mini(enemies.size(), _arrows.size())
	for i in _arrows.size():
		var arrow := _arrows[i]
		if i >= show_count:
			arrow.visible = false
			continue
		arrow.visible = true
		_place_arrow(arrow, enemies[i].offset)


func _sync_screen_position() -> void:
	var viewport := _owner_ship.get_viewport()
	if viewport == null:
		return
	global_position = viewport.get_canvas_transform() * _owner_ship.global_position


func _alert_factor(nearest_dist: float) -> float:
	var near_max := minf(distance_a, distance_b)
	var far_hide := maxf(distance_a, distance_b)
	if far_hide <= near_max:
		return 1.0 if nearest_dist <= near_max else 0.0
	if nearest_dist >= far_hide:
		return 0.0
	if nearest_dist <= near_max:
		return 1.0
	var t := clampf((far_hide - nearest_dist) / (far_hide - near_max), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


func _collect_nearby_enemies(origin: Vector2, scan_range: float) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for node in get_tree().get_nodes_in_group(_SHIP_GROUP):
		if node == _owner_ship or not is_instance_valid(node) or not (node is Ship):
			continue
		var other := node as Ship
		if other.is_dead or other.team_id == _owner_ship.team_id:
			continue
		var offset := other.global_position - origin
		var distance := offset.length()
		if distance > scan_range or distance < 0.001:
			continue
		result.append({
			"offset": offset,
			"distance": distance,
		})
	result.sort_custom(func(left: Dictionary, right: Dictionary) -> bool:
		return left.distance < right.distance
	)
	return result


func _place_arrow(arrow: Sprite2D, offset: Vector2) -> void:
	var angle := offset.angle()
	arrow.position = Vector2.from_angle(angle) * arrow_radius
	arrow.rotation = angle + PI * 0.5


func _on_owner_took_hit() -> void:
	if _flash_tween != null:
		_flash_tween.kill()
	_flashing = true
	visible = true
	_ring.visible = true
	_flash_tween = create_tween()
	_flash_tween.tween_method(_set_ring_intensity, hit_intensity, _proximity_intensity, flash_duration)
	_flash_tween.finished.connect(_on_flash_finished, CONNECT_ONE_SHOT)


func _on_flash_finished() -> void:
	_flashing = false
	_set_ring_intensity(_proximity_intensity)
	if hidden_when_idle and _proximity_intensity <= 0.001:
		_hide_arrows()
		visible = false


func _set_ring_intensity(value: float) -> void:
	if _ring_material == null:
		return
	visible = true
	_ring.visible = value > 0.001
	_ring_material.set_shader_parameter("intensity", value)


func _apply_idle_look() -> void:
	if _flashing:
		return
	_proximity_intensity = 0.0
	_set_ring_intensity(0.0)
	_hide_arrows()
	if hidden_when_idle:
		visible = false


func _hide_arrows() -> void:
	for arrow in _arrows:
		arrow.visible = false
