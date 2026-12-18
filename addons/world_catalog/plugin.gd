@tool
extends EditorPlugin

const OUTPUT := "res://resource/rpg/wells/"
const INDEX := "res://resource/rpg/knowledge/world_catalog.json"
var _timer: Timer
var _toolbar_button: Button
var _busy := false
var _needs_check := true

func _enter_tree() -> void:
	_timer = Timer.new()
	_timer.one_shot = true
	_timer.wait_time = 0.45
	add_child(_timer)
	_timer.timeout.connect(_rebuild)
	scene_saved.connect(_saved)
	resource_saved.connect(_resource_saved)
	EditorInterface.get_resource_filesystem().filesystem_changed.connect(_filesystem_changed)
	add_tool_menu_item("重建世界索引",_rebuild)
	add_tool_menu_item("检查世界索引",_check)
	add_tool_menu_item("独立化所选实体知识文案",_duplicate_notes)
	_toolbar_button = Button.new()
	_toolbar_button.text = "世界索引"
	_toolbar_button.tooltip_text = "从 scene/world/wells 重建 resource/rpg/knowledge/world_catalog.json"
	_toolbar_button.focus_mode = Control.FOCUS_NONE
	_toolbar_button.pressed.connect(_on_toolbar_rebuild)
	add_control_to_container(CONTAINER_TOOLBAR,_toolbar_button)
	call_deferred("_style_toolbar_button")
	call_deferred("_place_toolbar_left_of_play")

func _exit_tree() -> void:
	if is_instance_valid(_toolbar_button):
		remove_control_from_container(CONTAINER_TOOLBAR,_toolbar_button)
		_toolbar_button.queue_free()
		_toolbar_button = null
	remove_tool_menu_item("重建世界索引")
	remove_tool_menu_item("检查世界索引")
	remove_tool_menu_item("独立化所选实体知识文案")
	scene_saved.disconnect(_saved)
	resource_saved.disconnect(_resource_saved)
	EditorInterface.get_resource_filesystem().filesystem_changed.disconnect(_filesystem_changed)
	_timer.stop()
	_timer.queue_free()

func _saved(path: String) -> void:
	if not path.begins_with(OUTPUT) and path != INDEX: _schedule()

func _resource_saved(resource: Resource) -> void:
	_saved(resource.resource_path)

func _filesystem_changed() -> void:
	_schedule()

func _schedule() -> void:
	if _busy or DisplayServer.get_name() == "headless": return
	_needs_check = true
	_timer.start()

func _set_toolbar_busy(busy: bool) -> void:
	if is_instance_valid(_toolbar_button):
		_toolbar_button.disabled = busy

func _style_toolbar_button() -> void:
	if not is_instance_valid(_toolbar_button):
		return
	var theme := EditorInterface.get_editor_theme()
	if theme:
		var icon := theme.get_icon("Reload","EditorIcons")
		if icon:
			_toolbar_button.icon = icon
	_toolbar_button.flat = true

func _place_toolbar_left_of_play() -> void:
	if not is_instance_valid(_toolbar_button):
		return
	var bar := _toolbar_button.get_parent()
	if bar == null:
		return
	var run_bar := bar.find_child("EditorRunBar",true,false)
	if run_bar:
		bar.move_child(_toolbar_button,run_bar.get_index())

func _on_toolbar_rebuild() -> void:
	_build()

func _run(check_only: bool, report := true) -> bool:
	if _busy: return false
	_busy = true
	_set_toolbar_busy(true)
	# Run the same offline entry point in a clean loader context. It can
	# instantiate non-tool gameplay templates without adding them to the editor.
	var output: Array = []
	var code := OS.execute(OS.get_executable_path(),[
		"--headless","--path",ProjectSettings.globalize_path("res://"),
		"-s","res://tools/knowledge/build_catalog.gd","--",
		"--check" if check_only else "--build"],output,true)
	_busy = false
	_set_toolbar_busy(false)
	if not output.is_empty() and report:
		if code != 0: push_error(str(output[0]))
		else: print(str(output[0]))
	if code == 0: _needs_check = false
	return code == 0

func _rebuild() -> void:
	if _needs_check and not _run(true,false): _run(false)

func _check() -> void:
	_run(true)

func _build() -> bool:
	_timer.stop()
	return _run(false)


func _duplicate_notes() -> void:
	var selected := EditorInterface.get_selection().get_selected_nodes()
	var undo := get_undo_redo()
	for node in selected:
		var owner_: Object = node
		if "initial_config" in node:
			owner_ = node.get("initial_config")
		if not owner_ or not "codex_notes" in owner_: continue
		var previous := owner_.get("codex_notes") as Resource
		if not previous: continue
		var copy := previous.duplicate_deep(Resource.DEEP_DUPLICATE_ALL)
		undo.create_action("独立化知识文案",UndoRedo.MERGE_DISABLE,node)
		undo.add_do_property(owner_,"codex_notes",copy)
		undo.add_undo_property(owner_,"codex_notes",previous)
		undo.commit_action()
