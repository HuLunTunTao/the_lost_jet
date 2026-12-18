class_name GovernmentState
extends RefCounted

var profile: WellFactionDef
var leader: StringName
## 政府级负责人薪水的支出辖区。
var capital: StringName
var default_service := 1
## 角色 -> {holder, source, payer, salary}；空缺时 holder 为空。
var offices: Dictionary = {}

func _init(data: WellFactionDef, person: StringName) -> void:
	profile = data
	leader = person
	for role: StringName in [&"military",&"economy",&"administration"]:
		offices[role] = {"holder":"", "source":&"", "payer":&"", "salary":0}
