class_name Combatant
extends CharacterBody2D

## 可被瞄准、开火、受击的单位。舰和建筑都挂在这一层。
## 建筑不写 velocity、不 move_and_slide，当作冻住的 CharacterBody2D。

const GROUP := &"combatant"

@export var team_id: int = 0


func _ready() -> void:
	motion_mode = MOTION_MODE_FLOATING
	add_to_group(GROUP)


func is_combat_dead() -> bool:
	return false


func combat_velocity() -> Vector2:
	return velocity


func hit(_value, _damage_type: CombatDamage.Type = CombatDamage.Type.UNTYPED) -> void:
	pass


static func live(from) -> Combatant:
	if not is_instance_valid(from) or not (from is Combatant):
		return null
	var combatant := from as Combatant
	if combatant.is_combat_dead():
		return null
	return combatant
