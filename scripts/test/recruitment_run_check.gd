extends "res://scripts/test/automated_check_tree.gd"

## 验收首页入口、首波、清波强化、掉落效果与结算。

var _failures: PackedStringArray = []
var _ground: RecruitmentGround


func _initialize() -> void:
	var home := load("res://scene/ui/page/start_page.tscn") as PackedScene
	var game := load("res://scene/ground/recruitment_ground.tscn") as PackedScene
	if home == null or game == null:
		_failures.append("home or game scene missing")
		_finish()
		return
	var page := home.instantiate() as Control
	root.add_child(page)
	current_scene = page
	if page.get_node_or_null("Content/ChallengeButton") == null:
		_failures.append("challenge entry missing")
	if page.get_node_or_null("Content/ShowcaseButton") == null:
		_failures.append("showcase entry missing")
	elif (page.get_node("Content/ShowcaseButton") as Button).get_signal_connection_list("pressed").is_empty():
		_failures.append("showcase entry is not connected")
	(page.get_node("Content/ChallengeButton") as Button).pressed.emit()
	_check_route.call_deferred()


func _check_route() -> void:
	for i in 12:
		await process_frame
		_ground = current_scene as RecruitmentGround
		if _ground != null:
			break
	if _ground == null:
		_failures.append("challenge button did not open the game")
		_finish()
		return
	_run_check.call_deferred()


func _run_check() -> void:
	await process_frame
	var player := _ground.get_node("PlayerShip") as Ship
	var enemies := _ground.get_node("Enemies") as Node2D
	var hud := _ground.player_hud as RecruitmentHud
	if not player is BattlecruiserShip:
		_failures.append("player is not the battlecruiser")
	if player.hp_max != 1500 or player.hp != 1500:
		_failures.append("player HP loadout not applied")
	if player.get_node("Pilot") is not PlayerMousePilot:
		_failures.append("manual player pilot missing")
	if player.weapon_slots[0].weapon == null or not (player.weapon_slots[3].weapon is LaserWeapon):
		_failures.append("battlecruiser weapons not equipped")
	if player.loadout.weapons[3].kind != WeaponLoadout.Kind.LASER:
		_failures.append("B weapon loadout is not laser")
	if _ground.get_node_or_null("CelestialLayer/PlanetParallax/SpacePlanet") == null or _ground.get_node_or_null("CelestialLayer/StarParallax/SpaceStar") == null:
		_failures.append("earth or sun background missing")
	if _ground.get_node_or_null("Camera2D") == null:
		_failures.append("fixed arena camera missing")
	if hud == null or hud.subject != player:
		_failures.append("player HUD not bound")
	if int(_ground.get("_wave")) != 1 or int(_ground.get("_remaining")) != 2:
		_failures.append("first wave not spawned")
	for child in enemies.get_children():
		var enemy := child as Ship
		if enemy.npc_profile.flee_hp_ratio != 0.0 or enemy.npc_profile.attack_style != NpcProfile.AttackStyle.BOLD:
			_failures.append("enemy is not committed to attack")
		if enemy.global_position.length() >= RecruitmentGround.ARENA_RADIUS:
			_failures.append("enemy spawned outside the arena")
	player.global_position = Vector2(1000.0, 0.0)
	player.velocity = Vector2(100.0, 0.0)
	_ground._keep_ship_in_arena(player)
	if player.global_position.length() > RecruitmentGround.ARENA_RADIUS - player.hull_radius() + 0.1 or player.velocity.x > 0.1:
		_failures.append("arena boundary did not contain the player")
	player.global_position = Vector2.ZERO
	player.velocity = Vector2.ZERO
	var released_ship := Ship.new()
	released_ship.free()
	_ground._keep_ship_in_arena(released_ship)
	var damage_before := player.loadout.weapons[0].damage
	var pickup_scene := load("res://scene/entity/item/recruitment_pickup.tscn") as PackedScene
	var pickup := pickup_scene.instantiate() as RecruitmentPickup
	pickup.kind = RecruitmentPickup.Kind.ATTACK
	pickup.amount = 0.1
	pickup.position = player.global_position
	pickup.picked.connect(_ground._on_pickup_collected)
	_ground.get_node("Pickups").add_child(pickup)
	for i in 3:
		await physics_frame
	if player.loadout.weapons[0].damage <= damage_before:
		_failures.append("attack pickup collision did not increase damage")
	player.hp = 100
	_ground._on_pickup_collected(RecruitmentPickup.Kind.HEAL, 48.0)
	if player.hp != 148:
		_failures.append("heal pickup did not restore HP")
	for child in enemies.get_children():
		(child as Ship).hit(100000)
	if int(_ground.get("_state")) != RecruitmentGround.RunState.CHOOSING:
		_failures.append("cleared wave did not offer upgrade")
	_ground._on_upgrade_selected("hull")
	if player.hp_max != 1590 or int(_ground.get("_wave")) != 2:
		_failures.append("upgrade or next wave failed")
	for wave in range(2, 6):
		for child in enemies.get_children():
			var enemy := child as Ship
			if enemy != null and not enemy.is_dead:
				enemy.hit(100000)
		if wave < 5:
			_ground._on_upgrade_selected("attack")
	if int(_ground.get("_state")) != RecruitmentGround.RunState.FINISHED:
		_failures.append("final wave did not finish the run")
	if int(_ground.get("_kills")) != 31:
		_failures.append("unexpected total kill count")
	var previous_id := _ground.get_instance_id()
	hud.replay_requested.emit()
	var replayed: RecruitmentGround
	for i in 12:
		await process_frame
		replayed = current_scene as RecruitmentGround
		if replayed != null and replayed.get_instance_id() != previous_id:
			break
	if replayed == null or replayed.get_instance_id() == previous_id or int(replayed.get("_wave")) != 1:
		_failures.append("replay button did not restart the run")
	else:
		replayed.set("_time_left", 0.01)
		await process_frame
		if int(replayed.get("_state")) != RecruitmentGround.RunState.FINISHED:
			_failures.append("three-minute limit did not end the run")
		(replayed.player_hud as RecruitmentHud).home_requested.emit()
	for i in 12:
		await process_frame
		if current_scene != null and current_scene.name == "StartPage":
			break
	if current_scene == null or current_scene.name != "StartPage":
		_failures.append("result home button did not return to the Page")
	else:
		(current_scene.get_node("Content/ShowcaseButton") as Button).pressed.emit()
		for i in 12:
			await process_frame
			if current_scene != null and current_scene.scene_file_path == "res://scene/test/space_showcase_test.tscn":
				break
		if current_scene == null or current_scene.scene_file_path != "res://scene/test/space_showcase_test.tscn":
			_failures.append("showcase button did not open the existing main test")
	_finish()


func _finish() -> void:
	if _failures.is_empty():
		print("recruitment_run_check: OK")
		finish_check(0)
	else:
		for line in _failures:
			push_error("recruitment_run_check: " + line)
		finish_check(1)
