extends RefCounted

## 失败写入列表并 push_error，调用方再以非 0 退出。
## 不用引擎 assert()：headless 调试宿主会停在调试器里，进程不退出，不能当门禁。


static func keep(condition: bool, message: String, failures: PackedStringArray) -> void:
	if condition:
		return
	failures.append(message)
	push_error(message)
