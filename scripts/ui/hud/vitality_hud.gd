class_name VitalityHud
extends VBoxContainer

var hp_ratio: float = 1.0
var shield_ratio: float = 1.0

@onready var _hp_label: Label = $HpTop/Name
@onready var _hp_bar: ProgressBar = $HpBar
@onready var _shield_label: Label = $ShieldTop/Name
@onready var _shield_bar: ProgressBar = $ShieldBar


func refresh(from: Variant = null) -> void:
	hp_ratio = 0.0
	shield_ratio = 0.0
	var hp := 0
	var hp_max := 0
	if is_instance_valid(from):
		if "hp" in from:
			hp = int(from.hp)
		if "hp_max" in from:
			hp_max = int(from.hp_max)
		if from is Ship:
			var ship := from as Ship
			if ship.shield_max > 0.0:
				shield_ratio = clampf(ship.shield / ship.shield_max, 0.0, 1.0)
	if hp_max > 0:
		hp_ratio = clampf(float(hp) / float(hp_max), 0.0, 1.0)
	if _hp_label == null:
		return
	_hp_label.text = "炮台" if from is StationTurret else "船体"
	_shield_label.text = "护盾"
	_hp_bar.value = hp_ratio * 100.0
	_shield_bar.value = shield_ratio * 100.0
	_tint(_hp_bar, _hp_color())
	_tint(_shield_bar, Color(0.35, 0.78, 1.0, 1.0))


func _hp_color() -> Color:
	if hp_ratio <= 0.25:
		return Color(0.85, 0.18, 0.16, 1.0)
	if hp_ratio <= 0.5:
		return Color(0.95, 0.45, 0.18, 1.0)
	return Color(0.28, 0.82, 0.38, 1.0)


func _tint(bar: ProgressBar, color: Color) -> void:
	var fill := bar.get_theme_stylebox("fill").duplicate() as StyleBoxFlat
	if fill:
		fill.bg_color = color
		bar.add_theme_stylebox_override("fill", fill)
