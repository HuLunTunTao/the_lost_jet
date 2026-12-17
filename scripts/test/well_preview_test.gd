extends VBoxContainer

var state := WellTestFixtures.multi()
var service := WellVisualService.new()
var live: WellPreviewRenderer
var current: StringName = &"qiming_hub"

func _ready() -> void:
	add_child(service)
	service.bind(state)
	service.attach_consumer(self)
	service.ready_texture.connect(func(_g:int,id:StringName,k:StringName,_v:int):
		if id==current and k==&"preview": $Views/Static.texture=service.get_preview(id))
	live = WellVisualService.RENDERER.instantiate()
	add_child(live)
	$Tools/Well.pressed.connect(func(): current=&"empty" if current!=&"empty" else &"qiming_hub"; _refresh())
	$Tools/Focus.pressed.connect(func():
		var w:=state.get_well(current)
		if w.planets.size()>1:
			w.visual.preview_focus_id=&"moon_2" if w.visual.preview_focus_id!=&"moon_2" else &"planet"
			state.well_changed.emit(current,UniverseState.Change.PREVIEW)
			_refresh())
	$Tools/Paint.pressed.connect(func():
		var w:=state.get_well(current)
		w.visual.custom_portrait=null if w.visual.custom_portrait else preload("res://resource/ui/tablet/art/03-binary.png")
		state.well_changed.emit(current,UniverseState.Change.PREVIEW)
		_refresh())
	$Tools/Cache.pressed.connect(func(): service.clear_test_cache(); _refresh())
	$Tools/Corrupt.pressed.connect(func():
		var path:String=service._folder()+service._slot(current,&"preview").key+".png"
		if FileAccess.file_exists(path):
			var f:=FileAccess.open(path,FileAccess.WRITE)
			if f: f.store_string("fixture damage"); f.close()
			service.bind(null);service.bind(state)
			_refresh())
	_refresh()

func _refresh() -> void:
	var w:=state.get_well(current)
	var data:=service.descriptor(current,&"preview")
	live.configure(data,Vector2i(512,256),true)
	$Views/Live.texture=w.visual.custom_portrait if w.visual.custom_portrait else live.get_texture()
	$Views/Static.texture=service.get_preview(current)
	service.request_preview(current)
	$Info.text="%s　主体：%s　实际呈现：%s" % [w.display_name,data.focus,str(live.ids)]
