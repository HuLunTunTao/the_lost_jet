extends Node

## 短消息展示；持久条目仍由每局的 TabletNotificationStore 保存。
const HUD_SCENE: PackedScene = preload("res://scene/ui/hud/notification_hud.tscn")
const ICONS: Dictionary = {
	&"starmap": preload("res://resource/ui/tablet/icons/starmap.svg"),
	&"finance": preload("res://resource/ui/tablet/icons/finance.svg"),
	&"trade": preload("res://resource/ui/tablet/icons/trade.svg"),
	&"enterprise": preload("res://resource/ui/tablet/icons/enterprise.svg"),
	&"contacts": preload("res://resource/ui/tablet/icons/contacts.svg"),
	&"codex": preload("res://resource/ui/tablet/icons/codex.svg"),
	&"refit": preload("res://resource/ui/tablet/icons/refit.svg"),
	&"social": preload("res://resource/ui/tablet/icons/social.svg"),
}
const TONE_HZ := [
	Vector2(415.3,415.3), Vector2(492,659.3), Vector2(540,392),
	Vector2(638,538), Vector2(587.3,783.9), Vector2(440,554.4),
]

var _hud: NotificationHud
var _audio: AudioStreamPlayer
var _tones: Dictionary = {}


func show(
	title: String, hint: String = "", duration: float = 2.8, style: int = 0,
	replace: bool = true, target: TabletOpenRequest = null,
	still_applies: Callable = Callable(),
) -> void:
	if not is_inside_tree() or is_queued_for_deletion(): return
	if not is_instance_valid(_hud):
		_hud = HUD_SCENE.instantiate() as NotificationHud
		add_child(_hud)
		_hud.configure(_placement,_can_route,_route)
		_hud.item_presented.connect(_play)
	var icon: Texture2D = ICONS.get(target.app) if target else null
	_hud.push(title,hint,duration,style,replace,target,icon,still_applies)


func peek_hud() -> CanvasLayer:
	return _hud if is_instance_valid(_hud) else null


func _context() -> Node:
	return get_tree().current_scene


func _can_route(target: TabletOpenRequest) -> bool:
	var context := _context()
	if not is_instance_valid(context) or not context.has_method("can_open_notification"): return false
	var focus := get_viewport().gui_get_focus_owner()
	if focus is LineEdit or focus is TextEdit: return false
	if get_viewport().gui_get_drag_data() != null: return false
	return context.call("can_open_notification",target) == true


func _route(target: TabletOpenRequest) -> bool:
	if not _can_route(target): return false
	return _context().call("open_notification",target) == true


func _placement() -> Dictionary:
	var size := get_viewport().get_visible_rect().size
	var scene := _context()
	if is_instance_valid(scene) and scene.has_method("notification_tablet"):
		var tablet := scene.call("notification_tablet") as Control
		if is_instance_valid(tablet) and tablet.is_visible_in_tree():
			if not tablet.call("notification_surface_clear"): return {}
			var frame: Rect2 = tablet.call("get_tablet_frame_rect")
			# Reserve the outer bezel gutter; never put a card over tablet
			# tabs, apps, its clipped overlays, or the confirmation surface.
			return {"region":Rect2(Vector2(12,6),Vector2(maxf(0,frame.end.x-12),maxf(0,frame.position.y-12))),"compact":true}
		if PlayerInputService.blocks_notification_hud():
			# Rescue / dock decisions get the view to themselves.
			return {}
	var y := 116.0 if PlayerInputService.base_mode() == PlayerInputService.InputMode.STATION_WALK else 148.0
	return {"region":Rect2(Vector2(18,y),Vector2(maxf(0,size.x-36),maxf(0,size.y-y-18)))}


func _play(style: int) -> void:
	if DisplayServer.get_name() == "headless" or OS.get_environment("AUTOMATED_TEST_MUTE_AUDIO") == "1": return
	if not _audio:
		_audio = AudioStreamPlayer.new()
		_audio.volume_db = -21.0
		_audio.bus = &"UI" if AudioServer.get_bus_index(&"UI") >= 0 else &"Master"
		add_child(_audio)
	_audio.stream = _tone(style)
	_audio.play()


func _tone(style: int) -> AudioStreamWAV:
	var key := clampi(style,0,TONE_HZ.size()-1)
	if _tones.has(key): return _tones[key]
	var sample_rate := 24000
	var samples := 3120 if key == NotificationHud.Style.URGENT else 2400
	var tones: Vector2 = TONE_HZ[key]
	var data := PackedByteArray()
	data.resize(samples * 2)
	var phase := 0.0
	for i in samples:
		var t := float(i)/sample_rate
		var blend := smoothstep(0.025,0.065,t)
		var hz := lerpf(tones.x,tones.y,blend)
		phase += TAU * hz / sample_rate
		var envelope := minf(1.0,t/0.008)*pow(1.0-float(i)/samples,1.7)
		var amp := (sin(phase)+0.23*sin(phase*2.0))*envelope
		data.encode_s16(i*2,int(amp*10000.0))
	var wave := AudioStreamWAV.new()
	wave.format = AudioStreamWAV.FORMAT_16_BITS
	wave.mix_rate = sample_rate
	wave.data = data
	_tones[key] = wave
	return wave
