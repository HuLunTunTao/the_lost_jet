class_name WellVisualConfig
extends Resource

## 首选图标主体 ID。
@export var icon_target_id: StringName
## 首选预览主体 ID。
@export var preview_focus_id: StringName
## 主体 ID → Vector3（归一化中心 x、y、相对短边直径）。
@export var composition: Dictionary = {}
## 透明自绘图标的惰性路径。
@export_file("*.png", "*.webp", "*.svg") var custom_icon_path: String:
	set(value):
		custom_icon_path = value
		custom_icon = null
## 自绘全景图的惰性路径。
@export_file("*.png", "*.webp", "*.svg") var custom_portrait_path: String:
	set(value):
		custom_portrait_path = value
		custom_portrait = null

var custom_icon: Texture2D:
	get:
		if not custom_icon and not custom_icon_path.is_empty():
			custom_icon = load(custom_icon_path) as Texture2D
		return custom_icon
var custom_portrait: Texture2D:
	get:
		if not custom_portrait and not custom_portrait_path.is_empty():
			custom_portrait = load(custom_portrait_path) as Texture2D
		return custom_portrait
