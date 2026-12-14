class_name DialoguePanel
extends Control

## 二次元风格分支对话面板：左侧使用像素少女正面裁剪立绘卡片，右侧展示台词与分支按钮。

const GIRL_SHEET: Texture2D = preload("res://resource/sprite/rpg/station_girl_sheet.png")
const UI_FONT: Font = preload("res://resource/font/fusion-pixel-10px-monospaced-zh_hans.ttf")

var _speaker_name: String = ""
var _speaker_title: String = ""
var _mood_tag: String = ""
var _accent_color: Color = Color(0.4, 0.88, 1.0, 1.0)
var _portrait_tint: Color = Color.WHITE
var _body_text: String = ""
var _choices: Array[Dictionary] = []


func setup(
		speaker_name: String,
		speaker_title: String,
		mood_tag: String,
		accent_color: Color,
		portrait_tint: Color,
		body_text: String,
		choices: Array[Dictionary]
	) -> void:
	_speaker_name = speaker_name
	_speaker_title = speaker_title
	_mood_tag = mood_tag
	_accent_color = accent_color
	_portrait_tint = portrait_tint
	_body_text = body_text
	_choices = choices


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_WHEN_PAUSED

	var dim := ColorRect.new()
	dim.color = Color(0.01, 0.02, 0.05, 0.65)
	add_child(dim)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var frame := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.04, 0.07, 0.14, 0.96)
	style.border_color = _accent_color
	style.set_border_width_all(2)
	style.set_corner_radius_all(10)
	style.set_content_margin_all(20)
	frame.add_theme_stylebox_override("panel", style)
	add_child(frame)
	frame.anchor_left = 0.5
	frame.anchor_right = 0.5
	frame.anchor_top = 1.0
	frame.anchor_bottom = 1.0
	frame.offset_left = -540.0
	frame.offset_right = 540.0
	frame.offset_top = -420.0
	frame.offset_bottom = -42.0

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 22)
	frame.add_child(hbox)

	var portrait_box := PanelContainer.new()
	portrait_box.custom_minimum_size = Vector2(220.0, 0.0)
	var pstyle := StyleBoxFlat.new()
	pstyle.bg_color = Color(0.07, 0.11, 0.2, 0.95)
	pstyle.border_color = _accent_color
	pstyle.set_border_width_all(2)
	pstyle.set_corner_radius_all(8)
	pstyle.set_content_margin_all(12)
	portrait_box.add_theme_stylebox_override("panel", pstyle)
	hbox.add_child(portrait_box)

	var pcol := VBoxContainer.new()
	pcol.alignment = BoxContainer.ALIGNMENT_CENTER
	pcol.add_theme_constant_override("separation", 8)
	portrait_box.add_child(pcol)

	var atlas := AtlasTexture.new()
	atlas.atlas = GIRL_SHEET
	atlas.region = Rect2(0.0, 0.0, 48.0, 48.0)

	var portrait := TextureRect.new()
	portrait.texture = atlas
	portrait.custom_minimum_size = Vector2(168.0, 168.0)
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	portrait.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	portrait.modulate = _portrait_tint
	pcol.add_child(portrait)

	var name_lbl := Label.new()
	name_lbl.text = _speaker_name
	name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_lbl.add_theme_font_override("font", UI_FONT)
	name_lbl.add_theme_font_size_override("font_size", 24)
	name_lbl.add_theme_color_override("font_color", _accent_color)
	pcol.add_child(name_lbl)

	var title_lbl := Label.new()
	title_lbl.text = _speaker_title
	title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title_lbl.add_theme_font_override("font", UI_FONT)
	title_lbl.add_theme_font_size_override("font_size", 15)
	title_lbl.add_theme_color_override("font_color", Color(0.76, 0.84, 0.94, 1.0))
	pcol.add_child(title_lbl)

	var mood_lbl := Label.new()
	mood_lbl.text = "[%s]" % _mood_tag
	mood_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mood_lbl.add_theme_font_override("font", UI_FONT)
	mood_lbl.add_theme_font_size_override("font_size", 15)
	mood_lbl.add_theme_color_override("font_color", Color(1.0, 0.86, 0.52, 1.0))
	pcol.add_child(mood_lbl)

	var right_col := VBoxContainer.new()
	right_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_col.add_theme_constant_override("separation", 14)
	hbox.add_child(right_col)

	var body_lbl := Label.new()
	body_lbl.text = _body_text
	body_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_lbl.add_theme_font_override("font", UI_FONT)
	body_lbl.add_theme_font_size_override("font_size", 21)
	body_lbl.add_theme_color_override("font_color", Color(0.94, 0.96, 1.0, 1.0))
	right_col.add_child(body_lbl)

	var choice_box := VBoxContainer.new()
	choice_box.add_theme_constant_override("separation", 8)
	right_col.add_child(choice_box)

	for choice in _choices:
		var btn := Button.new()
		btn.text = String(choice.get("text", "继续"))
		btn.custom_minimum_size = Vector2(0.0, 44.0)
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.add_theme_font_override("font", UI_FONT)
		btn.add_theme_font_size_override("font_size", 19)
		var cb: Variant = choice.get("callback")
		if cb is Callable:
			btn.pressed.connect(cb)
		choice_box.add_child(btn)
