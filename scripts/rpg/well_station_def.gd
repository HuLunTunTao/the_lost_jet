class_name WellStationDef
extends Resource

## 全宇宙唯一站点 ID。
@export var station_id: StringName
## 站点名称。
@export var display_name: String
## 井内坐标。
@export var position := Vector2(-360, 0)
## 实体场景；留空使用标准站。
@export var scene: PackedScene
## 不含交互组件的站点图像。
@export var artwork: Texture2D = preload("res://resource/sprite/station/space_station.png")
## 初始运营公司。
@export var company_id: StringName
## 是否开放接驳。
@export var dockable := true
## 站内可步行。
@export var walkable := false
## 接驳后显示的欢迎语。
@export var greeting: String
