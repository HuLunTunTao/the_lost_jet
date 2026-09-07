extends SceneTree

## 固定输入的算法诊断，不作为窗口 FPS 成绩。每个模式重建同一初态。
const SHIP_SCENE := preload("res://scene/entity/ship/ship.tscn")


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	for count in [30, 72, 150]:
		for dense in [false, true]:
			for mode in 3:
				for measured in [false, true]:
					var holder := Node2D.new()
					root.add_child(holder)
					var roster := CombatRoster.new()
					roster.rebuild(self)
					roster.force_linear_queries = mode == 0
					roster.force_spatial_queries = mode != 0
					roster.enable_bucket_cache = mode == 2
					roster.detailed_stats_enabled = measured
					var ships: Array[Ship] = []
					var spacing := 60 if dense else 211
					for i in count + 78:
						var node: Combatant = SHIP_SCENE.instantiate() if i < count else Combatant.new()
						node.process_mode = Node.PROCESS_MODE_DISABLED
						node.team_id = i % 3
						if node is Ship:
							node.npc_profile = null
							node.use_player_pilot = false
							ships.append(node)
						holder.add_child(node)
						node.position = Vector2((i % 15) * spacing - 1500, floori(float(i) / 15) * spacing - 1000)
						roster.register(node)
					roster.reset_query_stats()
					var started := Time.get_ticks_usec()
					for frame in 120:
						for i in count:
							var ship := ships[i]
							ship.position += Vector2(3, -2)
							# 模拟引擎提交全局通知，不调用名册标脏。
							ship.force_update_transform()
						if frame == 40:
							ships[0].team_id = 2
							ships[1].is_dead = true
							ships[1]._notify_combat_state_changed()
						if frame == 80:
							ships[1].is_dead = false
							roster.mark_combat_state_dirty(ships[1])
						for i in count:
							roster.nearest_hostile_combatant(ships[i].global_position, i % 3, ships[i])
							if i % 3 == 0:
								roster.nearest_hostile_ship(ships[i].global_position, i % 3, 1200.0)
					print(JSON.stringify({"ships": count, "dense": dense, "mode": mode, "detailed": measured, "wall_us": Time.get_ticks_usec() - started, "stats": roster.get_query_stats()}))
					holder.free()
					roster = null
	await process_frame
	quit()
