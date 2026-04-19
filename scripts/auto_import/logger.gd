extends Node

signal log_emitted(level: int, tag: String, line: String)

enum Level { INFO, WARN, ERROR }

const LEVEL_NAMES: Array[String] = ["INFO", "WARN", "ERR "]


func info(tag: String, msg: String) -> void:
	_emit(Level.INFO, tag, msg)


func warn(tag: String, msg: String) -> void:
	_emit(Level.WARN, tag, msg)


func error(tag: String, msg: String) -> void:
	_emit(Level.ERROR, tag, msg)


func _emit(lvl: int, tag: String, msg: String) -> void:
	var ts: String = Time.get_time_string_from_system()
	var line: String = "[%s][%s][%s] %s" % [ts, LEVEL_NAMES[lvl], tag, msg]
	print(line)
	log_emitted.emit(lvl, tag, line)
