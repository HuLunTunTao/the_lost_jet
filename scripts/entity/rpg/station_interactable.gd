class_name StationInteractable
extends Area2D

## 2D 俯视角空间站内的通用交互点（NPC、停机坪飞船、交易柜台、资讯大屏）。

enum Kind {
	SHIP_PAD,
	NPC,
	TRADE_DESK,
	NEWS_BOARD,
}

const GIRL_SHEET: Texture2D = preload("res://resource/sprite/rpg/station_girl_sheet.png")
const UI_FONT: Font = preload("res://resource/font/fusion-pixel-10px-monospaced-zh_hans.ttf")

## 交互点唯一标识。
@export var interact_id: StringName = &""
## 头顶显示名称。
@export var display_name: String = ""
## 底部提示栏的动词说明。
@export var action_prompt: String = "对话"
## 交互点类型。
@export var kind: Kind = Kind.NPC
## 角色或终端主题高亮色。
@export var accent_color: Color = Color(0.38, 0.88, 1.0, 1.0)
## NPC 朝向行（0=下、1=右、2=上、3=左）。
@export var facing_row: int = 0
## 角色或贴图轻微调色，方便共用行走图时快速区分 NPC。
@export var sprite_tint: Color = Color.WHITE
## 交互触发半径（像素）。
@export var interact_radius: float = 78.0

var is_highlighted: bool = false:
	set(value):
		if is_highlighted == value:
			return
		is_highlighted = value
		queue_redraw()

var _sprite: Sprite2D
var _ship_sprite: AnimatedSprite2D
var _name_label: Label


func _ready() -> void:
	collision_layer = 8
	collision_mask = 0
	monitoring = false
	monitorable = true
	_ensure_collision()
	_build_visual()
	queue_redraw()


func set_ship_preview(frames_path: String, is_cruiser: bool = false) -> void:
	if _ship_sprite == null:
		return
	var frames := load(frames_path) as SpriteFrames
	if frames != null:
		_ship_sprite.sprite_frames = frames
		if frames.has_animation(&"jet0"):
			_ship_sprite.animation = &"jet0"
		_ship_sprite.frame = 0
	_ship_sprite.scale = Vector2(1.15, 1.15) if is_cruiser else Vector2(1.65, 1.65)


func _ensure_collision() -> void:
	var shape_node := get_node_or_null("CollisionShape2D") as CollisionShape2D
	if shape_node == null:
		shape_node = CollisionShape2D.new()
		shape_node.name = "CollisionShape2D"
		var circle := CircleShape2D.new()
		circle.radius = interact_radius
		shape_node.shape = circle
		add_child(shape_node)


func _build_visual() -> void:
	if kind == Kind.NPC:
		_sprite = Sprite2D.new()
		_sprite.name = "NpcSprite"
		_sprite.texture = GIRL_SHEET
		_sprite.hframes = 4
		_sprite.vframes = 4
		_sprite.frame_coords = Vector2i(0, clampi(facing_row, 0, 3))
		_sprite.scale = Vector2(1.55, 1.55)
		_sprite.modulate = sprite_tint
		add_child(_sprite)
	elif kind == Kind.SHIP_PAD:
		_ship_sprite = AnimatedSprite2D.new()
		_ship_sprite.name = "ParkedShipSprite"
		_ship_sprite.rotation = 0.0
		add_child(_ship_sprite)

	_name_label = Label.new()
	_name_label.name = "NameLabel"
	_name_label.text = display_name
	_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var label_y := -88.0 if kind == Kind.SHIP_PAD else -58.0
	_name_label.position = Vector2(-110.0, label_y)
	_name_label.size = Vector2(220.0, 26.0)
	_name_label.add_theme_font_override("font", UI_FONT)
	_name_label.add_theme_font_size_override("font_size", 18)
	_name_label.add_theme_color_override("font_color", accent_color)
	add_child(_name_label)


func _draw() -> void:
	match kind:
		Kind.SHIP_PAD:
			var pad_rect := Rect2(Vector2(-105.0, -78.0), Vector2(210.0, 156.0))
			draw_rect(pad_rect, Color(0.08, 0.13, 0.22, 0.9), true)
			draw_rect(pad_rect, accent_color if is_highlighted else Color(0.32, 0.65, 0.85, 0.7), false, 4.0 if is_highlighted else 2.0)
			draw_arc(Vector2.ZERO, 66.0, 0.0, TAU, 48, Color(0.95, 0.72, 0.22, 0.55), 2.0, true)
		Kind.NPC:
			var foot := Color(0.0, 0.0, 0.0, 0.35)
			draw_circle(Vector2(0.0, 28.0), 18.0, foot)
			if is_highlighted:
				draw_arc(Vector2(0.0, 26.0), 30.0, 0.0, TAU, 36, accent_color, 3.0, true)
		Kind.TRADE_DESK:
			var desk := Rect2(Vector2(-68.0, -30.0), Vector2(136.0, 60.0))
			draw_rect(desk, Color(0.09, 0.16, 0.24, 0.95), true)
			draw_rect(desk, accent_color if is_highlighted else Color(0.35, 0.75, 0.92, 0.75), false, 3.5 if is_highlighted else 2.0)
			draw_rect(Rect2(Vector2(-48.0, -16.0), Vector2(96.0, 14.0)), Color(0.2, 0.82, 0.7, 0.55), true)
		Kind.NEWS_BOARD:
			var screen := Rect2(Vector2(-74.0, -34.0), Vector2(148.0, 68.0))
			draw_rect(screen, Color(0.06, 0.1, 0.18, 0.96), true)
			draw_rect(screen, accent_color if is_highlighted else Color(0.85, 0.55, 1.0, 0.75), false, 3.5 if is_highlighted else 2.0)
			draw_line(Vector2(-56.0, -12.0), Vector2(56.0, -12.0), Color(0.4, 0.92, 1.0, 0.8), 3.0)
			draw_line(Vector2(-56.0, 4.0), Vector2(36.0, 4.0), Color(1.0, 0.8, 0.35, 0.8), 3.0)
			draw_line(Vector2(-56.0, 18.0), Vector2(48.0, 18.0), Color(0.6, 0.95, 0.65, 0.7), 2.0)
