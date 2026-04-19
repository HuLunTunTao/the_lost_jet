extends Node

# 身份（由 sc_welcome 推回后设置）
var peer_id: int = -1
var nickname: String = ""

# 当前房间
var room_id: int = -1
var team_id: int = -1
var is_ready: bool = false

# 本局 HUD 与胜负
var hud: Node = null
var last_game_result: Dictionary = {}

# 输入方式（Phase 3 起从 Global 迁移过来）
enum InputMethod { KEYBOARD_MOUSE, GAMEPAD }
var input_method: int = InputMethod.GAMEPAD
var joy_id: int = 0
