extends Node

# === 配置（创建时写入） ===
var room_id: int = -1
var room_name: String = ""
var max_players: int = 0
var max_team_size: int = 0
var creator_peer: int = -1

# === 运行时状态 ===
var state: StringName = &"waiting"  # waiting / in_game / game_over

# peer_id -> { "nickname": String, "team_id": int, "ready": bool }
var players: Dictionary = {}
