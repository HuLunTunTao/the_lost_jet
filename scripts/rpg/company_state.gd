class_name CompanyState
extends RefCounted

var id: StringName
var title: String
var operating_result: int = 0
var consolidated_result: float = 0.0

func _init(key: StringName, label: String) -> void:
	id = key
	title = label
