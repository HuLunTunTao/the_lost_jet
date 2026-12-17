class_name RpgCatalog
extends RefCounted

## 首版 MVP 静态内容目录（3 重力井、大宗商品、武器商店、舰体目录、僚机与首版任务）。
## 全部按调用构造新鲜副本，避免在静态变量上持有 Resource 引发退出泄漏。

const SHIP_FIGHTER_SCENE_PATH := "res://scene/entity/ship/ship.tscn"
const SHIP_CRUISER_SCENE_PATH := "res://scene/entity/ship/battlecruiser_ship.tscn"
const LASER_WEAPON_SCENE_PATH := "res://scene/entity/ship/laser_weapon.tscn"
const MELEE_WEAPON_SCENE_PATH := "res://scene/entity/ship/melee_weapon.tscn"
const FIGHTER_FRAMES_PATH := "res://resource/double_plane_sprite_frame/blue_plane_sprite_frame.tres"
const CRUISER_FRAMES_PATH := "res://resource/sprite/ship/klaed/battlecruiser_hull_frames.tres"
const STATION_GIRL_SHEET_PATH := "res://resource/sprite/rpg/station_girl_sheet.png"


static func build_commodities() -> Dictionary:
	var items: Dictionary = {}
	var list: Array[CommodityDef] = [
		CommodityDef.make(
			&"red_iron_ore",
			"赤铁矿锭",
			"赤铁矿带大批量粗炼的工业原料，启明港船厂常年缺货。",
			95,
			1,
			&"mineral"
		),
		CommodityDef.make(
			&"fusion_cell",
			"廉价聚变电池",
			"标称寿命十年的清仓电池，创业团队最爱的降本增效神器。",
			140,
			1,
			&"energy"
		),
		CommodityDef.make(
			&"compute_chip",
			"星网算力芯片",
			"启明港科技园过剩的 AI 加速卡，矿区自动化钻机抢着要。",
			230,
			1,
			&"tech"
		),
		CommodityDef.make(
			&"synth_milk_tea",
			"合规合成奶茶原浆",
			"空间站社畜续命硬通货，在碎星边缘黑市能卖出离谱高价。",
			175,
			1,
			&"luxury"
		),
	]
	for item in list:
		items[item.id] = item
	return items


static func build_gravity_wells() -> Dictionary:
	var wells: Dictionary = {}

	var qiming := GravityWellDef.new()
	qiming.well_id = &"qiming_hub"
	qiming.display_name = "启明港"
	qiming.subtitle = "商业与创业枢纽 · 安全区"
	qiming.map_planet = preload("res://resource/ui/starmap/qiming.png")
	qiming.map_icon = preload("res://resource/sprite/station/space_station.png")
	qiming.map_position = Vector2(240.0, 260.0)
	qiming.connected_wells = [&"red_iron_belt", &"shattered_rim"]
	qiming.danger_level = 0
	qiming.station_id = &"qiming_station"
	qiming.station_name = "启明综合空间站"
	qiming.has_walkable_interior = true
	qiming.station_company_id = &"qiming_commerce"
	qiming.pirate_count = 0
	qiming.patrol_count = 2
	qiming.ambient_tint = Color(0.008, 0.027, 0.075, 1.0)
	qiming.port_greeting = "欢迎回到启明港，泊位费已自动从信用点免收（试用期）。"
	wells[qiming.well_id] = qiming

	var red_iron := GravityWellDef.new()
	red_iron.well_id = &"red_iron_belt"
	red_iron.display_name = "赤铁矿带"
	red_iron.subtitle = "工业原料产地 · 中危区"
	red_iron.map_planet = preload("res://resource/ui/starmap/iron.png")
	red_iron.map_position = Vector2(560.0, 145.0)
	red_iron.connected_wells = [&"qiming_hub", &"shattered_rim"]
	red_iron.danger_level = 1
	red_iron.station_id = &"red_iron_station"
	red_iron.station_name = "赤铁 7 号矿业平台"
	red_iron.has_walkable_interior = false
	red_iron.station_company_id = &"red_iron_mining"
	red_iron.pirate_count = 1
	red_iron.patrol_count = 1
	red_iron.ambient_tint = Color(0.075, 0.022, 0.010, 1.0)
	red_iron.nebula.enabled = true
	red_iron.nebula.tint = Color("#ff884a")
	red_iron.nebula.strength = 0.42
	red_iron.nebula.cloud_scale = 1.15
	red_iron.planet_offset = Vector2(1150.0, 700.0)
	red_iron.planet_diameter = 1900.0
	red_iron.planet_abyss = Color(0.12, 0.035, 0.025)
	red_iron.planet_ocean = Color(0.30, 0.08, 0.035)
	red_iron.planet_coast = Color(0.55, 0.18, 0.065)
	red_iron.planet_land = Color(0.72, 0.32, 0.12)
	red_iron.planet_highland = Color(0.86, 0.56, 0.30)
	red_iron.planet_atmosphere = Color(0.85, 0.32, 0.12, 0.7)
	red_iron.planet_cloud_cover = 0.05
	red_iron.star_offset = Vector2(-1800.0, -850.0)
	red_iron.star_position = Vector2(450.0, 700.0)
	red_iron.star_diameter = 520.0
	red_iron.star_dark = Color(0.72, 0.055, 0.015)
	red_iron.star_mid = Color(1.0, 0.24, 0.025)
	red_iron.star_bright = Color(1.0, 0.67, 0.18)
	red_iron.star_glow = Color(1.0, 0.25, 0.04)
	red_iron.star_corona = Color(0.85, 0.08, 0.015)
	red_iron.star_noise_scale = 1.8
	red_iron.star_color_bands = 4.0
	red_iron.port_greeting = "赤铁 7 号装卸港在线：矿石与电池现货打折，请勿在装卸区试射激光。"
	wells[red_iron.well_id] = red_iron

	var shattered := GravityWellDef.new()
	shattered.well_id = &"shattered_rim"
	shattered.display_name = "碎星边缘"
	shattered.subtitle = "法外灰色空域 · 高危战斗场"
	shattered.map_planet = preload("res://resource/ui/starmap/rim.png")
	shattered.map_position = Vector2(610.0, 385.0)
	shattered.connected_wells = [&"qiming_hub", &"red_iron_belt"]
	shattered.danger_level = 2
	shattered.station_id = &"shattered_outpost"
	shattered.station_name = "碎星废弃接驳站（黑市）"
	shattered.has_walkable_interior = false
	shattered.station_company_id = &"shattered_freeport"
	shattered.pirate_count = 3
	shattered.patrol_count = 0
	shattered.ambient_tint = Color(0.045, 0.012, 0.075, 1.0)
	shattered.nebula.enabled = true
	shattered.nebula.tint = Color("#9674ff")
	shattered.nebula.strength = 0.58
	shattered.nebula.cloud_scale = 0.8
	shattered.planet_offset = Vector2(200.0, -1200.0)
	shattered.planet_diameter = 3300.0
	shattered.planet_abyss = Color(0.035, 0.025, 0.10)
	shattered.planet_ocean = Color(0.12, 0.07, 0.23)
	shattered.planet_coast = Color(0.28, 0.16, 0.38)
	shattered.planet_land = Color(0.43, 0.32, 0.48)
	shattered.planet_highland = Color(0.68, 0.60, 0.70)
	shattered.planet_atmosphere = Color(0.57, 0.32, 0.80, 0.65)
	shattered.planet_cloud_cover = 0.12
	shattered.star_offset = Vector2(1900.0, 1100.0)
	shattered.star_position = Vector2(-500.0, -200.0)
	shattered.star_diameter = 240.0
	shattered.star_dark = Color(0.08, 0.18, 0.70)
	shattered.star_mid = Color(0.25, 0.52, 1.0)
	shattered.star_bright = Color(0.78, 0.92, 1.0)
	shattered.star_glow = Color(0.30, 0.50, 1.0)
	shattered.star_corona = Color(0.38, 0.25, 0.95)
	shattered.star_noise_scale = 0.65
	shattered.star_color_bands = 8.0
	shattered.port_greeting = "非登记频道接通：不问来路，只收信用点。奶茶原浆这里按克算。"
	wells[shattered.well_id] = shattered

	return wells


static func build_markets(commodities: Dictionary, wells: Dictionary) -> Dictionary:
	var markets: Dictionary = {}

	var qiming_m := StationMarketState.new()
	qiming_m.station_id = &"qiming_station"
	qiming_m.station_name = (wells[&"qiming_hub"] as GravityWellDef).station_name
	qiming_m.company_id = &"qiming_commerce"
	qiming_m.configure_entry(&"red_iron_ore", commodities[&"red_iron_ore"].base_price, 6, 18, 1.15)
	qiming_m.configure_entry(&"fusion_cell", commodities[&"fusion_cell"].base_price, 5, 16, 1.18)
	qiming_m.configure_entry(&"compute_chip", commodities[&"compute_chip"].base_price, 26, 14, 0.85)
	qiming_m.configure_entry(&"synth_milk_tea", commodities[&"synth_milk_tea"].base_price, 22, 14, 0.88)
	markets[qiming_m.station_id] = qiming_m

	var iron_m := StationMarketState.new()
	iron_m.station_id = &"red_iron_station"
	iron_m.station_name = (wells[&"red_iron_belt"] as GravityWellDef).station_name
	iron_m.company_id = &"red_iron_mining"
	iron_m.configure_entry(&"red_iron_ore", commodities[&"red_iron_ore"].base_price, 24, 14, 0.86)
	iron_m.configure_entry(&"fusion_cell", commodities[&"fusion_cell"].base_price, 22, 14, 0.88)
	iron_m.configure_entry(&"compute_chip", commodities[&"compute_chip"].base_price, 5, 16, 1.18)
	iron_m.configure_entry(&"synth_milk_tea", commodities[&"synth_milk_tea"].base_price, 9, 14, 1.05)
	markets[iron_m.station_id] = iron_m

	var rim_m := StationMarketState.new()
	rim_m.station_id = &"shattered_outpost"
	rim_m.station_name = (wells[&"shattered_rim"] as GravityWellDef).station_name
	rim_m.company_id = &"shattered_freeport"
	rim_m.configure_entry(&"red_iron_ore", commodities[&"red_iron_ore"].base_price, 12, 14, 1.0)
	rim_m.configure_entry(&"fusion_cell", commodities[&"fusion_cell"].base_price, 10, 14, 1.05)
	rim_m.configure_entry(&"compute_chip", commodities[&"compute_chip"].base_price, 7, 16, 1.12)
	rim_m.configure_entry(&"synth_milk_tea", commodities[&"synth_milk_tea"].base_price, 3, 16, 1.28)
	markets[rim_m.station_id] = rim_m

	return markets


static func build_ship_catalog() -> Dictionary:
	return {
		&"starter_fighter": {
			"id": &"starter_fighter",
			"name": "二手苍隼战机",
			"scene_path": SHIP_FIGHTER_SCENE_PATH,
			"frames_path": FIGHTER_FRAMES_PATH,
			"price": 0,
			"cargo_capacity": 20,
			"accepted_sizes": [WeaponLoadout.Size.LIGHT, WeaponLoadout.Size.MEDIUM],
			"summary": "大厂 N+1 赔偿金购入的轻型战机。四槽接受轻/中型武器，灵活好上手。",
		},
		&"battlecruiser": {
			"id": &"battlecruiser",
			"name": "星穹战列巡洋舰",
			"scene_path": SHIP_CRUISER_SCENE_PATH,
			"frames_path": CRUISER_FRAMES_PATH,
			"price": 3200,
			"cargo_capacity": 45,
			"accepted_sizes": [WeaponLoadout.Size.MEDIUM, WeaponLoadout.Size.HEAVY],
			"summary": "重装火力平台与大货舱。四槽接受中/重型武器，可挂载重型轨道炮。",
		},
	}


static func make_initial_loadout(ship_id: StringName) -> ShipLoadout:
	if ship_id == &"battlecruiser":
		var cruiser_disk := load("res://resource/ship/battlecruiser_loadout.tres") as ShipLoadout
		if cruiser_disk != null:
			var copied := cruiser_disk.duplicate(true) as ShipLoadout
			copied.hp_max = 1800
			copied.shield_max = 260.0
			return copied
	var fighter := ShipLoadout.make_default()
	fighter.hp_max = 800
	fighter.shield_max = 180.0
	return fighter


static func build_weapon_shop() -> Array[Dictionary]:
	var laser_scene := load(LASER_WEAPON_SCENE_PATH) as PackedScene
	var melee_scene := load(MELEE_WEAPON_SCENE_PATH) as PackedScene

	var rapid_gun := WeaponLoadout.new()
	rapid_gun.kind = WeaponLoadout.Kind.PROJECTILE
	rapid_gun.damage_type = CombatDamage.Type.KINETIC
	rapid_gun.size = WeaponLoadout.Size.LIGHT
	rapid_gun.display_name = "轻型速射机炮"
	rapid_gun.max_ammo = 60
	rapid_gun.ammo_cost = 1
	rapid_gun.ammo_regen_per_sec = 2.4
	rapid_gun.damage = 28
	rapid_gun.cooldown = 0.18
	rapid_gun.bullet_speed = 760
	rapid_gun.color = Color(0.45, 0.92, 1.0, 1.0)

	var ap_cannon := WeaponLoadout.new()
	ap_cannon.kind = WeaponLoadout.Kind.PROJECTILE
	ap_cannon.damage_type = CombatDamage.Type.KINETIC
	ap_cannon.size = WeaponLoadout.Size.LIGHT
	ap_cannon.display_name = "轻型穿甲重弹"
	ap_cannon.max_ammo = 36
	ap_cannon.ammo_cost = 1
	ap_cannon.ammo_regen_per_sec = 1.2
	ap_cannon.damage = 58
	ap_cannon.cooldown = 0.42
	ap_cannon.bullet_speed = 820
	ap_cannon.color = Color(1.0, 0.72, 0.25, 1.0)

	var overclock_laser := WeaponLoadout.new()
	overclock_laser.kind = WeaponLoadout.Kind.LASER
	overclock_laser.damage_type = CombatDamage.Type.ENERGY
	overclock_laser.size = WeaponLoadout.Size.MEDIUM
	overclock_laser.weapon_scene = laser_scene
	overclock_laser.display_name = "中型过载激光"
	overclock_laser.max_ammo = 100
	overclock_laser.ammo_cost = 8
	overclock_laser.ammo_regen_per_sec = 1.8
	overclock_laser.damage = 380
	overclock_laser.cooldown = 1.4
	overclock_laser.color = Color(0.25, 0.85, 1.0, 1.0)
	overclock_laser.preferred_range = 300.0
	overclock_laser.max_range = 1400.0

	var arc_ring := WeaponLoadout.new()
	arc_ring.kind = WeaponLoadout.Kind.MELEE
	arc_ring.damage_type = CombatDamage.Type.ENERGY
	arc_ring.size = WeaponLoadout.Size.MEDIUM
	arc_ring.weapon_scene = melee_scene
	arc_ring.display_name = "中型高压电弧环"
	arc_ring.max_ammo = 20
	arc_ring.ammo_cost = 1
	arc_ring.ammo_regen_per_sec = 0.45
	arc_ring.damage = 145
	arc_ring.cooldown = 0.9
	arc_ring.color = Color(0.35, 1.0, 0.65, 1.0)
	arc_ring.preferred_range = 0.0
	arc_ring.max_range = 0.0

	var heavy_railgun := WeaponLoadout.new()
	heavy_railgun.kind = WeaponLoadout.Kind.PROJECTILE
	heavy_railgun.damage_type = CombatDamage.Type.KINETIC
	heavy_railgun.size = WeaponLoadout.Size.HEAVY
	heavy_railgun.display_name = "重型轨道主炮"
	heavy_railgun.max_ammo = 32
	heavy_railgun.ammo_cost = 1
	heavy_railgun.ammo_regen_per_sec = 1.0
	heavy_railgun.damage = 135
	heavy_railgun.cooldown = 0.55
	heavy_railgun.bullet_speed = 980
	heavy_railgun.color = Color(1.0, 0.92, 0.3, 1.0)
	heavy_railgun.preferred_range = 700.0
	heavy_railgun.max_range = 1300.0

	return [
		{
			"id": &"rapid_gun",
			"price": 420,
			"loadout": rapid_gun,
			"summary": "轻型动能 · 高射速压制",
		},
		{
			"id": &"ap_cannon",
			"price": 520,
			"loadout": ap_cannon,
			"summary": "轻型动能 · 高单发穿透",
		},
		{
			"id": &"overclock_laser",
			"price": 780,
			"loadout": overclock_laser,
			"summary": "中型能量 · 高 DPS 聚焦光束",
		},
		{
			"id": &"arc_ring",
			"price": 660,
			"loadout": arc_ring,
			"summary": "中型能量 · 贴身清杂电弧",
		},
		{
			"id": &"heavy_railgun",
			"price": 1150,
			"loadout": heavy_railgun,
			"summary": "重型动能 · 仅巡洋舰硬点可装",
		},
	]


static func build_wingmate_catalog() -> Dictionary:
	return {
		&"bailu": {
			"id": &"bailu",
			"name": "小蓝",
			"title": "前大厂测试机师 · 负债僚机",
			"hire_cost": 300,
			"tint": Color(0.62, 0.88, 1.0, 1.0),
			"summary": "被星际大厂优化后背着船贷兼职护航。火力靠谱，绝不白干。",
		},
	}


static func build_quests() -> Dictionary:
	var quests: Dictionary = {}

	var q_cells := RpgQuestState.new()
	q_cells.quest_id = &"quest_startup_cells"
	q_cells.title = "小明的种子轮电池"
	q_cells.description = "从赤铁矿带采购 4 组「廉价聚变电池」带回启明港交给创业少女小明。"
	q_cells.giver_npc_id = &"npc_xingjian"
	q_cells.target = 4
	q_cells.reward_credits = 950
	q_cells.reward_note = "获得 950 信用点 + 「星见动力」原始股凭证"
	quests[q_cells.quest_id] = q_cells

	var q_pirates := RpgQuestState.new()
	q_pirates.quest_id = &"quest_rim_pirates"
	q_pirates.title = "清理碎星边缘劫掠者"
	q_pirates.description = "前往碎星边缘击毁 3 艘海盗舰，回启明港酒馆向小方交付赏金。"
	q_pirates.giver_npc_id = &"npc_ajiu"
	q_pirates.target = 3
	q_pirates.reward_credits = 1400
	q_pirates.reward_note = "获得 1,400 信用点"
	quests[q_pirates.quest_id] = q_pirates

	return quests


static func size_label(size: WeaponLoadout.Size) -> String:
	match size:
		WeaponLoadout.Size.LIGHT:
			return "轻型"
		WeaponLoadout.Size.MEDIUM:
			return "中型"
		WeaponLoadout.Size.HEAVY:
			return "重型"
		WeaponLoadout.Size.SUPER_HEAVY:
			return "超重"
		_:
			return "未知"


static func kind_label(kind: WeaponLoadout.Kind) -> String:
	match kind:
		WeaponLoadout.Kind.PROJECTILE:
			return "弹体"
		WeaponLoadout.Kind.LASER:
			return "激光"
		WeaponLoadout.Kind.MELEE:
			return "近战"
		_:
			return "未知"
