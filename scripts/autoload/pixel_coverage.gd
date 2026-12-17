extends Node

## 伪像素采样。最近邻在非整数缩放下会闪，这里把同一张面积覆盖着色器挂到还没有材质的精灵上。
## 不在编辑器里挂，避免把运行时材质写进场景。已有材质和线性过滤保持原样。

const SHADER: Shader = preload("res://resource/shader/fx/pixel_coverage.gdshader")

var _material: ShaderMaterial
var _flush_queued := false
var _pending: Array[CanvasItem] = []


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	_material = ShaderMaterial.new()
	_material.shader = SHADER
	get_tree().node_added.connect(_on_node_added)
	_scan(get_tree().root)


func ensure(node: CanvasItem) -> void:
	if Engine.is_editor_hint() or _material == null or node == null or not is_instance_valid(node):
		return
	if not _is_target(node):
		return
	# 传送门、换色、表面着色器都自己带材质，不能盖掉。
	if node.material != null:
		return
	node.material = _material


func _on_node_added(node: Node) -> void:
	var item := node as CanvasItem
	if item == null or not _is_target(item):
		return
	# _ready 可能先装上真正的材质，再决定要不要覆盖采样。
	_pending.append(item)
	if _flush_queued:
		return
	_flush_queued = true
	_flush.call_deferred()


func _flush() -> void:
	_flush_queued = false
	var batch := _pending
	_pending = []
	for item in batch:
		if is_instance_valid(item):
			ensure(item)


func _scan(node: Node) -> void:
	var item := node as CanvasItem
	if item != null and _is_target(item):
		ensure(item)
	for child in node.get_children():
		_scan(child)


func _is_target(node: CanvasItem) -> bool:
	if not (node is Sprite2D or node is AnimatedSprite2D):
		return false
	return not _uses_linear_filter(node)


func _uses_linear_filter(item: CanvasItem) -> bool:
	var current: Node = item
	while current is CanvasItem:
		var canvas := current as CanvasItem
		match canvas.texture_filter:
			CanvasItem.TEXTURE_FILTER_LINEAR, CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS, CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC:
				return true
			CanvasItem.TEXTURE_FILTER_PARENT_NODE:
				current = canvas.get_parent()
			_:
				return false
	return false
