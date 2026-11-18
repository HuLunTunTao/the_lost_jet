extends SceneTree

## Headless：燃料/弹药战斗中也回，但持续消耗时净变化为负。


const _Assert := preload("res://scripts/test/check_assert.gd")

func _initialize() -> void:
	var failures: PackedStringArray = []
	failures.append_array(_check_fuel_tick())
	failures.append_array(_check_ammo_tick())
	failures.append_array(_check_loadout_slower_than_spend())
	if failures.is_empty():
		print("resource_regen_check: OK")
		quit(0)
	else:
		for line in failures:
			push_error("resource_regen_check: " + line)
		quit(1)


func _check_fuel_tick() -> PackedStringArray:
	var failures: PackedStringArray = []
	var scene := load("res://scene/entity/ship/ship.tscn") as PackedScene
	var ship := scene.instantiate() as Ship
	root.add_child(ship)
	if not ("fuel_regen_rate" in ship):
		failures.append("Ship missing fuel_regen_rate")
		ship.queue_free()
		return failures
	ship.fuel_regen_rate = 0.4
	ship.fuel_usage_rate = 2.0
	ship.fuel_amount_max = 100.0
	ship.fuel_amount = 50.0
	ship.is_thrusting = false
	ship._tick_fuel(1.0)
	_Assert.keep(not (absf(ship.fuel_amount - 50.4) > 0.001), "idle fuel should regen to 50.4, got %s" % ship.fuel_amount, failures)
	ship.fuel_amount = 50.0
	ship.is_thrusting = true
	ship._tick_fuel(1.0)
	_Assert.keep(not (absf(ship.fuel_amount - 48.4) > 0.001), "thrust fuel should net 50+0.4-2=48.4, got %s" % ship.fuel_amount, failures)
	ship.fuel_amount = 99.8
	ship.is_thrusting = false
	ship._tick_fuel(1.0)
	if ship.fuel_amount > ship.fuel_amount_max + 0.001:
		failures.append("fuel exceeded max: %s" % ship.fuel_amount)
	elif absf(ship.fuel_amount - 100.0) > 0.001:
		failures.append("fuel should clamp at max, got %s" % ship.fuel_amount)
	ship.fuel_regen_rate = 0.0
	ship.fuel_amount = 40.0
	ship._tick_fuel(1.0)
	_Assert.keep(not (absf(ship.fuel_amount - 40.0) > 0.001), "zero fuel regen should stay 40, got %s" % ship.fuel_amount, failures)
	ship.queue_free()
	return failures


func _check_ammo_tick() -> PackedStringArray:
	var failures: PackedStringArray = []
	var weapon := ProjectileWeapon.new()
	if not ("ammo_regen_per_sec" in weapon):
		failures.append("Weapon missing ammo_regen_per_sec")
		weapon.free()
		return failures
	weapon.max_ammo = 40
	weapon.ammo = 20
	weapon.ammo_regen_per_sec = 1.0
	weapon._process(1.0)
	_Assert.keep(not (weapon.ammo != 21), "ammo 20 + 1.0*1.0 should become 21, got %s" % weapon.ammo, failures)
	weapon.ammo = 39
	weapon.ammo_regen_per_sec = 2.0
	weapon._process(2.0)
	_Assert.keep(not (weapon.ammo != 40), "ammo should clamp at max 40, got %s" % weapon.ammo, failures)
	weapon.ammo = 10
	weapon.ammo_regen_per_sec = 0.0
	weapon._process(3.0)
	_Assert.keep(not (weapon.ammo != 10), "zero ammo regen should stay 10, got %s" % weapon.ammo, failures)
	weapon.free()
	return failures


func _check_loadout_slower_than_spend() -> PackedStringArray:
	var failures: PackedStringArray = []
	var made := ShipLoadout.make_default()
	if not ("fuel_regen_rate" in made):
		failures.append("ShipLoadout missing fuel_regen_rate")
		return failures
	if made.weapons.is_empty() or not ("ammo_regen_per_sec" in made.weapons[0]):
		failures.append("WeaponLoadout missing ammo_regen_per_sec")
		return failures
	if made.fuel_regen_rate <= 0.0:
		failures.append("make_default fuel_regen_rate should be > 0")
	elif made.fuel_regen_rate >= made.fuel_usage_rate:
		failures.append("fuel regen %s should be slower than usage %s" % [
			made.fuel_regen_rate, made.fuel_usage_rate
		])
	for i in made.weapons.size():
		var def: WeaponLoadout = made.weapons[i]
		if def.ammo_regen_per_sec <= 0.0:
			failures.append("weapon %d regen should be > 0" % i)
			continue
		var spend := float(def.ammo_cost) / maxf(def.cooldown, 0.001)
		if def.ammo_regen_per_sec >= spend:
			failures.append("weapon %d regen %s should be slower than spend %s" % [
				i, def.ammo_regen_per_sec, spend
			])
	var weapon := Weapon.new()
	var q: WeaponLoadout = made.weapons[0]
	weapon.configure_from_loadout(q)
	_Assert.keep(not (absf(weapon.ammo_regen_per_sec - q.ammo_regen_per_sec) > 0.001), "configure_from_loadout dropped ammo_regen_per_sec", failures)
	weapon.free()
	return failures
