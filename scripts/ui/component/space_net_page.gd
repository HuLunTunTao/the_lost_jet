class_name SpaceNetPage
extends VBoxContainer

const INK := Color("#ffe9bb")
const GOLD := Color("#efbb69")
const MINT := Color("#92cbb0")
const RED := Color("#ff806a")
const MUTED := Color("#a2b9b8")

var state: UniverseState
var scroller := ScrollContainer.new()
var page := VBoxContainer.new()

func _build_scroller() -> void:
	scroller.size_flags_vertical = SIZE_EXPAND_FILL
	scroller.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroller)
	page.size_flags_horizontal = SIZE_EXPAND_FILL
	page.add_theme_constant_override("separation", 14)
	scroller.add_child(page)

func _label(parent: Container, value: String, ink: Color = INK, pixels: int = 21) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size", pixels)
	label.add_theme_color_override("font_color", ink)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = SIZE_EXPAND_FILL
	parent.add_child(label)
	return label

func _button(parent: Container, title: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = title
	b.add_theme_font_size_override("font_size", 20)
	b.pressed.connect(action)
	parent.add_child(b)
	return b

func _card(parent: Container, title: String) -> VBoxContainer:
	var card := PanelContainer.new()
	card.size_flags_horizontal = SIZE_EXPAND_FILL
	parent.add_child(card)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	card.add_child(box)
	_label(box, title, GOLD, 22)
	return box

func _row(parent: Container) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	parent.add_child(row)
	return row

func _clear() -> void:
	for child in page.get_children():
		page.remove_child(child)
		child.queue_free()


func _search(parent: Container, hint: String, callback: Callable) -> LineEdit:
	var edit := LineEdit.new()
	edit.placeholder_text = hint
	edit.clear_button_enabled = true
	edit.size_flags_horizontal = SIZE_EXPAND_FILL
	edit.custom_minimum_size.x = 270
	parent.add_child(edit)
	var debounce := Timer.new()
	debounce.one_shot = true
	debounce.ignore_time_scale = true
	edit.add_child(debounce)
	edit.text_changed.connect(func(_text: String) -> void: debounce.start(0.18))
	edit.text_submitted.connect(func(_text: String) -> void:
		debounce.stop()
		callback.call()
	)
	debounce.timeout.connect(callback)
	return edit
