class_name NotificationHud
extends CanvasLayer

## 一条实时时钟驱动的临时通知；不拿走焦点，未准备好的跳转不捕获输入。
signal item_opened
signal item_presented(style: int)

enum Style { NEUTRAL, TRACK, CONTROL, URGENT, FINANCE, SOCIAL }
const OPEN_ACTION: StringName = &"open_notification"
const MAX_QUEUED := 8
const EXIT_SECONDS := 0.16
const ACCENTS := [
	Color("#bed2ce"), Color("#77cbf0"), Color("#ffd180"),
	Color("#ff9075"), Color("#89d9a1"), Color("#d2a5e9"),
]
const CATEGORY := ["频道", "航行", "系统", "警报", "交易", "联络"]
const DEFAULT_ICON := preload("res://resource/ui/tablet/icons/messages.svg")

@onready var _panel: PanelContainer = $Root/Panel
@onready var _title: Label = %Title
@onready var _hint: Label = %Hint
@onready var _key: Label = %Action
@onready var _tag: Label = %Category
@onready var _icon: TextureRect = %Icon
@onready var _progress: ProgressBar = %Countdown

var _current: Dictionary = {}
var _queue: Array[Dictionary] = []
var _layout_provider: Callable
var _can_route: Callable
var _route: Callable
var _remaining: float = 0.0
var _elapsed: float = 0.0
var _last_usec: int = 0
var _presented := false
var _mouse_claimed := false
var _held_bindings := {}


func configure(layout_provider: Callable, can_route: Callable, route: Callable) -> void:
	_layout_provider = layout_provider
	_can_route = can_route
	_route = route


func _ready() -> void:
	_panel.hide()
	_last_usec = Time.get_ticks_usec()
	get_window().focus_exited.connect(_reset_inputs)


func _reset_inputs() -> void:
	_mouse_claimed = false
	_held_bindings.clear()


func push(
	title: String,
	hint: String = "",
	duration: float = 2.8,
	style: int = Style.NEUTRAL,
	replace: bool = true,
	target: TabletOpenRequest = null,
	icon: Texture2D = null,
	still_applies: Callable = Callable(),
) -> void:
	var item := {
		"title":title, "hint":hint, "duration":maxf(0.0,duration),
		"style":clampi(style,0,ACCENTS.size()-1), "target":target,
		"icon":icon, "still_applies":still_applies,
	}
	if replace:
		_begin(item)
		return
	if _current.is_empty():
		_begin(item)
		return
	if target == null and _current.target == null and title == _current.title and hint == _current.hint and _current.style == item.style:
		return
	if _queue.size() >= MAX_QUEUED: _queue.pop_front()
	_queue.append(item)


func current_title() -> String:
	return _title.text if _title else ""


func is_showing() -> bool:
	return _panel.visible and _panel.modulate.a > 0.01


func clear() -> void:
	_queue.clear()
	_current.clear()
	_presented = false
	_panel.hide()


func _end() -> void:
	_current = {}
	_presented = false
	_panel.hide()
	while not _queue.is_empty():
		var next: Dictionary = _queue.pop_front()
		if _valid(next):
			_begin(next)
			return


func _begin(item: Dictionary) -> void:
	_current = item
	_remaining = item.duration
	_elapsed = 0.0
	_last_usec = Time.get_ticks_usec()
	_presented = false
	_panel.modulate.a = 0.0
	_title.text = item.title
	_hint.text = item.hint
	_hint.visible = not _hint.text.is_empty()
	_tag.text = CATEGORY[item.style]
	_icon.texture = item.icon if item.icon else DEFAULT_ICON
	_progress.visible = item.duration > 0.0
	_progress.value = 1.0
	_style(item.style)
	_update_surface()


func _valid(item: Dictionary) -> bool:
	var condition: Callable = item.still_applies
	return not condition.is_valid() or condition.call() == true


func _actionable() -> bool:
	return (
		not _current.is_empty() and _valid(_current) and _current.target != null
		and (_current.duration == 0.0 or _remaining > 0.0)
		and _can_route.is_valid() and _can_route.call(_current.target) == true
	)


func _update_surface() -> bool:
	var viewport_size := get_viewport().get_visible_rect().size
	var region := Rect2(Vector2(16,108),Vector2(viewport_size.x-32,viewport_size.y-124))
	var compact := false
	if _layout_provider.is_valid():
		var placement: Dictionary = _layout_provider.call()
		region = placement.get("region",Rect2())
		compact = placement.get("compact",false)
	_key.visible = _actionable()
	if _key.visible:
		var hint := InputPrompt.action_label(OPEN_ACTION)
		_key.text = "点击打开" if hint.is_empty() else "[%s] 打开" % hint
	_panel.accessibility_name = _title.text
	_panel.accessibility_description = _hint.text + (" · "+_key.text if _key.visible else "")
	_title.max_lines_visible = 1 if compact else 2
	_hint.max_lines_visible = 1 if compact else 2
	_panel.size = Vector2(minf(region.size.x,680.0 if compact else 488.0),0)
	if region.size.x < 230.0 or region.size.y < _panel.get_combined_minimum_size().y:
		_key.hide()
		_panel.hide()
		return false
	_panel.position = Vector2(region.end.x-_panel.size.x,region.position.y)
	_panel.show()
	return true


func _process(_delta: float) -> void:
	var tick := Time.get_ticks_usec()
	var real_delta := maxf(0.0,(tick-_last_usec)*0.000001)
	_last_usec = tick
	if _current.is_empty(): return
	if not _valid(_current):
		_end()
		return
	if not _update_surface(): return
	if not _presented:
		_presented = true
		item_presented.emit(_current.style)
	_elapsed += real_delta
	_panel.modulate.a = minf(1.0,_elapsed/0.11)
	if _current.duration == 0.0: return
	_remaining -= real_delta
	_progress.value = clampf(_remaining/_current.duration,0.0,1.0)
	if _remaining <= -EXIT_SECONDS:
		_end()
	elif _remaining < 0.0:
		_panel.modulate.a = 1.0+_remaining/EXIT_SECONDS


func _activate() -> bool:
	if not _actionable() or not is_showing() or not _route.is_valid(): return false
	if _route.call(_current.target) != true: return false
	_end()
	item_opened.emit()
	return true


func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_mouse_claimed = false
			if is_showing() and _panel.get_global_rect().has_point(event.position) and _actionable():
				_mouse_claimed = true
				get_viewport().set_input_as_handled()
				PlayerInputService.note_input(event)
				_activate()
		elif _mouse_claimed:
			_mouse_claimed = false
			get_viewport().set_input_as_handled()
	elif event is InputEventKey or event is InputEventJoypadButton:
		var signature := ""
		if event is InputEventKey:
			signature = "k/%d" % (event.physical_keycode if event.physical_keycode != KEY_NONE else event.keycode)
		else:
			signature = "j/%d/%d" % [event.device,event.button_index]
		if _held_bindings.has(signature):
			if not event.is_pressed(): _held_bindings.erase(signature)
			get_viewport().set_input_as_handled()
			return
		if event.is_action_pressed(OPEN_ACTION,false,true) and is_showing() and _actionable():
			_held_bindings[signature] = true
			get_viewport().set_input_as_handled()
			PlayerInputService.note_input(event)
			_activate()


func _style(style: int) -> void:
	var tint: Color = ACCENTS[style]
	var body := _panel.get_theme_stylebox("panel").duplicate() as StyleBoxFlat
	body.border_color = tint.darkened(0.42)
	_panel.add_theme_stylebox_override("panel",body)
	var fill := StyleBoxFlat.new()
	fill.bg_color = tint
	_progress.add_theme_stylebox_override("fill",fill)
	_tag.add_theme_color_override("font_color",tint)
	_key.add_theme_color_override("font_color",tint)
	_title.add_theme_color_override("font_color",tint.lightened(0.22))
