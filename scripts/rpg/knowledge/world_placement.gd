@tool
class_name WorldPlacement
extends Node2D

## 初始游戏参数，不是实体身份。
@export var template: Resource
## 正式标识，复制为新实体时必须更换。
@export var entity_id: StringName
## 世界里的正式名称。
@export var display_name: String:
	set(value):
		display_name = value
		queue_redraw()
@export_group("知识库文案")
## 专属文案应为独立子资源；空值生成事实页。
@export var codex_notes: KnowledgeNotes

func _draw() -> void:
	if not Engine.is_editor_hint(): return
	var color := Color("#82d8c4")
	if template is WellStarDef: color = Color("#f4ce86")
	elif template is WellStationDef: color = Color("#9bb5ed")
	draw_circle(Vector2.ZERO, 13.0, color, false, 2.0, true)
	draw_line(Vector2(-20,0), Vector2(20,0), color, 1.0)
	draw_line(Vector2(0,-20), Vector2(0,20), color, 1.0)
	draw_string(ThemeDB.fallback_font,Vector2(20,-5),display_name,HORIZONTAL_ALIGNMENT_LEFT,-1,16,color)
