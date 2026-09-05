@tool
class_name BuildingBlock
extends CollisionShape2D

## 建筑的一块白色矩形。必须作为 Building（StaticBody2D）的直接子节点，碰撞才会生效。
## 在场景里复制本节点、改 size / 位移即可拼不规则外形。

@export var size: Vector2 = Vector2(96, 72):
	set(value):
		size = value.max(Vector2(4, 4))
		_sync()


func _ready() -> void:
	_sync()


func _sync() -> void:
	var rect := get_node_or_null("ColorRect") as ColorRect
	if rect:
		rect.position = -size * 0.5
		rect.size = size
		rect.color = Color.WHITE
		rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var rect_shape := shape as RectangleShape2D
	if rect_shape == null or not rect_shape.resource_local_to_scene:
		rect_shape = RectangleShape2D.new()
		rect_shape.resource_local_to_scene = true
		shape = rect_shape
	rect_shape.size = size
	disabled = false
