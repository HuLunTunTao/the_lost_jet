class_name WellStationDef
extends Resource

## 编辑器中的专属知识库说明。
@export var codex_notes: KnowledgeNotes

## 全宇宙唯一站点 ID。
@export var station_id: StringName
## 站点名称。
@export var display_name: String
## 井内坐标。
@export var position := Vector2(-360, 0)
## 实体场景；留空使用标准站。
@export_file("*.tscn") var scene_path: String
var scene: PackedScene:
	get:
		if scene == null and not scene_path.is_empty():
			scene = load(scene_path) as PackedScene
		return scene
## 不含交互组件的站点图像。
@export_file("*.png", "*.webp", "*.tres") var artwork_path := "res://resource/sprite/station/station_twin_tower.png"
var artwork: Texture2D:
	get:
		if artwork == null and not artwork_path.is_empty():
			artwork = load(artwork_path) as Texture2D
		return artwork
## 初始运营公司。
@export var company_id: StringName
## 是否开放接驳。
@export var dockable := true
## 站内可步行。
@export var walkable := false
## 接驳后显示的欢迎语。
@export var greeting: String
