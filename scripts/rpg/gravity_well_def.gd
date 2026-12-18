class_name GravityWellDef
extends WellInitialConfig

## 此井的恒星定义。
@export var stars: Array[WellStarDef] = []
## 此井的行星定义。
@export var planets: Array[WellPlanetDef] = []
## 此井的设施定义。
@export var stations: Array[WellStationDef] = []
## 此井的唯一星门；程序化井须显式安装默认星门。
@export var gates: Array[WellGateDef] = []

## 兼容航行调用，门定义是唯一坐标来源。
var jump_gate_position: Vector2:
	get:
		var gate := main_gate()
		return gate.position if gate else Vector2.ZERO
	set(value):
		install_default_gate()
		gates[0].position = value


func main_gate() -> WellGateDef:
	return gates[0] if gates.size() == 1 else null


func install_default_gate() -> void:
	if not gates.is_empty(): return
	var gate := WellGateDef.new()
	gate.id = &"main_gate"
	gate.display_name = "星图跃迁门"
	gate.position = Vector2(1760, 0)
	gates.append(gate)


func primary() -> WellStationDef:
	for station in stations:
		if station.station_id == primary_station_id:
			return station
	return null

## 供旧主站经济、护航和剧情代码读取的只读映射。
var station_id: StringName:
	get: return primary_station_id if primary() != null else &""
var station_name: String:
	get: return primary().display_name if primary() != null else ""
var station_company_id: StringName:
	get: return primary().company_id if primary() != null else &""
var has_walkable_interior: bool:
	get: return primary() != null and primary().walkable
var port_greeting: String:
	get: return primary().greeting if primary() != null else ""
