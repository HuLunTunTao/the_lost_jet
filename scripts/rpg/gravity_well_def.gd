class_name GravityWellDef
extends Resource

## 重力井唯一标识。
@export var well_id: StringName = &""
## 重力井展示名称。
@export var display_name: String = ""
## 重力井副标题/产业定位。
@export var subtitle: String = ""
## 勾选后根据航道自动布局，未勾选的井作为固定锚点。
@export var auto_layout: bool = false
## 星图和重力井预览共用的透明行星静帧。两种图标都留空时显示普通节点。
@export var map_planet: Texture2D
## 星图自定义图标，优先于行星静帧，可指定空间站等透明贴图。
@export var map_icon: Texture2D
## 右上角独立插画，留空时用行星、空间站和星空合成预览。
@export var map_portrait: Texture2D
## 手工布局坐标，同一星图使用相同的坐标单位。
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
## 区域星云参数，默认关闭。
@export var nebula: NebulaSettings = NebulaSettings.new()
## 行星相对于视差层的偏移和直径。
@export var planet_offset: Vector2 = Vector2(-1050.0, 760.0)
## 背景行星直径（像素）。
@export var planet_diameter: float = 2600.0
## 行星深色地表。
@export var planet_abyss: Color = Color(0.02, 0.05, 0.16)
## 行星主体色。
@export var planet_ocean: Color = Color(0.07, 0.22, 0.48)
## 行星过渡色。
@export var planet_coast: Color = Color(0.14, 0.48, 0.42)
## 行星地表色。
@export var planet_land: Color = Color(0.25, 0.52, 0.22)
## 行星高地色。
@export var planet_highland: Color = Color(0.55, 0.50, 0.32)
## 行星大气光晕。
@export var planet_atmosphere: Color = Color(0.35, 0.55, 0.95, 0.85)
## 行星云层覆盖程度。
@export var planet_cloud_cover: float = 0.22
## 恒星视差层偏移。
@export var star_offset: Vector2 = Vector2(2600.0, -1000.0)
## 恒星在视差层中的位置。
@export var star_position: Vector2 = Vector2(-1300.0, 1020.0)
## 恒星直径（像素）。
@export var star_diameter: float = 340.0
## 恒星表面暗色。
@export var star_dark: Color = Color(1.0, 0.133, 0.0)
## 恒星表面中间色。
@export var star_mid: Color = Color(1.0, 0.467, 0.0)
## 恒星表面亮色。
@export var star_bright: Color = Color(1.0, 0.933, 0.0)
## 恒星光晕颜色。
@export var star_glow: Color = Color(1.0, 0.55, 0.12)
## 恒星日冕颜色。
@export var star_corona: Color = Color(1.0, 0.18, 0.02)
## 恒星表面对流纹理密度。
@export var star_noise_scale: float = 1.0
## 恒星表面颜色分层数。
@export var star_color_bands: float = 6.0
## 港口终端欢迎语。
@export var port_greeting: String = ""
