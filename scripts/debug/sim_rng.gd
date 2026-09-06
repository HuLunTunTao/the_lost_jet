class_name SimRng
extends RefCounted

## 可锁定的独立随机流。未锁定时每条流各自 randomize，互不影响。
## 锁定后由 master seed + 流名派生，覆盖波次、NPC 相位、瞄准扰动、视觉随机。

static var locked: bool = false
static var master_seed: int = 0
static var _streams: Dictionary = {}


static func lock_to(seed: int) -> void:
	locked = true
	master_seed = seed
	_streams.clear()


static func unlock() -> void:
	locked = false
	master_seed = 0
	_streams.clear()


static func stream(stream_name: String) -> RandomNumberGenerator:
	if _streams.has(stream_name):
		return _streams[stream_name] as RandomNumberGenerator
	var rng := RandomNumberGenerator.new()
	if locked:
		rng.seed = seed_for(stream_name)
	else:
		rng.randomize()
	_streams[stream_name] = rng
	return rng


static func seed_for(stream_name: String) -> int:
	var h := hash("%d:%s" % [master_seed, stream_name])
	if h == 0:
		return 1
	return h
