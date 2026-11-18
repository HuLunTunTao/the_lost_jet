class_name CombatPlatform
extends RefCounted

## 所有平台的战斗计算只走原生扩展。类不存在就是失败，不按平台改走脚本。


static func missing_native(native_class: StringName) -> bool:
	return not ClassDB.class_exists(native_class)
