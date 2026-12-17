class_name KnowledgeLink
extends LinkButton

var target := ""
var link_filter := ""
var _receiver: Callable
## 侧栏里按父级宽度收住，避免长名称把整列撑开。
var bound_width := false

func hold_to_parent() -> void:
	bound_width = true
	_apply_width_policy()

func configure(key: String, receiver: Callable, active: bool, filter := "") -> void:
	target = key
	_receiver = receiver
	link_filter = filter
	disabled = not active
	focus_mode = Control.FOCUS_ALL if active else Control.FOCUS_NONE
	mouse_filter = Control.MOUSE_FILTER_STOP if active else Control.MOUSE_FILTER_IGNORE
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if active else Control.CURSOR_ARROW
	_apply_width_policy()
	underline = LinkButton.UNDERLINE_MODE_ON_HOVER if active else LinkButton.UNDERLINE_MODE_NEVER
	if not pressed.is_connected(_open): pressed.connect(_open)

func _apply_width_policy() -> void:
	if bound_width:
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		# 设定省略后，LinkButton 的最小宽度不再包含整段文字。
		text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	else:
		size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING

func _open() -> void:
	if not disabled and _receiver.is_valid():
		# 返回时焦点必须在来源文字，不能让旧货物行的 focus_entered 重置票据。
		grab_focus()
		_receiver.call(target,link_filter)
