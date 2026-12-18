class_name ConvoyState
extends RefCounted

enum Phase { DOCKED, OUTBOUND, JUMPING, INBOUND, REBUILD }
const HP := 380
const LEG := 12.0
const JUMP_SECONDS := 6.0
var id: StringName
var title: String
var company: StringName
var well: StringName
var destination: StringName
var commodity: StringName
var capacity: int
var quantity := 0
var cost := 0
var phase := Phase.DOCKED
var remaining := 0.0
var trip := 0
var hp := HP
var physical := false
var targeted := false
var attacked := false
var location := Vector2.INF
var velocity := Vector2.ZERO

func airborne() -> bool:
	return phase == Phase.OUTBOUND or phase == Phase.INBOUND

func route(s: UniverseState) -> String:
	if phase == Phase.REBUILD:
		return "重建中"
	if phase == Phase.DOCKED:
		return "%s · 待装货" % s.wells[well].display_name
	var freight := "空载调度" if quantity == 0 else "%s ×%d" % [s.commodities[commodity].display_name, quantity]
	return "%s → %s · %s" % [s.wells[well].display_name if phase != Phase.INBOUND else "进港", s.wells[destination].display_name, freight]

var captain := ""
var trip_captain := ""
var origin: StringName
var fee := 0
var waiting_repair := false
var history: Array[Dictionary] = []
var status := ""
var ready_cycle := 0

## 自动扩张预留的首航目的井。开航前以实时价格、余额和市场重新校验。
var planned_destination: StringName = &""

var forecast: Dictionary = {}
