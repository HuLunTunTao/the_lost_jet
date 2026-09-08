class_name NotificationHud
extends CanvasLayer

## 屏幕中上方文字通知：标题 + 副标题，淡入淡出，可排队或立即替换。

enum Style { NEUTRAL, TRACK, CONTROL }

const STYLE_TITLE: Dictionary = {
	Style.NEUTRAL: Color(0.9, 0.88, 0.84, 1.0),
	Style.TRACK: Color(0.58, 0.88, 1.0, 1.0),
	Style.CONTROL: Color(1.0, 0.78, 0.36, 1.0),
}
const STYLE_HINT: Dictionary = {
	Style.NEUTRAL: Color(0.72, 0.7, 0.66, 0.92),
	Style.TRACK: Color(0.5, 0.76, 0.9, 0.92),
	Style.CONTROL: Color(0.92, 0.68, 0.34, 0.92),
}

@onready var _panel: PanelContainer = $Root/Panel
@onready var _title: Label = $Root/Panel/Margin/VBox/Title
@onready var _hint: Label = $Root/Panel/Margin/VBox/Hint

var _generation: int = 0
var _lifecycle_running: bool = false
var _active_tween: Tween
var _current: Dictionary = {}


func push(
	title: String,
	hint: String = "",
	duration: float = 2.8,
	style: Style = Style.NEUTRAL,
	replace: bool = true,
) -> void:
	if replace:
		_generation += 1
		_cancel_tween()
	_current = {
		"title": title,
		"hint": hint,
		"duration": duration,
		"style": style,
	}
	_apply_content(_current)
	if not _lifecycle_running:
		_run_lifecycle()


func current_title() -> String:
	return _title.text if _title else ""


func is_showing() -> bool:
	return _panel.visible and _panel.modulate.a > 0.01


func _ready() -> void:
	_panel.visible = false
	_panel.modulate.a = 0.0


func _apply_content(item: Dictionary) -> void:
	_apply_style(int(item.get("style", Style.NEUTRAL)))
	_title.text = str(item.get("title", ""))
	var hint := str(item.get("hint", ""))
	_hint.text = hint
	_hint.visible = not hint.is_empty()


func _run_lifecycle() -> void:
	_lifecycle_running = true
	var last_gen := _generation
	while true:
		var gen := _generation
		last_gen = gen
		var item := _current.duplicate()
		_panel.visible = true
		_panel.modulate.a = 0.0
		_panel.scale = Vector2(0.94, 0.94)
		await get_tree().process_frame
		if gen != _generation:
			continue
		_panel.pivot_offset = _panel.size * 0.5
		_cancel_tween()
		_active_tween = create_tween()
		_active_tween.set_parallel(true)
		_active_tween.tween_property(_panel, "modulate:a", 1.0, 0.14)\
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		_active_tween.tween_property(_panel, "scale", Vector2.ONE, 0.18)\
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		await _active_tween.finished
		if gen != _generation:
			continue
		var duration := float(item.get("duration", 2.8))
		if duration > 0.0:
			await get_tree().create_timer(duration).timeout
			if gen != _generation:
				continue
			await _fade_out(gen)
			if gen != _generation:
				continue
		break
	_lifecycle_running = false
	if last_gen != _generation:
		_run_lifecycle()


func _fade_out(gen: int) -> void:
	_cancel_tween()
	_active_tween = create_tween()
	_active_tween.tween_property(_panel, "modulate:a", 0.0, 0.22)\
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	await _active_tween.finished
	_panel.modulate.a = 0.0
	_panel.visible = false
	if gen != _generation:
		return


func _apply_style(style: Style) -> void:
	var title_color: Color = STYLE_TITLE.get(style, STYLE_TITLE[Style.NEUTRAL])
	var hint_color: Color = STYLE_HINT.get(style, STYLE_HINT[Style.NEUTRAL])
	_title.add_theme_color_override("font_color", title_color)
	_hint.add_theme_color_override("font_color", hint_color)


func _cancel_tween() -> void:
	if _active_tween != null and _active_tween.is_valid():
		_active_tween.kill()
	_active_tween = null
