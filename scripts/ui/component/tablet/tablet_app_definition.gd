class_name TabletAppDefinition
extends Resource

## 稳定的应用标识，用于桌面排序与恢复。
@export var id: StringName
## 桌面和任务视图中的短名称。
@export var title: String
## 左侧启动栏和桌面共用的图标。
@export var icon: Texture2D
## 首次打开时加载的应用根场景。
@export var scene: PackedScene
## 仅在连接对应设施时可用，不能固定。
@export var service: bool
## 固定在 Dock 顶部，不进桌面，也不能被移走。
@export var anchored: bool
