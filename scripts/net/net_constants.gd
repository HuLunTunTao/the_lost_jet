class_name NetConstants
extends RefCounted

const SERVER_PEER: int = 1

const MAX_ROOM_PLAYERS: int = 16
const MAX_ROOM_TEAMS: int = 8

const TEAM_COLORS: Array[Color] = [
	Color("#2E8BFF"),  # 0 Azure
	Color("#FF4D4D"),  # 1 Crimson
	Color("#2ED573"),  # 2 Emerald
	Color("#FFC634"),  # 3 Amber
	Color("#C06CFF"),  # 4 Violet
	Color("#23D5D5"),  # 5 Cyan
	Color("#FF8A2B"),  # 6 Orange
	Color("#F5F5F5"),  # 7 Ivory
]

const TEAM_NAMES: Array[String] = [
	"Azure", "Crimson", "Emerald", "Amber",
	"Violet", "Cyan", "Orange", "Ivory",
]


static func team_color(team_id: int) -> Color:
	if team_id < 0 or team_id >= TEAM_COLORS.size():
		return Color.WHITE
	return TEAM_COLORS[team_id]


static func team_name(team_id: int) -> String:
	if team_id < 0 or team_id >= TEAM_NAMES.size():
		return "Team %d" % team_id
	return TEAM_NAMES[team_id]
