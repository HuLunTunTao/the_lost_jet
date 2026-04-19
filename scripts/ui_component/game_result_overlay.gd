extends Control

# 游戏结算覆盖层：胜 / 负 / 平局 + 倒计时回房间
# 由 multiplayer_in_game_page 或 singleplayer 的 Global.win_or_lose 调用

@onready var title_label: Label = $CanvasLayer/InfoBox/TitleLabel
@onready var subtitle_label: Label = $CanvasLayer/InfoBox/SubtitleLabel
@onready var countdown_label: Label = $CanvasLayer/InfoBox/CountdownLabel
@onready var background_color_rect: ColorRect = $CanvasLayer/BackgroundColorRect

var _countdown_timer: Timer
var _remaining: int = 0


func _ready() -> void:
	_apply_result()


func _apply_result() -> void:
	var result: Dictionary = Session.last_game_result
	var has_explicit: bool = result.has("is_win")
	var winning_team: int = int(result.get("winning_team", -2))  # -1 平局 / -2 无信息
	var is_win: bool = bool(result.get("is_win", false))

	var is_draw: bool = has_explicit and winning_team == -1
	var end_color: Color
	# 文本统一白色；颜色区分仅用在背景叠色上
	title_label.modulate = Color.WHITE
	subtitle_label.modulate = Color.WHITE
	countdown_label.modulate = Color.WHITE

	if is_draw:
		title_label.text = "平局"
		subtitle_label.text = "双方同归于尽"
		end_color = Color(0.35, 0.35, 0.4, 0.75)
	elif is_win:
		title_label.text = "胜利！"
		subtitle_label.text = ("%s 队获胜" % NetConstants.team_name(winning_team)) if winning_team >= 0 else ""
		end_color = Color(0.18, 0.55, 0.33, 0.75)
	else:
		title_label.text = "败北！"
		subtitle_label.text = ("%s 队获胜" % NetConstants.team_name(winning_team)) if winning_team >= 0 else ""
		end_color = Color(0.55, 0.2, 0.2, 0.75)

	countdown_label.text = ""

	# 背景色淡入
	background_color_rect.color = Color(end_color.r, end_color.g, end_color.b, 0)
	var tween := create_tween()
	tween.tween_property(
		background_color_rect, "color", end_color, 0.3
	).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func start_countdown(seconds: int) -> void:
	_remaining = max(1, seconds)
	countdown_label.text = "%d 秒后回到房间..." % _remaining
	if _countdown_timer != null and is_instance_valid(_countdown_timer):
		_countdown_timer.queue_free()
	_countdown_timer = Timer.new()
	_countdown_timer.wait_time = 1.0
	_countdown_timer.one_shot = false
	add_child(_countdown_timer)
	_countdown_timer.start()
	_countdown_timer.timeout.connect(_on_tick)


func _on_tick() -> void:
	_remaining -= 1
	if _remaining <= 0:
		countdown_label.text = "正在回到房间..."
		if _countdown_timer != null and is_instance_valid(_countdown_timer):
			_countdown_timer.stop()
	else:
		countdown_label.text = "%d 秒后回到房间..." % _remaining
