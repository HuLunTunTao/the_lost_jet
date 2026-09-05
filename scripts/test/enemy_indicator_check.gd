extends SceneTree

## Headless：环直径跟视口短边；箭头在环外；环内敌人不画箭头。


func _initialize() -> void:
	var failures: PackedStringArray = []
	var ring := EnemyIndicator.radius_from_view(Vector2(2200, 1200), 0.8)
	if absf(ring - 480.0) > 0.01:
		failures.append("1200*0.8/2 should be 480, got %s" % ring)
	var tall := EnemyIndicator.radius_from_view(Vector2(800, 1600), 0.8)
	if absf(tall - 320.0) > 0.01:
		failures.append("800*0.8/2 should be 320, got %s" % tall)
	var arrow_r := EnemyIndicator.arrow_radius_outside(480.0, 38.5, 6.0)
	if arrow_r <= 480.0:
		failures.append("arrow radius should sit outside the ring")
	if EnemyIndicator.enemy_needs_arrow(200.0, 480.0):
		failures.append("enemy inside the ring should not need an arrow")
	if not EnemyIndicator.enemy_needs_arrow(500.0, 480.0):
		failures.append("enemy outside the ring should need an arrow")
	if failures.is_empty():
		print("enemy_indicator_check: OK")
		quit(0)
	else:
		for line in failures:
			push_error("enemy_indicator_check: " + line)
		quit(1)
