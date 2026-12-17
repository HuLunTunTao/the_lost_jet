extends Button

var _target: TabletOpenRequest


func setup(state: UniverseState, open: Callable) -> void:
	state.tablet.messages.urgent.connect(_notify)
	$Lifetime.timeout.connect(hide)
	pressed.connect(
		func() -> void:
			hide()
			if not PlayerInputService.has_open_modal():
				open.call(_target)
	)


func _notify(message: String, target: TabletOpenRequest) -> void:
	if PlayerInputService.has_open_modal():
		return
	_target = target
	text = "新消息    /    " + message
	show()
	$Lifetime.start()
