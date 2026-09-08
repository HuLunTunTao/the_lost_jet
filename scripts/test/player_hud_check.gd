extends SceneTree

## Headless：弹药/燃料条、武器名、槽位提示、CD/空仓两种不可用。

var _failures: PackedStringArray = []
var _ship: Ship
var _hud: ShipAmmoHud


func _initialize() -> void:
	_failures.append_array(_check_display_names())
	_failures.append_array(_check_slot_prompts())
	var hud_scene := load("res://scene/ui/hud/player_hud.tscn") as PackedScene
	var ship_scene := load("res://scene/entity/ship/ship.tscn") as PackedScene
	if hud_scene == null or ship_scene == null:
		_failures.append("missing hud or ship scene")
		_finish()
		return
	_ship = ship_scene.instantiate() as Ship
	_hud = hud_scene.instantiate() as ShipAmmoHud
	root.add_child(_ship)
	root.add_child(_hud)
	process_frame.connect(_after_ready, CONNECT_ONE_SHOT)


func _check_display_names() -> PackedStringArray:
	var failures: PackedStringArray = []
	var made := ShipLoadout.make_default()
	var expected: PackedStringArray = ["脉冲弹", "聚焦激光", "脉冲弹", "近战圈"]
	if made.weapons.size() < 4:
		failures.append("make_default missing weapons")
		return failures
	for i in 4:
		var def: WeaponLoadout = made.weapons[i]
		if not ("display_name" in def) or String(def.display_name).is_empty():
			failures.append("weapon %d missing display_name" % i)
		elif def.display_name != expected[i]:
			failures.append("weapon %d name '%s', expected '%s'" % [i, def.display_name, expected[i]])
	var laser := LaserWeapon.new()
	if laser.display_name != "聚焦激光":
		failures.append("LaserWeapon default name '%s', expected 聚焦激光" % laser.display_name)
	var unnamed := WeaponLoadout.new()
	unnamed.kind = WeaponLoadout.Kind.LASER
	laser.configure_from_loadout(unnamed)
	if laser.display_name != "聚焦激光":
		failures.append("empty loadout should keep weapon name, got '%s'" % laser.display_name)
	var renamed := WeaponLoadout.new()
	renamed.display_name = "重型远程弹"
	var shot := ProjectileWeapon.new()
	shot.configure_from_loadout(renamed)
	if shot.display_name != "重型远程弹":
		failures.append("loadout override should rename, got '%s'" % shot.display_name)
	laser.free()
	shot.free()
	return failures


func _check_slot_prompts() -> PackedStringArray:
	var failures: PackedStringArray = []
	InputPrompt.last_device = InputPrompt.Device.KEYBOARD
	if InputPrompt.slot_label(0) != "Q":
		failures.append("keyboard slot 0 is '%s', expected Q" % InputPrompt.slot_label(0))
	if InputPrompt.slot_label(1) != "W":
		failures.append("keyboard slot 1 is '%s', expected W" % InputPrompt.slot_label(1))
	InputPrompt.last_device = InputPrompt.Device.JOY
	var joy_expected: PackedStringArray = ["LB", "LT", "RB", "RT"]
	for i in 4:
		var got := InputPrompt.slot_label(i)
		if got != joy_expected[i]:
			failures.append("joy slot %d is '%s', expected %s" % [i, got, joy_expected[i]])
	return failures


func _after_ready() -> void:
	_failures.append_array(_check_hud_states())
	_finish()


func _finish() -> void:
	if _failures.is_empty():
		print("player_hud_check: OK")
		quit(0)
	else:
		for line in _failures:
			push_error("player_hud_check: " + line)
		quit(1)


func _check_hud_states() -> PackedStringArray:
	var failures: PackedStringArray = []
	InputPrompt.last_device = InputPrompt.Device.KEYBOARD
	if _hud == null or _ship == null:
		failures.append("hud or ship missing")
		return failures
	_hud.subject = _ship
	if _ship.weapon_slots.size() < 1 or _ship.weapon_slots[0].weapon == null:
		failures.append("ship weapons not ready")
		return failures
	if _hud.slot_rows.size() < 4:
		failures.append("expected 4 slot rows")
		return failures
	var q: Weapon = _ship.weapon_slots[0].weapon
	_hud.refresh()
	var row0: WeaponSlotHud = _hud.slot_rows[0]
	if row0.weapon_name != "脉冲弹":
		failures.append("HUD Q name '%s', expected 脉冲弹" % row0.weapon_name)
	if row0.shots != 40:
		failures.append("HUD Q shots %s, expected 40" % row0.shots)
	if row0.state != WeaponSlotHud.State.READY:
		failures.append("full Q should be READY")
	if row0.prompt_text != "Q":
		failures.append("HUD prompt '%s', expected Q" % row0.prompt_text)
	var ready_h := row0.get_combined_minimum_size().y
	q.can_fire = false
	q.cooldown_left = 0.4
	_hud.refresh()
	if row0.state != WeaponSlotHud.State.COOLDOWN:
		failures.append("cooling Q should be COOLDOWN")
	if absf(row0.get_combined_minimum_size().y - ready_h) > 0.5:
		failures.append("cooldown changed slot height %s -> %s" % [ready_h, row0.get_combined_minimum_size().y])
	q.can_fire = true
	q.ammo = 0
	_hud.refresh()
	if row0.state != WeaponSlotHud.State.DRY:
		failures.append("empty Q should be DRY")
	if row0.shots != 0:
		failures.append("empty Q shots should be 0")
	if absf(row0.get_combined_minimum_size().y - ready_h) > 0.5:
		failures.append("dry changed slot height %s -> %s" % [ready_h, row0.get_combined_minimum_size().y])
	_ship.fuel_amount = 50.0
	_hud.refresh()
	if _hud.fuel_row == null:
		failures.append("missing fuel_row")
	elif absf(_hud.fuel_row.ratio - 0.5) > 0.01:
		failures.append("fuel ratio %s, expected 0.5" % _hud.fuel_row.ratio)
	if _hud.vitality == null:
		failures.append("missing vitality HUD")
	else:
		_hud.refresh()
		if absf(_hud.vitality.hp_ratio - 1.0) > 0.01:
			failures.append("full ship hp_ratio %s, expected 1" % _hud.vitality.hp_ratio)
		if _ship.shield_max > 0.0 and absf(_hud.vitality.shield_ratio - 1.0) > 0.01:
			failures.append("full ship shield_ratio %s, expected 1" % _hud.vitality.shield_ratio)
	_ship.free()
	_ship = null
	_hud.refresh()
	if _hud.vitality == null:
		failures.append("vitality HUD vanished after ship free")
	elif absf(_hud.vitality.hp_ratio) > 0.01:
		failures.append("freed ship should zero vitality, got %s" % _hud.vitality.hp_ratio)
	return failures
