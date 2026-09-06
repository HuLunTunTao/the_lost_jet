extends SceneTree

## Headless：综合场景含太空站、多队飞船、行星/恒星与 Parallax2D。

var _failures: PackedStringArray = []
var _ground: Node


func _initialize() -> void:
	var packed := load("res://scene/test/space_showcase_test.tscn") as PackedScene
	if packed == null:
		_failures.append("missing space_showcase_test.tscn")
		_finish()
		return
	_ground = packed.instantiate()
	if _ground == null or _ground.get_script() == null:
		_failures.append("scene root missing script")
		_finish()
		return
	root.add_child(_ground)
	process_frame.connect(_after_ready, CONNECT_ONE_SHOT)


func _after_ready() -> void:
	_failures.append_array(_check_scene())
	_finish()


func _check_scene() -> PackedStringArray:
	var failures: PackedStringArray = []
	var arena := _ground.get_node_or_null("Arena")
	if arena == null:
		failures.append("missing Arena")
	elif arena.get_node_or_null("SpaceStation") == null:
		failures.append("missing SpaceStation")
	elif arena.get_node_or_null("PlayerShip") == null:
		failures.append("missing PlayerShip")

	var celestial := _ground.get_node_or_null("CelestialLayer")
	if celestial == null:
		failures.append("missing CelestialLayer")
	else:
		if celestial.get_node_or_null("PlanetParallax/SpacePlanet") == null:
			failures.append("missing background planet")
		if celestial.get_node_or_null("StarParallax/SpaceStar") == null:
			failures.append("missing background star")
		var planet_parallax := celestial.get_node_or_null("PlanetParallax") as Parallax2D
		var star_parallax := celestial.get_node_or_null("StarParallax") as Parallax2D
		if planet_parallax == null:
			failures.append("PlanetParallax missing Parallax2D")
		elif star_parallax == null:
			failures.append("StarParallax missing Parallax2D")
		elif planet_parallax.scroll_scale.x <= star_parallax.scroll_scale.x:
			failures.append("planet scroll_scale should exceed star scroll_scale")

	var npc_count := 0
	if arena:
		for child in arena.get_children():
			if child is Ship and child.name != "PlayerShip":
				npc_count += 1
	if npc_count < 6:
		failures.append("expected spawned NPC squads, got %d" % npc_count)

	var teams: Dictionary = {}
	if arena:
		for child in arena.get_children():
			if child is Ship:
				var tid: int = child.team_id
				teams[tid] = int(teams.get(tid, 0)) + 1
	if not teams.has(0) or not teams.has(1):
		failures.append("need ships on team 0 and team 1")

	if _ground.get_node_or_null("ObserverCamera") == null:
		failures.append("missing ObserverCamera")
	if not ("combat_roster" in _ground) or _ground.combat_roster == null:
		failures.append("Ground missing combat_roster")

	_ground.free()
	return failures


func _finish() -> void:
	if _failures.is_empty():
		print("space_showcase_check: OK")
		quit(0)
	else:
		for line in _failures:
			push_error("space_showcase_check: " + line)
		quit(1)
