class_name CandleSeries
extends RefCounted

## 每层保存完整的 2^k 根蜡烛的最高和最低价。开收价直接取区间两端。
## 追加时只合并刚刚填满的块，移动视口无需重建历史索引。
var _opens := PackedFloat64Array()
var _closes := PackedFloat64Array()
var _highs: Array[PackedFloat64Array] = []
var _lows: Array[PackedFloat64Array] = []
var _events := PackedInt64Array()
var _messages := PackedStringArray()

func size() -> int:
	return _opens.size()

func _valid(bar: Dictionary) -> bool:
	for key in ["open", "high", "low", "close"]:
		var value: Variant = bar.get(key)
		if typeof(value) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(float(value)):
			return false
	return bar.low <= minf(bar.open, bar.close) and bar.high >= maxf(bar.open, bar.close)

func append(bar: Dictionary) -> bool:
	if not _valid(bar):
		return false
	_opens.append(bar.open)
	_closes.append(bar.close)
	_write_tail(bar)
	return true

func replace_last(bar: Dictionary) -> bool:
	if size() == 0 or not _valid(bar):
		return false
	_opens[-1] = bar.open
	_closes[-1] = bar.close
	if not _events.is_empty() and _events[-1] == size() - 1:
		_events.resize(_events.size() - 1)
		_messages.resize(_messages.size() - 1)
	_write_tail(bar)
	return true

func _write_tail(bar: Dictionary) -> void:
	var count := size()
	var message := String(bar.get("event", ""))
	if not message.is_empty():
		_events.append(count - 1)
		_messages.append(message)
	var hi: float = bar.high
	var lo: float = bar.low
	var level := 0
	while count > 0:
		if level == _highs.size():
			_highs.append(PackedFloat64Array())
			_lows.append(PackedFloat64Array())
		if _highs[level].size() < count:
			_highs[level].append(hi)
			_lows[level].append(lo)
		else:
			_highs[level][count - 1] = hi
			_lows[level][count - 1] = lo
		if count & 1:
			break
		hi = maxf(hi, _highs[level][count - 2])
		lo = minf(lo, _lows[level][count - 2])
		count >>= 1
		level += 1

## 半开区间 [first, end)。未对齐的两端分解为完整块，不混入屏幕外价格。
func aggregate(first: int, end: int) -> Dictionary:
	if first < 0 or end <= first or end > size():
		return {}
	var hi := -INF
	var lo := INF
	var left := first
	var right := end
	var level := 0
	while left < right:
		if left & 1:
			hi = maxf(hi, _highs[level][left])
			lo = minf(lo, _lows[level][left])
			left += 1
		if right & 1:
			right -= 1
			hi = maxf(hi, _highs[level][right])
			lo = minf(lo, _lows[level][right])
		left >>= 1
		right >>= 1
		level += 1
	var start_event := _events.bsearch(first)
	var stop_event := _events.bsearch(end)
	return {"first":first, "end":end, "open":_opens[first], "close":_closes[end-1],
		"high":hi, "low":lo, "event_count":stop_event - start_event,
		"event":_messages[stop_event-1] if stop_event > start_event else ""}

func previous_event(before: int) -> int:
	var i := _events.bsearch(before) - 1
	return _events[i] if i >= 0 else -1

func next_event(after: int) -> int:
	var i := _events.bsearch(after, false)
	return _events[i] if i < _events.size() else -1
