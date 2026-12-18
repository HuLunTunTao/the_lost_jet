class_name MilitaryOrganization
extends RefCounted

## 空隶属表示独立组织。任职和上级控制分别记录，不授予舰队操作权限。
var id: StringName
var title: String
var superior: StringName
var office: String
var commander: StringName

func _init(key: StringName, label: String, parent: StringName, rank: String, officer: StringName = &"") -> void:
	id = key
	title = label
	superior = parent
	office = rank
	commander = officer
