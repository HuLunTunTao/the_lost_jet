extends SceneTree

## Headless：装甲按伤害类型减免；槽位按规格拒装；默认 R 是能量近战。


func _initialize() -> void:
	var failures: PackedStringArray = []
	failures.append_array(_check_mitigation())
	failures.append_array(_check_untyped_bypasses())
	failures.append_array(_check_ship_hit())
	failures.append_array(_check_slot_compat())
	failures.append_array(_check_default_tags())
	failures.append_array(_check_make_default_aligned())
	if failures.is_empty():
		print("combat_damage_check: OK")
		quit(0)
	else:
		for line in failures:
			push_error("combat_damage_check: " + line)
		quit(1)


func _check_mitigation() -> PackedStringArray:
	var failures: PackedStringArray = []
	var loadout := ShipLoadout.new()
	if CombatDamage.mitigated(90.0, CombatDamage.Type.ENERGY, loadout) != 90:
		failures.append("resist 0 should keep 90, got %s" % CombatDamage.mitigated(90.0, CombatDamage.Type.ENERGY, loadout))
	loadout.energy_resist = 0.5
	if CombatDamage.mitigated(90.0, CombatDamage.Type.ENERGY, loadout) != 45:
		failures.append("energy 90 @ 0.5 resist expected 45, got %s" % CombatDamage.mitigated(90.0, CombatDamage.Type.ENERGY, loadout))
	if CombatDamage.mitigated(90.0, CombatDamage.Type.KINETIC, loadout) != 90:
		failures.append("kinetic should ignore energy resist, got %s" % CombatDamage.mitigated(90.0, CombatDamage.Type.KINETIC, loadout))
	return failures


func _check_untyped_bypasses() -> PackedStringArray:
	var failures: PackedStringArray = []
	var loadout := ShipLoadout.new()
	loadout.kinetic_resist = 1.0
	loadout.energy_resist = 1.0
	loadout.explosive_resist = 1.0
	if CombatDamage.mitigated(5.0, CombatDamage.Type.UNTYPED, loadout) != 5:
		failures.append("UNTYPED should ignore armor, got %s" % CombatDamage.mitigated(5.0, CombatDamage.Type.UNTYPED, loadout))
	return failures


func _check_ship_hit() -> PackedStringArray:
	var failures: PackedStringArray = []
	var ship := Ship.new()
	var loadout := ShipLoadout.new()
	loadout.hp_max = 200
	loadout.energy_resist = 0.5
	ship.loadout = loadout
	ship.hp_max = 200
	ship.hp = 200
	ship.hit(90, CombatDamage.Type.ENERGY)
	if ship.hp != 155:
		failures.append("ship energy hit 90 @ 0.5 resist expected hp 155, got %s" % ship.hp)
	ship.hit(30, CombatDamage.Type.KINETIC)
	if ship.hp != 125:
		failures.append("kinetic 30 should be unmitigated, hp %s" % ship.hp)
	ship.hit(10)
	if ship.hp != 115:
		failures.append("untyped hit(10) should bypass armor, hp %s" % ship.hp)
	ship.free()
	return failures


func _check_slot_compat() -> PackedStringArray:
	var failures: PackedStringArray = []
	var fighter := WeaponSlot.new()
	fighter.accepted_sizes = [
		WeaponLoadout.Size.LIGHT,
		WeaponLoadout.Size.MEDIUM,
	]
	var cruiser := WeaponSlot.new()
	cruiser.accepted_sizes = [
		WeaponLoadout.Size.MEDIUM,
		WeaponLoadout.Size.HEAVY,
	]
	var light := WeaponLoadout.new()
	light.size = WeaponLoadout.Size.LIGHT
	var medium := WeaponLoadout.new()
	medium.size = WeaponLoadout.Size.MEDIUM
	var heavy := WeaponLoadout.new()
	heavy.size = WeaponLoadout.Size.HEAVY
	if not fighter.can_accept(light) or not fighter.can_accept(medium) or fighter.can_accept(heavy):
		failures.append("fighter slot should accept light+medium only")
	if cruiser.can_accept(light) or not cruiser.can_accept(medium) or not cruiser.can_accept(heavy):
		failures.append("cruiser slot should accept medium+heavy only")
	fighter.apply_definition(heavy)
	if fighter.weapon != null:
		failures.append("fighter slot equipped a rejected heavy weapon")
	fighter.free()
	cruiser.free()
	return failures


func _check_default_tags() -> PackedStringArray:
	var failures: PackedStringArray = []
	var loadout := load("res://resource/ship/default_ship_loadout.tres") as ShipLoadout
	if loadout == null or loadout.weapons.size() < 4:
		failures.append("default_ship_loadout missing 4 weapons")
		return failures
	var q: WeaponLoadout = loadout.weapons[0]
	var w: WeaponLoadout = loadout.weapons[1]
	var e: WeaponLoadout = loadout.weapons[2]
	var r: WeaponLoadout = loadout.weapons[3]
	if q.damage_type != CombatDamage.Type.KINETIC or q.size != WeaponLoadout.Size.LIGHT:
		failures.append("Q should be kinetic light")
	if w.damage_type != CombatDamage.Type.ENERGY or w.size != WeaponLoadout.Size.MEDIUM:
		failures.append("W should be energy medium")
	if e.damage_type != CombatDamage.Type.KINETIC or e.size != WeaponLoadout.Size.LIGHT:
		failures.append("E should be kinetic light")
	if r.kind != WeaponLoadout.Kind.MELEE:
		failures.append("R kind is %s, expected MELEE" % r.kind)
	if r.damage_type != CombatDamage.Type.ENERGY:
		failures.append("R damage_type is %s, expected ENERGY" % r.damage_type)
	if r.size != WeaponLoadout.Size.MEDIUM:
		failures.append("R size is %s, expected MEDIUM" % r.size)
	var cruiser := load("res://resource/ship/battlecruiser_loadout.tres") as ShipLoadout
	if cruiser == null or cruiser.weapons.size() < 4:
		failures.append("battlecruiser_loadout missing 4 weapons")
		return failures
	if cruiser.weapons[0].size != WeaponLoadout.Size.MEDIUM:
		failures.append("cruiser Q should be medium")
	if cruiser.weapons[1].kind != WeaponLoadout.Kind.MISSILE:
		failures.append("cruiser W kind should be MISSILE")
	if cruiser.weapons[1].damage_type != CombatDamage.Type.EXPLOSIVE:
		failures.append("cruiser W should be explosive")
	if cruiser.weapons[1].size != WeaponLoadout.Size.MEDIUM:
		failures.append("cruiser W should be medium")
	if cruiser.weapons[2].size != WeaponLoadout.Size.MEDIUM:
		failures.append("cruiser E should be medium")
	if cruiser.weapons[3].size != WeaponLoadout.Size.HEAVY:
		failures.append("cruiser R should be heavy")
	if cruiser.weapons[3].damage_type != CombatDamage.Type.KINETIC:
		failures.append("cruiser R should stay kinetic projectile")
	return failures


func _check_make_default_aligned() -> PackedStringArray:
	var failures: PackedStringArray = []
	var made := ShipLoadout.make_default()
	var tres := load("res://resource/ship/default_ship_loadout.tres") as ShipLoadout
	if made.hp_max != tres.hp_max:
		failures.append("make_default hp_max %s != tres %s" % [made.hp_max, tres.hp_max])
	if made.weapons[3].damage_type != CombatDamage.Type.ENERGY:
		failures.append("make_default R should be ENERGY")
	if made.weapons[3].kind != WeaponLoadout.Kind.MELEE:
		failures.append("make_default R kind should be MELEE")
	return failures
