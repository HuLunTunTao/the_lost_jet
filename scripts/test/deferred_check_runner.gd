extends SceneTree

## 延后加载 SceneTree 验收脚本，让自动加载单例先注册；避免旧 HUD 类型提前解析 Global。
func _initialize() -> void:
	_launch.call_deferred()


func _launch() -> void:
	var path := OS.get_environment("CPP_DRAW_TEST_SCRIPT")
	var script := load(path) as Script
	if script == null or not script.can_instantiate():
		printerr("deferred_check_runner: cannot load %s" % path)
		quit(2)
		return
	set_script(script)
	call("_initialize")
