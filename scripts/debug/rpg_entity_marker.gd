extends Control

## 在战场画面上标记当前检查的飞船，不拦截输入。
var selected_id: int = 0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(_delta: float) -> void:
	if visible and selected_id != 0:
		queue_redraw()


func _draw() -> void:
	if selected_id == 0:
		return
	var vessel := instance_from_id(selected_id) as Ship
	if not is_instance_valid(vessel) or vessel.is_queued_for_deletion():
		return
	var transform := vessel.get_global_transform_with_canvas()
	var center := transform * Vector2.ZERO
	var scale := transform.get_scale().abs()
	var radius := maxf(18.0, vessel.hull_radius() * maxf(scale.x, scale.y) + 8.0)
	draw_arc(center, radius, 0.0, TAU, 64, Color("#ffdb8a"), 2.0, true)
	draw_line(center + Vector2(-6, 0), center + Vector2(6, 0), Color("#ffdb8a"), 1.5)
	draw_line(center + Vector2(0, -6), center + Vector2(0, 6), Color("#ffdb8a"), 1.5)
