class_name VfxPrewarmEntry
extends Node

## Mark a VFX packed scene for automatic shader/particle prewarm.
## Autoload `VfxPrewarm` finds scenes that contain this node and prewarms them
## when the game starts (and when a Ground loads, if not done yet).
@export var prewarm_on_scene_load: bool = true
