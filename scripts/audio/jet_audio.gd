class_name JetAudio
extends RefCounted

## 全局限流推进嗡鸣 + 熄火 one-shot。飞船共用，避免每舰挂 AudioStreamPlayer。

const JET_STREAM: AudioStream = preload("res://resource/sound/jet.ogg")
const SHUT_STREAM: AudioStream = preload("res://resource/sound/shut_down.mp3")
const JET_HUM_BASE_DB := -35.066
const SHUT_VOLUME_DB := -27.31

static var _hum: AudioStreamPlayer
static var _shut: AudioStreamPlayer
static var _thrust_count: int = 0
static var _owner_thrusting: Dictionary = {}
static var _hum_ensure_pending: bool = false
static var _shutting_down: bool = false
static var _retiring_playbacks: Array[WeakRef] = []


static func sync_thrust(owner: Node, on: bool) -> void:
	if _shutting_down or not is_instance_valid(owner):
		return
	var id := owner.get_instance_id()
	var was: bool = _owner_thrusting.get(id, false)
	if was == on:
		return
	if on:
		_owner_thrusting[id] = true
		_thrust_count += 1
	else:
		_owner_thrusting.erase(id)
		_thrust_count = maxi(0, _thrust_count - 1)
	_update_hum(owner)


static func release_owner(owner: Node) -> void:
	if not is_instance_valid(owner):
		return
	var id := owner.get_instance_id()
	if not _owner_thrusting.get(id, false):
		return
	_owner_thrusting.erase(id)
	_thrust_count = maxi(0, _thrust_count - 1)
	# 离树时场景树处于 locked 状态，延后更新避免 add_child / play 报错。
	_deferred_update_hum.call_deferred()


static func play_shut_down() -> void:
	if not _ensure_shut():
		return
	if _shut.playing:
		_shut.stop()
	_shut.play()


static func stop_shut_down() -> void:
	if is_instance_valid(_shut) and _shut.playing:
		_track_playback(_shut)
		_shut.stop()


static func is_shut_down_playing() -> bool:
	return is_instance_valid(_shut) and _shut.playing


static func stop_all() -> void:
	_thrust_count = 0
	_owner_thrusting.clear()
	_teardown_hum()
	stop_shut_down()


static func begin_session() -> void:
	_shutting_down = false


static func shutdown() -> void:
	# 先关闭创建入口，防止离树回调/延迟 add_child 在退出期间重新开启播放。
	_shutting_down = true
	stop_all()
	if is_instance_valid(_shut):
		var player := _shut
		_shut = null
		_track_playback(player)
		player.stop()
		player.stream = null
		# During SceneTree shutdown a player may already have exited
		# while still owned by a parent that cannot remove children yet.
		if player.get_parent():
			player.queue_free()
		else:
			player.free()


static func pending_retirements() -> int:
	for i in range(_retiring_playbacks.size() - 1, -1, -1):
		if _retiring_playbacks[i].get_ref() == null:
			_retiring_playbacks.remove_at(i)
	return _retiring_playbacks.size()


static func _track_playback(player: AudioStreamPlayer) -> void:
	pending_retirements()
	if player.has_stream_playback():
		# 不持有强引用；以实际播放对象消失确认音频线程和主循环已完成回收。
		_retiring_playbacks.append(weakref(player.get_stream_playback()))


static func _deferred_update_hum() -> void:
	_update_hum(null)


static func _update_hum(owner: Node) -> void:
	if _shutting_down:
		return
	if _thrust_count <= 0:
		_teardown_hum()
		return
	if not _ensure_hum(owner):
		return
	if not is_instance_valid(_hum) or not _hum.is_inside_tree():
		return
	_hum.volume_db = JET_HUM_BASE_DB + 10.0 * log(float(_thrust_count)) / log(10.0)
	if not _hum.playing:
		_hum.play()


static func _teardown_hum() -> void:
	_hum_ensure_pending = false
	if not is_instance_valid(_hum):
		_hum = null
		return
	var hum := _hum
	_hum = null
	_track_playback(hum)
	hum.stop()
	hum.stream = null
	if hum.get_parent():
		hum.queue_free()
	else:
		hum.free()


static func _ensure_hum(owner: Node) -> bool:
	if _shutting_down:
		return false
	if is_instance_valid(owner) and (owner.is_queued_for_deletion() or not owner.is_inside_tree()):
		owner = null
	if is_instance_valid(_hum) and _hum.is_inside_tree():
		return true
	if _hum_ensure_pending:
		return false
	_teardown_hum()
	var tree := _scene_tree(owner)
	if tree == null or not is_instance_valid(tree.root):
		return false
	_hum = AudioStreamPlayer.new()
	_hum.stream = JET_STREAM
	_hum.volume_db = JET_HUM_BASE_DB
	_hum_ensure_pending = true
	_hum.tree_entered.connect(_on_hum_tree_entered, CONNECT_ONE_SHOT)
	_attach_hum.call_deferred(_hum.get_instance_id())
	return false


static func _attach_hum(player_id: int) -> void:
	# 延迟期间播放器可能已被 stop_all 释放；只传句柄，不向 add_child 留悬空 Node。
	var player := instance_from_id(player_id) as AudioStreamPlayer
	if _shutting_down or player == null or player != _hum:
		return
	var tree := _scene_tree(null)
	if tree != null:
		tree.root.add_child(player)


static func _on_hum_tree_entered() -> void:
	_hum_ensure_pending = false
	_update_hum(null)


static func _ensure_shut(owner: Node = null) -> bool:
	if _shutting_down:
		return false
	if is_instance_valid(owner) and (owner.is_queued_for_deletion() or not owner.is_inside_tree()):
		return false
	if is_instance_valid(_shut) and _shut.is_inside_tree():
		return true
	if is_instance_valid(_shut):
		_shut.queue_free()
		_shut = null
	var tree := _scene_tree(owner)
	if tree == null or not is_instance_valid(tree.root):
		return false
	_shut = AudioStreamPlayer.new()
	_shut.stream = SHUT_STREAM
	_shut.volume_db = SHUT_VOLUME_DB
	tree.root.add_child(_shut)
	return true


static func _scene_tree(owner: Node) -> SceneTree:
	if is_instance_valid(owner):
		var tree := owner.get_tree()
		if tree != null:
			return tree
	return Engine.get_main_loop() as SceneTree
