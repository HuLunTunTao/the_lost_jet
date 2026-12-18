class_name OrganizationAccess
extends RefCounted

## 每次打开页面或执行授权操作时重算。经理身份、军职和恰好半数股份不传递表决权。
var principals := {&"player": true}
var sources := {}

func _init(s: UniverseState) -> void:
	for id in s.governance.governments:
		if s.governance.governments[id].leader == &"player":
			principals[id] = true
	# 分层扩展，只记录取得控制时已成立的路径，避免交叉持股自证控制。
	while true:
		var added := {}
		for id in s.equity.companies:
			if principals.has(id):
				continue
			var votes := 0.0
			var incoming := {}
			for holder in s.equity.owners.get(id, {}):
				var units := float(s.equity.owners[id][holder])
				if principals.has(holder) and units > 0.0:
					incoming[holder] = units
					votes += units
			if votes > EquityGraph.TOTAL / 2.0:
				sources[id] = incoming
				added[id] = true
		if added.is_empty():
			break
		principals.merge(added)

func controls(id: StringName) -> bool:
	return principals.has(id)

func commands(unit: MilitaryOrganization) -> bool:
	return unit.commander == &"player" or controls(unit.superior)

## 股权图原本只能追踪单一大股东的静态控制链；联合表决要回到实时表决权。
static func controller_name(s: UniverseState, id: StringName) -> String:
	if OrganizationAccess.new(s).controls(id):
		var direct := float(s.equity.owners.get(id,{}).get("player",0.0))
		var player_name := s.equity.title(&"player")
		return player_name if direct > EquityGraph.TOTAL * 0.5 else player_name + "（表决控制）"
	return s.equity.controller(id)

static func key(s: UniverseState, id: StringName) -> String:
	if s.governance.governments.has(id):
		return KnowledgeRef.key("faction", id)
	if s.equity.companies.has(id) and s.equity.visible(id):
		return KnowledgeRef.key("company", id)
	if s.military.has(id):
		return KnowledgeRef.key("military", id)
	return ""

static func supports(s: UniverseState, subject: String) -> bool:
	var parts := KnowledgeRef.parse(subject)
	return parts.size() == 2 and key(s, parts[1]) == subject

static func title(s: UniverseState, id: StringName) -> String:
	if id.is_empty():
		return "空缺"
	if s.governance.governments.has(id):
		return s.governance.governments[id].profile.display_name
	if s.military.has(id):
		return s.military[id].title
	if s.people.has(id):
		return s.people[id].title
	return s.equity.title(id)
