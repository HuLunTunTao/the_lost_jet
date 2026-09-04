extends SceneTree

## Headless sanity check: W is LaserWeapon, ammo 10%/shot, Q stays ProjectileWeapon.


var _ship: Ship


func _initialize() -> void:
	var ship_scene := load("res://scene/entity/ship/ship.tscn") as PackedScene
	_ship = ship_scene.instantiate() as Ship
	root.add_child(_ship)
	process_frame.connect(_run_check, CONNECT_ONE_SHOT)


func _run_check() -> void:
	var failures: PackedStringArray = []
	var loadout := load("res://resource/ship/default_ship_loadout.tres") as ShipLoadout
	if loadout == null or loadout.weapons.size() < 4:
		failures.append("default_ship_loadout missing 4 weapons")
		_finish(failures)
		return
	var w_def: WeaponLoadout = loadout.weapons[1]
	if w_def.kind != WeaponLoadout.Kind.LASER:
		failures.append("W kind is %s, expected LASER" % w_def.kind)
	if w_def.damage_type != CombatDamage.Type.ENERGY:
		failures.append("W damage_type is %s, expected ENERGY" % w_def.damage_type)
	if w_def.size != WeaponLoadout.Size.MEDIUM:
		failures.append("W size is %s, expected MEDIUM" % w_def.size)
	if w_def.cooldown != 2.0:
		failures.append("W cooldown is %s, expected 2.0" % w_def.cooldown)
	if w_def.max_ammo != 100:
		failures.append("W max_ammo is %s, expected 100" % w_def.max_ammo)
	if w_def.ammo_cost != 10:
		failures.append("W ammo_cost is %s, expected 10 (10%%)" % w_def.ammo_cost)
	var q_def: WeaponLoadout = loadout.weapons[0]
	if q_def.kind != WeaponLoadout.Kind.PROJECTILE:
		failures.append("Q kind is %s, expected PROJECTILE" % q_def.kind)
	if q_def.damage_type != CombatDamage.Type.KINETIC:
		failures.append("Q damage_type is %s, expected KINETIC" % q_def.damage_type)
	if q_def.size != WeaponLoadout.Size.LIGHT:
		failures.append("Q size is %s, expected LIGHT" % q_def.size)

	var ship := _ship
	if ship == null or ship.weapon_slots.size() < 2:
		failures.append("ship has %s slots" % (ship.weapon_slots.size() if ship else -1))
		_finish(failures)
		return
	var q_slot: WeaponSlot = ship.weapon_slots[0]
	var w_slot: WeaponSlot = ship.weapon_slots[1]
	if not (q_slot.weapon is ProjectileWeapon):
		failures.append("Q weapon is %s, expected ProjectileWeapon" % q_slot.weapon)
	if not (w_slot.weapon is LaserWeapon):
		failures.append("W weapon is %s, expected LaserWeapon" % w_slot.weapon)
	else:
		var laser: LaserWeapon = w_slot.weapon
		if laser.max_ammo != 100 or laser.ammo != 100:
			failures.append("W ammo start %s/%s, expected 100/100" % [laser.ammo, laser.max_ammo])
		if laser.ammo_cost != 10:
			failures.append("W runtime ammo_cost %s, expected 10" % laser.ammo_cost)
		if laser.cooldown != 2.0:
			failures.append("W runtime cooldown %s, expected 2.0" % laser.cooldown)
		var beam := laser.get_node_or_null("LaserBeam2D") as LaserBeam2D
		if beam == null:
			failures.append("W missing transplanted LaserBeam2D child")
		var fired := w_slot.try_fire(Vector2.RIGHT, 0)
		if not fired:
			failures.append("first W try_fire failed")
		elif beam != null and not beam.is_casting:
			failures.append("W LaserBeam2D is_casting is false after fire")
		if laser.ammo != 90:
			failures.append("after one shot ammo is %s, expected 90" % laser.ammo)
		if laser.ammo_percent() != 90:
			failures.append("after one shot percent is %s, expected 90" % laser.ammo_percent())
		if laser.can_fire:
			failures.append("W can_fire still true during 2s cooldown")
		var fired_again := w_slot.try_fire(Vector2.RIGHT, 0)
		if fired_again:
			failures.append("second W try_fire succeeded during cooldown")
		if laser.ammo != 90:
			failures.append("cooldown shot consumed extra ammo: %s" % laser.ammo)
		laser.ammo = 0
		laser.can_fire = true
		if w_slot.try_fire(Vector2.RIGHT, 0):
			failures.append("empty W slot was allowed to fire")

	if q_slot.weapon is ProjectileWeapon:
		var proj: ProjectileWeapon = q_slot.weapon
		if proj.ammo_cost != 1:
			failures.append("Q ammo_cost is %s, expected 1" % proj.ammo_cost)
		if proj.color.b < 0.5 or proj.color.r > 0.6:
			failures.append("Q color is not blue-ish: %s" % proj.color)
		var q_ammo := proj.ammo
		if not q_slot.try_fire(Vector2.RIGHT, 0):
			failures.append("Q try_fire failed")
		elif proj.ammo != q_ammo - 1:
			failures.append("Q ammo delta %s, expected 1" % (q_ammo - proj.ammo))

	_finish(failures)


func _finish(failures: PackedStringArray) -> void:
	if failures.is_empty():
		print("laser_weapon_check: OK")
		quit(0)
	else:
		for line in failures:
			push_error("laser_weapon_check: " + line)
		quit(1)
