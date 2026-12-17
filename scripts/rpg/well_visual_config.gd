class_name WellVisualConfig
extends Resource

## 首选图标主体 ID。
@export var icon_target_id: StringName
## 首选预览主体 ID。
@export var preview_focus_id: StringName
## 主体 ID → Vector3（归一化中心 x、y、相对短边直径）。
@export var composition: Dictionary = {}
## 透明自绘图标。
@export var custom_icon: Texture2D
## 自绘全景图。
@export var custom_portrait: Texture2D
