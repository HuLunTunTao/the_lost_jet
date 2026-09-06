class_name PerfProbe
extends RefCounted

## 可选累计计时与计数。正式游玩保持关闭。
## enabled：细粒度计时（正式帧时运行应关闭）。
## count_enabled：负载计数（分配、查询、峰值），成本远低于计时。

static var enabled: bool = false
static var count_enabled: bool = false
const MAX_SAMPLES_PER_BUCKET := 4096
static var _sum_usec: Dictionary = {}
static var _count: Dictionary = {}
static var _samples: Dictionary = {}
static var _counters: Dictionary = {}
static var _peaks: Dictionary = {}
static var _sample_rng := RandomNumberGenerator.new()


static func reset() -> void:
	_sum_usec.clear()
	_count.clear()
	_samples.clear()
	_counters.clear()
	_peaks.clear()
	_sample_rng.seed = 0x5EEDCAFE


static func begin() -> int:
	if not enabled:
		return 0
	return Time.get_ticks_usec()


static func end(bucket: StringName, started_usec: int) -> void:
	if not enabled:
		return
	var elapsed := Time.get_ticks_usec() - started_usec
	_sum_usec[bucket] = int(_sum_usec.get(bucket, 0)) + elapsed
	_count[bucket] = int(_count.get(bucket, 0)) + 1
	if not _samples.has(bucket):
		_samples[bucket] = []
	var samples := _samples[bucket] as Array
	if samples.size() < MAX_SAMPLES_PER_BUCKET:
		samples.append(float(elapsed))
		return
	# 固定容量的 reservoir sampling，避免长压测因探针本身分配海量样本而失真。
	var sample_index := _sample_rng.randi_range(0, int(_count[bucket]) - 1)
	if sample_index < MAX_SAMPLES_PER_BUCKET:
		samples[sample_index] = float(elapsed)


static func bump(bucket: StringName, n: int = 1) -> void:
	if not count_enabled and not enabled:
		return
	_counters[bucket] = int(_counters.get(bucket, 0)) + n


static func note_peak(bucket: StringName, value: float) -> void:
	if not count_enabled and not enabled:
		return
	_peaks[bucket] = maxf(float(_peaks.get(bucket, 0.0)), value)


static func report_line() -> String:
	var keys: Array = _sum_usec.keys()
	keys.sort()
	var parts: PackedStringArray = []
	for key in keys:
		var n: int = int(_count.get(key, 0))
		var avg := 0.0
		if n > 0:
			avg = float(_sum_usec[key]) / float(n)
		parts.append("%s:n=%d,avg_us=%.1f,p95_us=%.1f" % [String(key), n, avg, _p95(key)])
	return ";".join(parts)


static func counters_line() -> String:
	var keys: Array = _counters.keys()
	keys.sort()
	var parts: PackedStringArray = []
	for key in keys:
		parts.append("%s=%d" % [String(key), int(_counters[key])])
	var peak_keys: Array = _peaks.keys()
	peak_keys.sort()
	for key in peak_keys:
		parts.append("peak_%s=%.3f" % [String(key), float(_peaks[key])])
	return ";".join(parts)


static func to_dict() -> Dictionary:
	var timing := {}
	for key in _sum_usec.keys():
		var n: int = int(_count.get(key, 0))
		var avg := 0.0
		if n > 0:
			avg = float(_sum_usec[key]) / float(n)
		timing[String(key)] = {"n": n, "avg_us": avg, "p95_us": _p95(key), "sum_us": int(_sum_usec[key])}
	var counters := {}
	for key in _counters.keys():
		counters[String(key)] = int(_counters[key])
	var peaks := {}
	for key in _peaks.keys():
		peaks[String(key)] = float(_peaks[key])
	return {"timing": timing, "counters": counters, "peaks": peaks}


static func _p95(bucket: StringName) -> float:
	if not _samples.has(bucket):
		return 0.0
	var copy: Array = (_samples[bucket] as Array).duplicate()
	if copy.is_empty():
		return 0.0
	copy.sort()
	var index := clampi(int(floor(float(copy.size() - 1) * 0.95)), 0, copy.size() - 1)
	return float(copy[index])
