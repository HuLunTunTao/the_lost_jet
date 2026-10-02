extends "res://scripts/ground/combat_roster.gd"

## 兼容既有试点验收脚本；实际增量候选路径已整合到正式 CombatRoster。
func _init() -> void:
	candidate_backend = "native"
