class_name WellPlanetDef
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
## 地表、大气、云层与光照。
@export var appearance := PlanetAppearance.new()
## 该主体的发布静帧，未烘焙时可作为占位。
@export_file("*.png", "*.webp") var still_path: String
@export var still: Texture2D:
	get:
		if still == null and not still_path.is_empty():
			still = load(still_path) as Texture2D
		return still
