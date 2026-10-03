class_name RuntimeCleanup
extends RefCounted

## 应用/验收共用的退出收尾；不用于普通场景切换或战斗采样。
static func cleanup_tree(tree: SceneTree, keep_alive: Node = null) -> bool:
	var started := Time.get_ticks_msec()
	var driver := AudioServer.get_driver_name()
	# 先关闭创建入口，再停场景；异步预热/离树回调不得在退出期间复活服务。
	var prewarm := tree.root.get_node_or_null("VfxPrewarm")
	if prewarm != null:
		prewarm.cancel_prewarm()
	JetAudio.shutdown()
	ExplosionFx.shutdown()
	tree.root.process_mode = Node.PROCESS_MODE_DISABLED
	for child in tree.root.get_children():
		if child != keep_alive:
			child.queue_free()
	await tree.process_frame
	await tree.process_frame
	# 跨过帧尾删除和离树回调，音频内部队列由真实音频线程异步释放。
	var deadline := Time.get_ticks_msec() + 2000
	while JetAudio.pending_retirements() > 0:
		if Time.get_ticks_msec() >= deadline:
			push_error("runtime_cleanup: audio retirement timeout pending=%d driver=%s" % [JetAudio.pending_retirements(), driver])
			return false
		await tree.process_frame
	print("runtime_cleanup: OK elapsed_ms=%d driver=%s" % [Time.get_ticks_msec() - started, driver])
	return true
