class_name CombatCensusHud
extends CanvasLayer

## 战场普查 HUD：活单位、弹幕、帧时。挂到任意 Ground 即可，不依赖 Showcase。

const _Census := preload("res://scripts/ground/combat_census.gd")

@export var fps_interval: float = 0.2
@export var census_interval: float = 0.35

@onready var fps_label: Label = $FpsLabel
@onready var census_label: Label = $CensusLabel
@onready var extra_label: Label = $ExtraLabel

var extra_text: String = "":
	set(value):
		extra_text = value
		_apply_extra()

var _fps_acc: float = 0.0
var _census_acc: float = 0.0
var _fps_band: int = -1
var _last_census := ""


func _ready() -> void:
	layer = maxi(layer, 20)
	set_process(true)
	_apply_extra()
	refresh(true)


func _process(delta: float) -> void:
	_fps_acc += delta
	_census_acc += delta
	var force_fps := _fps_acc >= fps_interval
	var force_census := _census_acc >= census_interval
	if force_fps:
		_fps_acc = 0.0
	if force_census:
		_census_acc = 0.0
	if force_fps or force_census:
		refresh(force_census)


func refresh(update_census: bool = true) -> void:
	if not is_node_ready():
		return
	var snap: Dictionary = _Census.capture(self)
	_apply_fps(snap)
	if not update_census:
		return
	var text := "%s\n%s\n%s" % [
		_Census.format_units(snap),
		_Census.format_ordnance(snap),
		_Census.format_perf(snap),
	]
	if text == _last_census:
		return
	_last_census = text
	if census_label:
		census_label.text = text


func set_extra_text(text: String) -> void:
	extra_text = text


func _apply_fps(snap: Dictionary) -> void:
	if fps_label == null:
		return
	var fps := float(snap.get("fps", 0.0))
	fps_label.text = "%d FPS" % int(round(fps))
	var band := 0
	if fps >= 50.0:
		band = 2
	elif fps >= 30.0:
		band = 1
	if band == _fps_band:
		return
	_fps_band = band
	if band >= 2:
		fps_label.add_theme_color_override("font_color", Color(0.45, 1.0, 0.42, 1.0))
	elif band == 1:
		fps_label.add_theme_color_override("font_color", Color(1.0, 0.92, 0.28, 1.0))
	else:
		fps_label.add_theme_color_override("font_color", Color(1.0, 0.28, 0.22, 1.0))


func _apply_extra() -> void:
	if extra_label == null:
		return
	extra_label.text = extra_text
	extra_label.visible = not extra_text.is_empty()
