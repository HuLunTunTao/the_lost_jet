class_name WellInitialConfig
extends Resource

## 编辑器中的专属知识库说明。
@export var codex_notes: KnowledgeNotes

## 重力井唯一标识。
@export var well_id: StringName = &""
## 重力井展示名称。
@export var display_name: String = ""
## 重力井副标题/产业定位。
@export var subtitle: String = ""
## 勾选后根据航道自动布局，未勾选的井作为固定锚点。
@export var auto_layout: bool = false
## 手工布局坐标，同一星图使用相同的坐标单位。
@export var map_position: Vector2 = Vector2.ZERO
## 相邻可直接跃迁的重力井标识列表。
@export var connected_wells: Array[StringName] = []
## 危险等级（0 安全、1 中危、2 高危）。
@export var danger_level: int = 0
## 井内海盗生成数量。
@export var pirate_count: int = 0
## 井内友方巡逻舰数量。
@export var patrol_count: int = 0
## 太空背景环境色调。
@export var ambient_tint: Color = Color(0.012, 0.022, 0.058, 1.0)
## 区域星云参数，默认关闭。
@export var nebula: NebulaSettings = NebulaSettings.new()
## 星图简述，不使用欢迎语代替。
@export_multiline var summary: String
## 供详细情报页面读取的说明。
@export_multiline var description: String
## 初始政治归属，留空表示归属未定。
@export var controlling_faction_id: StringName
## 主站 ID，与数组顺序无关。
@export var primary_station_id: StringName
## 图像的主体选择及作者覆盖。
@export var visual := WellVisualConfig.new()
