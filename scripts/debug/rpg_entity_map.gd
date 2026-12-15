extends Control

## 重力井俯视示意图；输入位置均为 Ground 局部坐标。
signal entity_selected(instance_id: int)

const WELL_RADIUS: float = 2500.0
var entries: Array[Dictionary] = []
var selected_id: int = 0


func _ready() -> void:
	custom_minimum_size = Vector2(0.0, 250.0)
	mouse_filter = Control.MOUSE_FILTER_STOP
	tooltip_text = "点击标记选择实体"


func set_entities(values: Array[Dictionary], current_id: int) -> void:
	entries = values
	selected_id = current_id
	queue_redraw()


func _map_radius() -> float:
	return maxf(1.0, minf(size.x, size.y) * 0.5 - 18.0)


func _map_point(world_position: Vector2) -> Vector2:
	return size * 0.5 + world_position / WELL_RADIUS * _map_radius()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("#0a171e"))
	var center := size * 0.5
	var radius := _map_radius()
	draw_circle(center, radius, Color("#10262e"))
	draw_arc(center, radius, 0.0, TAU, 96, Color("#3c6670"), 1.5, true)
	draw_line(center + Vector2(-radius, 0), center + Vector2(radius, 0), Color("#27444b"))
	draw_line(center + Vector2(0, -radius), center + Vector2(0, radius), Color("#27444b"))
	for entry in entries:
		var point := _map_point(entry.position)
		var color: Color = entry.color
		var dot_size: float = 5.0 if entry.kind == "ship" else 6.0
		draw_circle(point, dot_size, color)
		if int(entry.id) == selected_id:
			draw_arc(point, 10.0, 0.0, TAU, 32, Color("#ffe0a0"), 2.0, true)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var closest_id := 0
		var closest_distance := 16.0
		for entry in entries:
			var distance: float = (event as InputEventMouseButton).position.distance_to(_map_point(entry.position))
			if distance < closest_distance:
				closest_distance = distance
				closest_id = int(entry.id)
		if closest_id != 0:
			entity_selected.emit(closest_id)
		accept_event()
