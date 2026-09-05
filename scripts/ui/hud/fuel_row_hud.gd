class_name FuelRowHud
extends VBoxContainer

var ratio: float = 1.0

@onready var _label: Label = $Top/Name
@onready var _bar: ProgressBar = $FuelBar


func refresh(fuel_amount: float, fuel_amount_max: float) -> void:
	ratio = 0.0
	if fuel_amount_max > 0.0:
		ratio = clampf(fuel_amount / fuel_amount_max, 0.0, 1.0)
	if _label == null:
		return
	_label.text = "燃料"
	_bar.value = ratio * 100.0
	var fill := _bar.get_theme_stylebox("fill").duplicate() as StyleBoxFlat
	if fill:
		if ratio <= 0.2:
			fill.bg_color = Color(0.95, 0.25, 0.22, 1.0)
		elif ratio <= 0.4:
			fill.bg_color = Color(0.95, 0.72, 0.2, 1.0)
		else:
			fill.bg_color = Color(0.95, 0.7, 0.22, 1.0)
		_bar.add_theme_stylebox_override("fill", fill)
