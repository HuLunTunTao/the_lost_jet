class_name GravityWellGround
extends Ground

## 通用重力井太空战场：按 RpgSession.state 实例化空间站、跃迁门、玩家舰、跟随僚机与海盗/巡逻舰。

const SPACE_STATION_SCENE: PackedScene = preload("res://scene/entity/building/space_station.tscn")
const JUMP_GATE_SCENE: PackedScene = preload("res://scene/entity/world/jump_gate.tscn")
const ENEMY_SHIP_SCENE: PackedScene = preload("res://scene/entity/ship/ship.tscn")
const GUARD_PROFILE: NpcProfile = preload("res://resource/ship/npc/guard.tres")
const AGGRESSIVE_PROFILE: NpcProfile = preload("res://resource/ship/npc/aggressive.tres")
const UI_FONT: Font = preload("res://resource/font/fusion-pixel-10px-monospaced-zh_hans.ttf")
const DeveloperTools := preload("res://scripts/debug/rpg_developer_tools.gd")

const STATION_POSITION: Vector2 = Vector2(-360.0, 0.0)
const JUMP_GATE_POSITION: Vector2 = Vector2(1760.0, 0.0)
const DOCK_ASSIST_RADIUS: float = 360.0
const WELL_BOUNDARY_RADIUS: float = 2500.0
const PIRATE_SALVAGE_CREDITS: int = 65

@onready var _background: SpaceBackground = $BackgroundLayer/SpaceBackground
@onready var _world_objects: Node2D = $WorldObjects
@onready var _ships_root: Node2D = $Ships
@onready var _camera: Camera2D = $Camera2D
@onready var _overlay_layer: CanvasLayer = $OverlayLayer

var _state: UniverseState
var _well: GravityWellDef
var _player: Ship
var _station: SpaceStation
var _jump_gate: JumpGate
var _escort: NpcEscort
var _wingmates: Array[Ship] = []
var _pirates: Array[Ship] = []

var _in_station_portal: bool = false
var _in_gate_zone: bool = false
var _active_modal: Control = null
var _active_modal_id: StringName = &""

var _hud_info_label: Label
var _hud_quest_label: Label
var _weapon_btn: Button
var _tablet_btn: Button
var _prompt_panel: PanelContainer
var _prompt_label: Label
var _toast_label: Label
var _toast_time: float = 0.0
var _guide_layer: Control
var _modal_root: Control
var _rescue_panel: PanelContainer
var _rng := RandomNumberGenerator.new()
var _developer_tools: Node


func _ready() -> void:
	super._ready()
	_rng.randomize()
	_state = RpgSession.ensure_state()
	_well = _state.current_well()
	if _well == null:
		_state.current_well_id = &"qiming_hub"
		_well = _state.current_well()
	_apply_well_tint()
	_apply_well_planet()
	_apply_well_star()
	_spawn_station_and_gate()
	_spawn_player_ship()
	if OS.is_debug_build():
		_developer_tools = DeveloperTools.new()
		_developer_tools.setup(self, _player, _camera, _state)
		add_child(_developer_tools)
	_spawn_wingmates()
	_spawn_ambient_fleets()
	_build_overlay_ui()
	if PlayerInputService != null and not PlayerInputService.input_device_changed.is_connected(_on_input_device_changed):
		PlayerInputService.input_device_changed.connect(_on_input_device_changed)
	if _camera != null:
		_camera.make_current()
		if is_instance_valid(_player):
			_camera.global_position = _player.global_position
	_refresh_overlay_text()
	_show_toast("已进入 %s（%s）· %s 开关武器 · %s 打开平板" % [
		_well.display_name,
		_well.subtitle,
		InputPrompt.bracket(&"toggle_weapons"),
		InputPrompt.bracket(&"tablet"),
	])
	queue_redraw()


func _exit_tree() -> void:
	if PlayerInputService != null and PlayerInputService.input_device_changed.is_connected(_on_input_device_changed):
		PlayerInputService.input_device_changed.disconnect(_on_input_device_changed)


func _process(delta: float) -> void:
	super._process(delta)
	if is_instance_valid(_player) and _camera != null and (not is_instance_valid(_developer_tools) or not _developer_tools.free_camera):
		_camera.global_position = _camera.global_position.lerp(_player.global_position, minf(1.0, delta * 8.0))
	if _background != null and _camera != null and _background.material is ShaderMaterial:
		(_background.material as ShaderMaterial).set_shader_parameter("offset", _camera.global_position)
	if _toast_time > 0.0:
		_toast_time = maxf(0.0, _toast_time - delta)
		if _toast_label != null:
			_toast_label.visible = _toast_time > 0.0
	_update_prompt_banner()
	if _guide_layer != null:
		_guide_layer.queue_redraw()


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	_contain_in_well(_player)
	for wing in _wingmates:
		_contain_in_well(wing)
	for pirate in _pirates:
		_contain_in_well(pirate)


func _draw() -> void:
	draw_arc(STATION_POSITION, DOCK_ASSIST_RADIUS, 0.0, TAU, 96, Color(0.28, 0.85, 1.0, 0.28), 3.0, true)
	draw_arc(Vector2.ZERO, WELL_BOUNDARY_RADIUS, 0.0, TAU, 128, Color(0.35, 0.55, 0.9, 0.16), 2.0, true)


func _input(event: InputEvent) -> void:
	var mode := PlayerInputService.current_mode()
	if PlayerInputService.is_event_action(event, &"cancel"):
		if mode == PlayerInputService.InputMode.UI_MODAL and _active_modal != null:
			_mark_input_handled()
			close_active_modal()
		return
	if PlayerInputService.is_event_action(event, &"tablet"):
		if mode == PlayerInputService.InputMode.UI_MODAL and PlayerInputService.top_modal() == &"tablet":
			_mark_input_handled()
			close_active_modal()
		elif mode == PlayerInputService.InputMode.SPACE_FLIGHT:
			_mark_input_handled()
			open_tablet(_state.last_tablet_app, _can_jump_now())
		return
	if PlayerInputService.is_event_action(event, &"starmap"):
		if mode == PlayerInputService.InputMode.UI_MODAL and _active_modal is TabletShell and (_active_modal as TabletShell).active_app_id() == &"starmap":
			_mark_input_handled()
			close_active_modal()
		elif mode == PlayerInputService.InputMode.SPACE_FLIGHT:
			_mark_input_handled()
			open_starmap(_can_jump_now())
		return


func _unhandled_input(event: InputEvent) -> void:
	if PlayerInputService.current_mode() != PlayerInputService.InputMode.SPACE_FLIGHT:
		return
	if PlayerInputService.is_event_action(event, &"toggle_weapons"):
		_mark_input_handled()
		toggle_player_weapons()
		return
	if PlayerInputService.is_event_action(event, &"space_interact"):
		if _can_dock_now():
			_mark_input_handled()
			request_dock()
		elif _can_jump_now():
			_mark_input_handled()
			open_starmap(true)


func _mark_input_handled() -> void:
	var vp := get_viewport()
	if vp != null:
		vp.set_input_as_handled()


func toggle_player_weapons() -> bool:
	if not is_instance_valid(_player) or _player.is_dead:
		return false
	var armed := _player.toggle_weapons_armed()
	_state.weapons_armed = armed
	if player_hud is ShipAmmoHud:
		(player_hud as ShipAmmoHud).refresh()
	_refresh_overlay_text()
	_show_toast("武器系统已展开 · 自由开火" if armed else "武器系统已收起 · 安全航行模式")
	return armed


func request_dock() -> void:
	if _well == null or not is_instance_valid(_player) or _player.is_dead:
		return
	_sync_ship_state_to_universe()
	if _well.has_walkable_interior:
		RpgSession.dock_station(_well.station_id)
		return
	_state.docked_station_id = _well.station_id
	open_tablet(&"trade", false, {
		"station_id": _well.station_id,
		"allow_trade": true,
		"allow_refit": false,
		"allow_repair": true,
	})


func open_starmap(can_jump: bool) -> void:
	open_tablet(&"starmap", can_jump)


func open_tablet(initial_app: StringName = &"profile", can_jump: bool = false, extra_options: Dictionary = {}) -> void:
	_sync_ship_state_to_universe()
	var opts := {
		"initial_app": initial_app,
		"can_jump": can_jump,
	}
	for k in extra_options:
		opts[k] = extra_options[k]
	var tablet := TabletShell.new()
	tablet.setup(_state, opts)
	tablet.jump_requested.connect(_on_starmap_jump_requested)
	tablet.repaired.connect(_on_tablet_repaired)
	tablet.data_changed.connect(func(msg: String) -> void:
		_refresh_overlay_text()
		_show_toast(msg)
	)
	tablet.closed.connect(close_active_modal)
	_open_modal(tablet, &"tablet")


func close_active_modal() -> void:
	if _active_modal != null and is_instance_valid(_active_modal):
		_active_modal.queue_free()
	_active_modal = null
	var closing_id := _active_modal_id
	_active_modal_id = &""
	if closing_id != &"":
		PlayerInputService.pop_modal(closing_id)
	if _state != null:
		_state.docked_station_id = &""
	if not PlayerInputService.has_open_modal():
		get_tree().paused = false
	_refresh_overlay_text()


func get_wingmates() -> Array[Ship]:
	return _wingmates


func get_pirates() -> Array[Ship]:
	return _pirates


func _apply_well_tint() -> void:
	if _background != null and _background.material is ShaderMaterial:
		var mat := (_background.material as ShaderMaterial).duplicate() as ShaderMaterial
		mat.set_shader_parameter("bg_color", _well.ambient_tint)
		_background.material = mat


func _apply_well_planet() -> void:
	var parallax := $CelestialLayer/PlanetParallax as Parallax2D
	var planet := $CelestialLayer/PlanetParallax/SpacePlanet as SpacePlanet
	parallax.scroll_offset = _well.planet_offset
	planet.body_diameter = _well.planet_diameter
	planet.abyss_color = _well.planet_abyss
	planet.ocean_color = _well.planet_ocean
	planet.coast_color = _well.planet_coast
	planet.land_color = _well.planet_land
	planet.highland_color = _well.planet_highland
	planet.atmosphere_inner_color = _well.planet_atmosphere
	planet.atmosphere_outer_color = Color(_well.planet_atmosphere, 0.2)
	planet.cloud_cover = _well.planet_cloud_cover


func _apply_well_star() -> void:
	var parallax := $CelestialLayer/StarParallax as Parallax2D
	var star := $CelestialLayer/StarParallax/SpaceStar as SpaceStar
	parallax.scroll_offset = _well.star_offset
	star.position = _well.star_position
	star.body_diameter = _well.star_diameter
	star.dark_color = _well.star_dark
	star.mid_color = _well.star_mid
	star.bright_color = _well.star_bright
	star.glow_color = _well.star_glow
	star.corona_color = _well.star_corona
	star.noise_scale = _well.star_noise_scale
	star.color_bands = _well.star_color_bands


func _spawn_station_and_gate() -> void:
	_station = SPACE_STATION_SCENE.instantiate() as SpaceStation
	_station.name = "MainSpaceStation"
	_station.position = STATION_POSITION
	_station.team_id = 0
	_station.invincible = true
	_station.turret_invincible = true
	_station.turret_infinite_ammo = true
	_station.portal_print = false
	_station.ship_entered_portal.connect(_on_station_portal_entered)
	_station.ship_exited_portal.connect(_on_station_portal_exited)
	_world_objects.add_child(_station)

	var station_tag := Label.new()
	station_tag.name = "StationNameLabel"
	station_tag.text = _well.station_name
	station_tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	station_tag.position = Vector2(-180.0, -320.0)
	station_tag.size = Vector2(360.0, 32.0)
	station_tag.add_theme_font_override("font", UI_FONT)
	station_tag.add_theme_font_size_override("font_size", 22)
	station_tag.add_theme_color_override("font_color", Color(0.38, 0.9, 1.0, 1.0))
	_station.add_child(station_tag)

	_jump_gate = JUMP_GATE_SCENE.instantiate() as JumpGate
	_jump_gate.name = "JumpGate"
	_jump_gate.position = JUMP_GATE_POSITION
	_jump_gate.ship_entered_gate.connect(_on_gate_entered)
	_jump_gate.ship_exited_gate.connect(_on_gate_exited)
	_world_objects.add_child(_jump_gate)


func _spawn_player_ship() -> void:
	var info := _state.active_ship_info()
	var scene_path := String(info.get("scene_path", RpgCatalog.SHIP_FIGHTER_SCENE_PATH))
	var packed := load(scene_path) as PackedScene
	_player = packed.instantiate() as Ship
	_player.name = "PlayerShip"
	_player.team_id = 0
	_player.use_player_pilot = true
	_player.weapons_armed = _state.weapons_armed
	var loadout := _state.active_loadout()
	if loadout != null:
		_player.loadout = loadout.duplicate(true) as ShipLoadout
	if _state.last_well_entry_mode == &"jump_gate":
		_player.position = JUMP_GATE_POSITION + Vector2(-280.0, 0.0)
	else:
		_player.position = STATION_POSITION + Vector2(430.0, 0.0)
	_player.died.connect(_on_player_died)
	_ships_root.add_child(_player)
	if _state.active_ship_hp > 0:
		_player.hp = clampi(_state.active_ship_hp, 1, _player.hp_max)
	_player.apply_weapon_ammo(_state.active_ship_weapon_ammo)
	bind_player_hud_to(_player)


func _spawn_wingmates() -> void:
	_wingmates.clear()
	if _state.recruited_wingmates.is_empty() or not is_instance_valid(_player):
		return
	var guard_prof := GUARD_PROFILE.duplicate(true) as NpcProfile
	guard_prof.duty = NpcProfile.Duty.GUARD
	guard_prof.personality = NpcProfile.Personality.NORMAL
	guard_prof.engage_radius = 950.0
	guard_prof.leash_radius = 520.0
	guard_prof.guard_offset = 120.0

	var escort_members: Array[NodePath] = []
	_escort = NpcEscort.new()
	_escort.name = "PlayerWingEscort"
	_escort.engage_radius = 980.0
	_world_objects.add_child(_escort)

	for i in _state.recruited_wingmates.size():
		var wid: StringName = _state.recruited_wingmates[i]
		var winfo: Dictionary = _state.wingmate_catalog.get(wid, {})
		var ship := ENEMY_SHIP_SCENE.instantiate() as Ship
		ship.name = "Wingmate_%s" % String(wid)
		ship.team_id = 0
		ship.use_player_pilot = false
		ship.npc_profile = guard_prof
		ship.infinite_fuel = true
		ship.infinite_ammo = true
		ship.hull_tint = winfo.get("tint", Color(0.65, 0.9, 1.0, 1.0))
		var w_loadout := ShipLoadout.make_default()
		w_loadout.hp_max = 650
		w_loadout.shield_max = 160.0
		ship.loadout = w_loadout
		var offset := Vector2(-110.0, 95.0 * (1.0 if i % 2 == 0 else -1.0))
		ship.position = _player.position + offset
		_ships_root.add_child(ship)
		_wingmates.append(ship)
		escort_members.append(_escort.get_path_to(ship))

	_escort.protectee_path = _escort.get_path_to(_player)
	_escort.members = escort_members


func _spawn_ambient_fleets() -> void:
	_pirates.clear()
	if _well.patrol_count > 0:
		var patrol_prof := GUARD_PROFILE.duplicate(true) as NpcProfile
		patrol_prof.duty = NpcProfile.Duty.GUARD
		patrol_prof.engage_radius = 850.0
		patrol_prof.leash_radius = 650.0
		for i in _well.patrol_count:
			var patrol := ENEMY_SHIP_SCENE.instantiate() as Ship
			patrol.name = "PatrolShip%d" % i
			patrol.team_id = 0
			patrol.use_player_pilot = false
			patrol.npc_profile = patrol_prof
			patrol.guard_target_path = patrol.get_path_to(_station) if patrol.is_inside_tree() else NodePath("")
			patrol.infinite_fuel = true
			patrol.infinite_ammo = true
			patrol.hull_tint = Color(0.62, 0.86, 1.0, 1.0)
			var p_loadout := ShipLoadout.make_default()
			p_loadout.hp_max = 420
			patrol.loadout = p_loadout
			var ang := TAU * float(i) / float(maxi(1, _well.patrol_count)) + 0.6
			patrol.position = STATION_POSITION + Vector2.from_angle(ang) * 460.0
			_ships_root.add_child(patrol)
			var pilot := patrol.get_node_or_null("Pilot")
			if pilot != null and pilot.has_method("set_guard_target"):
				pilot.set_guard_target(_station)

	if _well.pirate_count > 0:
		var pirate_prof := AGGRESSIVE_PROFILE.duplicate(true) as NpcProfile
		pirate_prof.personality = NpcProfile.Personality.AGGRESSIVE
		pirate_prof.attack_style = NpcProfile.AttackStyle.NORMAL
		pirate_prof.duty = NpcProfile.Duty.FREE
		pirate_prof.flee_hp_ratio = 0.0
		pirate_prof.engage_radius = 1250.0
		for i in _well.pirate_count:
			var pirate := ENEMY_SHIP_SCENE.instantiate() as Ship
			pirate.name = "PirateShip%d" % i
			pirate.team_id = 1
			pirate.use_player_pilot = false
			pirate.npc_profile = pirate_prof
			pirate.infinite_fuel = true
			pirate.infinite_ammo = true
			pirate.hull_tint = Color(1.0, 0.45, 0.5, 1.0)
			var e_loadout := ShipLoadout.make_default()
			e_loadout.hp_max = 175
			e_loadout.shield_max = 35.0
			for w in e_loadout.weapons:
				if w == null:
					continue
				w.damage = maxi(6, int(round(float(w.damage) * 0.25)))
				w.cooldown *= 1.65
			pirate.loadout = e_loadout
			var ang := -0.85 + 0.55 * float(i)
			var dist := 980.0 + float(i) * 160.0
			pirate.position = Vector2(650.0, 0.0) + Vector2.from_angle(ang) * dist * 0.55
			pirate.died.connect(_on_pirate_died.bind(pirate))
			_ships_root.add_child(pirate)
			_pirates.append(pirate)


func _build_overlay_ui() -> void:
	_overlay_layer.layer = 25
	_overlay_layer.process_mode = Node.PROCESS_MODE_ALWAYS

	_guide_layer = _SpaceGuideControl.new(self)
	_guide_layer.name = "SpaceGuides"
	_guide_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_layer.add_child(_guide_layer)
	_guide_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var top_bar := PanelContainer.new()
	top_bar.name = "TopBar"
	top_bar.position = Vector2(24.0, 20.0)
	top_bar.custom_minimum_size = Vector2(960.0, 0.0)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.03, 0.06, 0.12, 0.84)
	style.border_color = Color(0.28, 0.72, 0.94, 0.7)
	style.set_border_width_all(2)
	style.set_corner_radius_all(8)
	style.set_content_margin_all(12)
	top_bar.add_theme_stylebox_override("panel", style)
	_overlay_layer.add_child(top_bar)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 18)
	top_bar.add_child(hbox)

	var left_col := VBoxContainer.new()
	left_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_col.add_theme_constant_override("separation", 4)
	hbox.add_child(left_col)

	_hud_info_label = Label.new()
	_hud_info_label.add_theme_font_override("font", UI_FONT)
	_hud_info_label.add_theme_font_size_override("font_size", 22)
	_hud_info_label.add_theme_color_override("font_color", Color(0.86, 0.95, 1.0, 1.0))
	left_col.add_child(_hud_info_label)

	_hud_quest_label = Label.new()
	_hud_quest_label.add_theme_font_override("font", UI_FONT)
	_hud_quest_label.add_theme_font_size_override("font_size", 18)
	_hud_quest_label.add_theme_color_override("font_color", Color(1.0, 0.86, 0.45, 1.0))
	left_col.add_child(_hud_quest_label)

	_weapon_btn = Button.new()
	_weapon_btn.focus_mode = Control.FOCUS_NONE
	_weapon_btn.add_theme_font_override("font", UI_FONT)
	_weapon_btn.add_theme_font_size_override("font_size", 19)
	_weapon_btn.pressed.connect(func() -> void: toggle_player_weapons())
	hbox.add_child(_weapon_btn)

	_tablet_btn = Button.new()
	_tablet_btn.focus_mode = Control.FOCUS_NONE
	_tablet_btn.add_theme_font_override("font", UI_FONT)
	_tablet_btn.add_theme_font_size_override("font_size", 19)
	_tablet_btn.pressed.connect(func() -> void: open_tablet(_state.last_tablet_app, _can_jump_now()))
	hbox.add_child(_tablet_btn)

	var home_btn := Button.new()
	home_btn.focus_mode = Control.FOCUS_NONE
	home_btn.text = "返回标题"
	home_btn.add_theme_font_override("font", UI_FONT)
	home_btn.add_theme_font_size_override("font_size", 19)
	home_btn.pressed.connect(_on_return_home_pressed)
	hbox.add_child(home_btn)

	_prompt_panel = PanelContainer.new()
	_prompt_panel.name = "PromptBanner"
	var pstyle := style.duplicate() as StyleBoxFlat
	pstyle.border_color = Color(1.0, 0.78, 0.28, 0.95)
	_prompt_panel.add_theme_stylebox_override("panel", pstyle)
	_prompt_panel.visible = false
	_overlay_layer.add_child(_prompt_panel)
	_prompt_panel.anchor_left = 0.5
	_prompt_panel.anchor_right = 0.5
	_prompt_panel.anchor_top = 1.0
	_prompt_panel.anchor_bottom = 1.0
	_prompt_panel.offset_left = -280.0
	_prompt_panel.offset_right = 280.0
	_prompt_panel.offset_top = -175.0
	_prompt_panel.offset_bottom = -118.0

	_prompt_label = Label.new()
	_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_prompt_label.add_theme_font_override("font", UI_FONT)
	_prompt_label.add_theme_font_size_override("font_size", 24)
	_prompt_label.add_theme_color_override("font_color", Color(1.0, 0.94, 0.72, 1.0))
	_prompt_panel.add_child(_prompt_label)

	_toast_label = Label.new()
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_label.add_theme_font_override("font", UI_FONT)
	_toast_label.add_theme_font_size_override("font_size", 22)
	_toast_label.add_theme_color_override("font_color", Color(0.55, 0.98, 0.82, 1.0))
	_toast_label.visible = false
	_overlay_layer.add_child(_toast_label)
	_toast_label.anchor_left = 0.5
	_toast_label.anchor_right = 0.5
	_toast_label.offset_left = -420.0
	_toast_label.offset_right = 420.0
	_toast_label.offset_top = 128.0
	_toast_label.offset_bottom = 166.0

	_modal_root = Control.new()
	_modal_root.name = "ModalRoot"
	_modal_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_layer.add_child(_modal_root)
	_modal_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _refresh_overlay_text() -> void:
	if _hud_info_label == null or _state == null or _well == null:
		return
	_hud_info_label.text = "%s  |  信用点: %d  |  货舱: %d/%d  |  编队僚机: %d" % [
		_well.display_name,
		_state.credits,
		_state.used_cargo(),
		_state.cargo_capacity(),
		_state.recruited_wingmates.size(),
	]
	_hud_quest_label.text = "追踪任务: %s" % _state.active_quest_summary()
	if _weapon_btn != null:
		var armed := _player.weapons_armed if is_instance_valid(_player) else _state.weapons_armed
		_weapon_btn.text = "武器:%s %s" % ["已展开" if armed else "已收起", InputPrompt.bracket(&"toggle_weapons")]
		_weapon_btn.modulate = Color(1.0, 0.72, 0.45, 1.0) if armed else Color(0.68, 0.88, 1.0, 1.0)
	if _tablet_btn != null:
		_tablet_btn.text = "平板 %s" % InputPrompt.bracket(&"tablet")


func _update_prompt_banner() -> void:
	if _prompt_panel == null or _prompt_label == null:
		return
	if PlayerInputService.has_open_modal() or not is_instance_valid(_player) or _player.is_dead:
		_prompt_panel.visible = false
		return
	var key_hint := InputPrompt.bracket(&"space_interact")
	if _can_dock_now():
		var action := "停靠进入「%s」" % _well.station_name if _well.has_walkable_interior else "平板接入「%s」" % _well.station_name
		_prompt_label.text = "按 %s %s" % [key_hint, action]
		_prompt_panel.visible = true
	elif _can_jump_now():
		_prompt_label.text = "按 %s 打开平板 · 星门跃迁" % key_hint
		_prompt_panel.visible = true
	else:
		_prompt_panel.visible = false


func _can_dock_now() -> bool:
	if not is_instance_valid(_player) or _player.is_dead or not is_instance_valid(_station):
		return false
	if _in_station_portal:
		return true
	return _player.global_position.distance_to(_station.global_position) <= DOCK_ASSIST_RADIUS


func _can_jump_now() -> bool:
	if not is_instance_valid(_player) or _player.is_dead or not is_instance_valid(_jump_gate):
		return false
	if _in_gate_zone:
		return true
	return _player.global_position.distance_to(_jump_gate.global_position) <= _jump_gate.gate_radius + 35.0


func _on_tablet_repaired() -> void:
	if is_instance_valid(_player):
		_player.hp = _player.hp_max
		for slot in _player.weapon_slots:
			if is_instance_valid(slot) and is_instance_valid(slot.weapon):
				slot.weapon.restore_ammo(slot.weapon.max_ammo)
	_refresh_overlay_text()


func _on_input_device_changed(_device: InputPrompt.Device, _style: InputPrompt.JoyStyle) -> void:
	_refresh_overlay_text()
	_update_prompt_banner()


func _open_modal(panel: Control, modal_id: StringName) -> void:
	var prev_id := _active_modal_id
	if _active_modal != null and is_instance_valid(_active_modal):
		_active_modal.queue_free()
	_active_modal = panel
	_active_modal_id = modal_id
	_active_modal.process_mode = Node.PROCESS_MODE_ALWAYS
	PlayerInputService.push_modal(modal_id)
	if prev_id != &"" and prev_id != modal_id:
		PlayerInputService.pop_modal(prev_id)
	_modal_root.add_child(_active_modal)
	_active_modal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	get_tree().paused = true


func _sync_ship_state_to_universe() -> void:
	if _state != null and is_instance_valid(_player) and not _player.is_dead:
		_state.active_ship_hp = clampi(_player.hp, 1, _player.hp_max)
		_state.weapons_armed = _player.weapons_armed
		_state.active_ship_weapon_ammo = _player.export_weapon_ammo()


func _contain_in_well(candidate: Variant) -> void:
	if not is_instance_valid(candidate) or not (candidate is Ship):
		return
	var ship := candidate as Ship
	if ship.is_dead or ship.is_queued_for_deletion():
		return
	var dist := ship.global_position.length()
	if dist <= WELL_BOUNDARY_RADIUS:
		return
	var outward := ship.global_position / dist
	ship.global_position = outward * WELL_BOUNDARY_RADIUS
	var outward_speed := ship.velocity.dot(outward)
	if outward_speed > 0.0:
		ship.velocity -= outward * outward_speed


func _show_toast(message: String) -> void:
	if _toast_label == null:
		return
	_toast_label.text = message
	_toast_label.visible = true
	_toast_time = 3.2


func _on_station_portal_entered(ship: Ship) -> void:
	if ship == _player:
		_in_station_portal = true


func _on_station_portal_exited(ship: Ship) -> void:
	if ship == _player:
		_in_station_portal = false


func _on_gate_entered(ship: Ship) -> void:
	if ship == _player:
		_in_gate_zone = true


func _on_gate_exited(ship: Ship) -> void:
	if ship == _player:
		_in_gate_zone = false


func _on_starmap_jump_requested(target_well_id: StringName) -> void:
	_sync_ship_state_to_universe()
	close_active_modal()
	RpgSession.enter_gravity_well(target_well_id, &"jump_gate")


func _on_pirate_died(_pirate: Ship) -> void:
	_state.credits += PIRATE_SALVAGE_CREDITS
	_state.record_pirate_kill(_well.well_id)
	_refresh_overlay_text()
	_show_toast("击毁海盗！回收残骸 +%d 信用点" % PIRATE_SALVAGE_CREDITS)


func _on_player_died() -> void:
	if _rescue_panel != null and is_instance_valid(_rescue_panel):
		return
	PlayerInputService.push_modal(&"rescue")
	var center := CenterContainer.new()
	_modal_root.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_rescue_panel = PanelContainer.new()
	_rescue_panel.custom_minimum_size = Vector2(560.0, 240.0)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.03, 0.05, 0.94)
	style.border_color = Color(1.0, 0.35, 0.42, 0.9)
	style.set_border_width_all(2)
	style.set_corner_radius_all(10)
	style.set_content_margin_all(22)
	_rescue_panel.add_theme_stylebox_override("panel", style)
	center.add_child(_rescue_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 16)
	_rescue_panel.add_child(vbox)

	var title := Label.new()
	title.text = "舰体失能 · 紧急逃生舱已弹出"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_override("font", UI_FONT)
	title.add_theme_font_size_override("font_size", 26)
	title.add_theme_color_override("font_color", Color(1.0, 0.55, 0.58, 1.0))
	vbox.add_child(title)

	var desc := Label.new()
	desc.text = "启明港救援拖船可免费送你回机库（需扣 10% 信用点拖车费）。"
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	desc.add_theme_font_override("font", UI_FONT)
	desc.add_theme_font_size_override("font_size", 18)
	vbox.add_child(desc)

	var btn := Button.new()
	btn.text = "拖回启明港机库重整"
	btn.custom_minimum_size = Vector2(0.0, 52.0)
	btn.add_theme_font_override("font", UI_FONT)
	btn.add_theme_font_size_override("font_size", 22)
	btn.pressed.connect(func() -> void: RpgSession.emergency_rescue_to_hub())
	vbox.add_child(btn)


func _on_return_home_pressed() -> void:
	close_active_modal()
	SceneManager.change_scene("start_page")


class _SpaceGuideControl:
	extends Control

	var _owner_ground: GravityWellGround

	func _init(owner_ground: GravityWellGround) -> void:
		_owner_ground = owner_ground

	func _draw() -> void:
		if _owner_ground == null or not is_instance_valid(_owner_ground._player):
			return
		var view_size := get_viewport_rect().size
		var cam_pos := _owner_ground._camera.global_position if _owner_ground._camera != null else _owner_ground._player.global_position
		var zoom := _owner_ground._camera.zoom if _owner_ground._camera != null else Vector2.ONE
		_draw_target_indicator(_owner_ground._station, _owner_ground._well.station_name, Color(0.32, 0.9, 1.0, 0.92), cam_pos, zoom, view_size)
		_draw_target_indicator(_owner_ground._jump_gate, "跃迁门", Color(1.0, 0.78, 0.26, 0.92), cam_pos, zoom, view_size)

	func _draw_target_indicator(
			target: Node2D,
			label_text: String,
			color: Color,
			cam_pos: Vector2,
			zoom: Vector2,
			view_size: Vector2
		) -> void:
		if target == null or not is_instance_valid(target):
			return
		var screen_pos := (target.global_position - cam_pos) * zoom + view_size * 0.5
		var margin := 68.0
		if screen_pos.x >= margin and screen_pos.x <= view_size.x - margin and screen_pos.y >= margin and screen_pos.y <= view_size.y - margin:
			return
		var dir := (target.global_position - cam_pos).normalized()
		if dir.length_squared() < 0.0001:
			return
		var half := view_size * 0.5 - Vector2(margin, margin)
		var sx := half.x / maxf(absf(dir.x), 0.0001)
		var sy := half.y / maxf(absf(dir.y), 0.0001)
		var edge := view_size * 0.5 + dir * minf(sx, sy)
		var tip := edge + dir * 16.0
		var perp := Vector2(-dir.y, dir.x)
		var pts := PackedVector2Array([tip, edge - dir * 8.0 + perp * 10.0, edge - dir * 8.0 - perp * 10.0])
		draw_colored_polygon(pts, color)
		var dist_m := int(round(_owner_ground._player.global_position.distance_to(target.global_position) * 0.1))
		draw_string(UI_FONT, edge + Vector2(-52.0, 28.0), "%s %dm" % [label_text, dist_m], HORIZONTAL_ALIGNMENT_CENTER, 120.0, 16, color)
