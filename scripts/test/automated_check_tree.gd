extends SceneTree

## 显式结束入口，保留原成功/失败码；strict native故障仍直接quit(2)，不改错误语义。
var _check_finishing: bool = false
var _check_exit_code: int = 0

func finish_check(exit_code: int = 0) -> void:
	if _check_exit_code == 0:
		_check_exit_code = exit_code
	if _check_finishing:
		return
	_check_finishing = true
	var cleaned := await RuntimeCleanup.cleanup_tree(self)
	if not cleaned and _check_exit_code == 0:
		_check_exit_code = 1
	quit(_check_exit_code)
