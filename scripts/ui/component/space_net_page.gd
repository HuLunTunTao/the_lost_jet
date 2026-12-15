class_name SpaceNetPage
extends VBoxContainer

var state: UniverseState
@onready var scroller: ScrollContainer = %Scroll
@onready var page: VBoxContainer = %Pages

func _clear() -> void:
	for child in page.get_children():
		page.remove_child(child)
		child.queue_free()
