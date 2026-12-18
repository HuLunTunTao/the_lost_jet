extends Node

const start_scene = preload("res://scene/ui/page/start_page.tscn")

var multiplayer_scene = preload("res://scene/ground/multiplayer_ground.tscn")

var multiplayer_connect_page=preload("res://scene/ui/page/multiplayer_connect_page.tscn")

const RECRUITMENT_GROUND: PackedScene = preload("res://scene/ground/recruitment_ground.tscn")
const GRAVITY_WELL_GROUND: PackedScene = preload("res://scene/ground/gravity_well_ground.tscn")
const STATION_INTERIOR: PackedScene = preload("res://scene/ground/station_interior.tscn")

var _quit_requested: bool = false

func _ready() -> void:
	# 窗口关闭也走收尾，不能让默认立即quit跳过脱树对象池和音频退休队列。
	get_tree().auto_accept_quit = false

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		request_quit()

func request_quit(exit_code: int = 0) -> void:
	if _quit_requested:
		return
	_quit_requested = true
	var tree := get_tree()
	# 保留等待协程的owner到quit；其余节点由共用流程删除。
	var cleaned := await RuntimeCleanup.cleanup_tree(tree, self)
	tree.quit(exit_code if cleaned or exit_code != 0 else 1)

func change_scene(scene_name: String) -> Error:
	if scene_name == "gravity_well_ground":
		return change_world_scene(RpgSession.ensure_state().current_well_id)
	return _change_named_scene(scene_name)


func change_world_scene(well_id: StringName, universe: UniverseState = null) -> Error:
	if not universe: universe = RpgSession.ensure_state()
	if not universe.get_well(well_id): return ERR_DOES_NOT_EXIST
	var source := RpgCatalog.scene_path_for(well_id)
	var packed := GRAVITY_WELL_GROUND
	if not source.is_empty():
		packed = load(source) as PackedScene
		if not packed: return ERR_CANT_OPEN
	var instance := packed.instantiate()
	if not instance: return ERR_CANT_CREATE
	var ground := instance as GravityWellGround
	if not ground or (not source.is_empty() and (not ground.initial_config or ground.initial_config.well_id != well_id)):
		instance.free()
		push_error("重力井场景和目标不符: %s (%s)" % [source,well_id])
		return ERR_INVALID_DATA
	var result := get_tree().change_scene_to_node(instance)
	if result != OK: instance.free()
	return result


func _change_named_scene(scene_name: String) -> Error:
	var scene_to_load
	match scene_name:
		"start_page":
			scene_to_load=start_scene
		"multiplayer_scene":
			scene_to_load=multiplayer_scene
		"multiplayer_connect_page":
			scene_to_load=multiplayer_connect_page
		"recruitment_ground":
			scene_to_load=RECRUITMENT_GROUND
		"station_interior":
			scene_to_load=STATION_INTERIOR

	if scene_to_load == null: return ERR_DOES_NOT_EXIST
	return get_tree().change_scene_to_packed(scene_to_load)
