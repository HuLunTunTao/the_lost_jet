extends Node

func _ready() -> void:
	RpgSession.state = WellTestFixtures.multi()
	SceneManager.change_scene.call_deferred("gravity_well_ground")
