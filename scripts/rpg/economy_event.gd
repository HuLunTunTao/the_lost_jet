class_name EconomyEvent
extends RefCounted

var kind: StringName
var company: StringName
var amount: int
var title: String
var asset: StringName

func _init(type: StringName, owner: StringName, result: int, headline: String, source: StringName = &"") -> void:
	kind = type
	company = owner
	amount = result
	title = headline
	asset = source
