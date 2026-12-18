class_name JumpGate
extends Area2D

## 重力井外缘跃迁门：玩家飞入触发半径后可按 [F] 打开星图跳转相邻重力井。

@export_group("世界身份")
## 仅在可玩重力井中设定的实例 ID；模板留空。
@export var entity_id: StringName
## 玩家看到的正式名称。
@export var display_name: String
@export_group("知识库")
## 实例独享的可选文案。
@export var codex_notes: KnowledgeNotes

@export_group("门与外观")
## 跃迁门触发半径（像素）。
@export var gate_radius: float = 155.0
## 门环主色调。
@export var ring_color: Color = Color(1.0, 0.74, 0.24, 0.92)

signal ship_entered_gate(ship: Ship)
signal ship_exited_gate(ship: Ship)

var _pulse_time: float = 0.0
var _label: Label


func _ready() -> void:
	collision_layer = 0
	collision_mask = 2
	monitoring = true
	monitorable = false
	var shape_node := get_node_or_null("CollisionShape2D") as CollisionShape2D
	if shape_node == null:
		shape_node = CollisionShape2D.new()
		shape_node.name = "CollisionShape2D"
		var circle := CircleShape2D.new()
		circle.radius = gate_radius
		shape_node.shape = circle
		add_child(shape_node)
	elif shape_node.shape is CircleShape2D:
		shape_node.shape = shape_node.shape.duplicate()
		(shape_node.shape as CircleShape2D).radius = gate_radius
	_label = get_node_or_null("GateLabel") as Label
	if _label == null:
		_label = Label.new()
		_label.name = "GateLabel"
		_label.text = display_name if not display_name.is_empty() else "星图跃迁门"
		_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		# 标签避开门环顶部的机械天线，交互半径仍只覆盖中心通道。
		var frame := get_node_or_null("Frame") as Sprite2D
		var top := frame.get_rect().position.y * frame.scale.y if frame else -gate_radius
		_label.position = Vector2(-90.0, top - 36.0)
		_label.size = Vector2(180.0, 28.0)
		_label.add_theme_color_override("font_color", ring_color)
		var font := load("res://resource/font/fusion-pixel-12px-monospaced-zh_hans.ttf") as Font
		if font != null:
			_label.add_theme_font_override("font", font)
		_label.add_theme_font_size_override("font_size", 20)
		add_child(_label)
	if not body_entered.is_connected(_on_body_entered):
		body_entered.connect(_on_body_entered)
	if not body_exited.is_connected(_on_body_exited):
		body_exited.connect(_on_body_exited)
	queue_redraw()


func _process(delta: float) -> void:
	_pulse_time += delta
	queue_redraw()


func _draw() -> void:
	var pulse := 0.5 + 0.5 * sin(_pulse_time * 3.0)
	var outer := ring_color
	outer.a = 0.45 + 0.35 * pulse
	var inner := Color(0.35, 0.85, 1.0, 0.25 + 0.25 * pulse)
	draw_circle(Vector2.ZERO, gate_radius * 0.52, Color(0.18, 0.45, 0.85, 0.14 + 0.08 * pulse))
	draw_arc(Vector2.ZERO, gate_radius, 0.0, TAU, 64, outer, 4.0, true)
	draw_arc(Vector2.ZERO, gate_radius * 0.72, _pulse_time * 0.8, _pulse_time * 0.8 + PI * 1.4, 48, inner, 3.0, true)
	for i in 4:
		var ang := _pulse_time * 0.45 + float(i) * PI * 0.5
		var p0 := Vector2.from_angle(ang) * (gate_radius - 16.0)
		var p1 := Vector2.from_angle(ang) * (gate_radius + 14.0)
		draw_line(p0, p1, ring_color, 4.0, true)


func _on_body_entered(body: Node2D) -> void:
	if body is Ship:
		ship_entered_gate.emit(body as Ship)


func _on_body_exited(body: Node2D) -> void:
	if body is Ship:
		ship_exited_gate.emit(body as Ship)
