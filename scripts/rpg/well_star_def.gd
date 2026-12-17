class_name WellStarDef
extends Resource

## 编辑器中的专属知识库说明。
@export var codex_notes: KnowledgeNotes

## 井内稳定标识。
@export var id: StringName
## 天体名称。
@export var display_name: String
## 视差层内的实际位置。
@export var position: Vector2
## 视差层的偏移。
@export var offset: Vector2
## 天体直径。
@export var diameter := 720.0
## 恒星外观参数 dark_color。
@export var dark_color := Color(1.0, 0.133, 0.0, 1.0)
## 恒星外观参数 mid_color。
@export var mid_color := Color(1.0, 0.467, 0.0, 1.0)
## 恒星外观参数 bright_color。
@export var bright_color := Color(1.0, 0.933, 0.0, 1.0)
## 恒星外观参数 glow_color。
@export var glow_color := Color(1.0, 0.55, 0.12, 1.0)
## 恒星外观参数 corona_color。
@export var corona_color := Color(1.0, 0.18, 0.02, 1.0)
## 恒星外观参数 pixel_cells。
@export var pixel_cells := 48.0
## 恒星外观参数 noise_scale。
@export var noise_scale := 1.0
## 恒星外观参数 color_bands。
@export var color_bands := 6.0
## 恒星外观参数 animation_speed。
@export var animation_speed := 0.2


func apply_to(node: SpaceStar, frozen := false) -> void:
	node.dark_color = dark_color
	node.mid_color = mid_color
	node.bright_color = bright_color
	node.glow_color = glow_color
	node.corona_color = corona_color
	node.pixel_cells = pixel_cells
	node.noise_scale = noise_scale
	node.color_bands = color_bands
	node.animation_speed = animation_speed if not frozen else 0.0
