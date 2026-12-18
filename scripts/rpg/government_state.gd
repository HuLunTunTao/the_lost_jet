class_name GovernmentState
extends RefCounted

var profile: WellFactionDef
var executive: StringName
var default_service := 1

func _init(data: WellFactionDef, person: StringName) -> void:
	profile = data
	executive = person
