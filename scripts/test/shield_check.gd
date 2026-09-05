extends SceneTree

## Headless：伤害先打盾；盾破后才扣 HP；停手一段时间后盾快回。


func _initialize() -> void:
	var failures: PackedStringArray = []
	failures.append_array(_check_absorb())
	failures.append_array(_check_overflow())
	failures.append_array(_check_regen())
	if failures.is_empty():
		print("shield_check: OK")
		quit(0)
	else:
		for line in failures:
			push_error("shield_check: " + line)
		quit(1)


func _check_absorb() -> PackedStringArray:
	var failures: PackedStringArray = []
	var ship := _make_ship(200, 80)
	ship.hit(30, CombatDamage.Type.KINETIC)
	if ship.hp != 200:
		failures.append("shield should eat 30, hp stayed 200, got %s" % ship.hp)
	if absf(ship.shield - 50.0) > 0.01:
		failures.append("shield 80-30 should be 50, got %s" % ship.shield)
	ship.free()
	return failures


func _check_overflow() -> PackedStringArray:
	var failures: PackedStringArray = []
	var ship := _make_ship(200, 50)
	ship.hit(80, CombatDamage.Type.KINETIC)
	if absf(ship.shield) > 0.01:
		failures.append("overflow should empty shield, got %s" % ship.shield)
	if ship.hp != 170:
		failures.append("overflow 80-50 should drop hp to 170, got %s" % ship.hp)
	ship.free()
	return failures


func _check_regen() -> PackedStringArray:
	var failures: PackedStringArray = []
	var ship := _make_ship(200, 80)
	ship.shield_regen_delay = 1.0
	ship.shield_regen_per_sec = 40.0
	ship.hit(40, CombatDamage.Type.KINETIC)
	ship._tick_shield(0.5)
	if absf(ship.shield - 40.0) > 0.01:
		failures.append("regen should wait for delay, shield %s" % ship.shield)
	ship._tick_shield(0.6)
	if ship.shield <= 40.0 + 0.01:
		failures.append("after delay shield should start regen, got %s" % ship.shield)
	if ship.shield > 80.0 + 0.01:
		failures.append("shield exceeded max: %s" % ship.shield)
	var before: float = ship.shield
	ship.hit(1, CombatDamage.Type.KINETIC)
	ship._tick_shield(0.5)
	if ship.shield > before - 1.0 + 0.01:
		failures.append("new hit should stop regen")
	ship.free()
	return failures


func _make_ship(hp_max: int, shield_max: float) -> Ship:
	var ship := Ship.new()
	ship.hp_max = hp_max
	ship.hp = hp_max
	ship.shield_max = shield_max
	ship.shield = shield_max
	return ship
