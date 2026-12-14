class_name GravityWellDef
extends Resource

## 重力井唯一标识。
@export var well_id: StringName = &""
## 重力井展示名称。
@export var display_name: String = ""
## 重力井副标题/产业定位。
@export var subtitle: String = ""
## 星图面板上的归一化或相对坐标（像素）。
@export var map_position: Vector2 = Vector2.ZERO
## 相邻可直接跃迁的重力井标识列表。
@export var connected_wells: Array[StringName] = []
## 危险等级（0 安全、1 中危、2 高危）。
@export var danger_level: int = 0
## 主空间站标识。
@export var station_id: StringName = &""
## 主空间站名称。
@export var station_name: String = ""
## 是否具备 2D 俯视角可步行空间站内部。
@export var has_walkable_interior: bool = false
## 站点所属公司标识（为 Phase 2 股权穿透与股市预留）。
@export var station_company_id: StringName = &""
## 井内海盗生成数量。
@export var pirate_count: int = 0
## 井内友方巡逻舰数量。
@export var patrol_count: int = 0
## 太空背景环境色调。
@export var ambient_tint: Color = Color(0.012, 0.022, 0.058, 1.0)
## 港口终端欢迎语。
@export var port_greeting: String = ""
