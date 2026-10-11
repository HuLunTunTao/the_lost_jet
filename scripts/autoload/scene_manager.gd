extends Node

const start_scene = preload("res://scene/ui/page/start_page.tscn")

var base_scene = preload("res://scene/ground/base_scene.tscn")

var rock_scene = preload("res://scene/ground/rock_scene.tscn")

var multiplayer_scene = preload("res://scene/ground/multiplayer_ground.tscn")

var multiplayer_connect_page=preload("res://scene/ui/page/multiplayer_connect_page.tscn")

const RECRUITMENT_GROUND: PackedScene = preload("res://scene/ground/recruitment_ground.tscn")
const SPACE_SHOWCASE_TEST: PackedScene = preload("res://scene/test/space_showcase_test.tscn")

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

func change_scene(scene_name:String) ->void:
	var scene_to_load
	match scene_name:
		"start_page":
			scene_to_load=start_scene
		"base_scene":
			scene_to_load=base_scene	
		"rock_scene":
			scene_to_load=rock_scene
		"multiplayer_scene":
			scene_to_load=multiplayer_scene
		"multiplayer_connect_page":
			scene_to_load=multiplayer_connect_page
		"recruitment_ground":
			scene_to_load=RECRUITMENT_GROUND
		"space_showcase_test":
			scene_to_load=SPACE_SHOWCASE_TEST

	if scene_to_load != null :
		get_tree().change_scene_to_packed(scene_to_load)
		scene_init(scene_name)

func scene_init(scene_name:String):
	match scene_name:
		"start_page":
			pass
		"base_scene":
			pass
		"rock_scene":
			pass
		"multiplayer_scene":
			pass
		"multiplayer_connect_page":
			pass
