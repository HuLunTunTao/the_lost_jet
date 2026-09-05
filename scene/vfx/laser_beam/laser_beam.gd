# Transplants GDQuest Harvester LaserBeam2D (MIT).
# Source: https://github.com/gdquest-demos/godot-2d-space-game
#   project/vfx/laser_beam/laser_beam.gd
# Art (glowing_circle.png) is CC-BY-NC-SA 4.0 from the same repo.
# Godot 4.x adaptations: Line2D point writes, GPUParticles box emission enum,
# and skip_team_id so the ray ignores allied ships.
class_name LaserBeam2D
extends RayCast2D

@export var cast_speed := 7000.0
@export var max_length := 2400
@export var growth_time := 0.1

## Same-team ships are excluded from the ray (Harvester is PvE and had no teams).
var skip_team_id: int = -1

@onready var casting_particles := $CastingParticles2D
@onready var collision_particles := $CollisionParticles2D
@onready var beam_particles := $BeamParticles2D
@onready var fill := $FillLine2D
@onready var tween : Tween
@onready var line_width: float = fill.width

var is_casting := false: set = set_is_casting


func _ready() -> void:
	set_physics_process(false)
	_set_fill_end(Vector2.ZERO)


func _physics_process(delta: float) -> void:
	target_position = (target_position + Vector2.RIGHT * cast_speed * delta).limit_length(max_length)
	cast_beam()


func set_is_casting(cast: bool) -> void:
	is_casting = cast

	if is_casting:
		target_position = Vector2.ZERO
		_set_fill_end(target_position)
		appear()
	else:
		collision_particles.emitting = false
		disappear()

	set_physics_process(is_casting)
	beam_particles.emitting = is_casting
	casting_particles.emitting = is_casting


func cast_beam() -> void:
	var cast_point := target_position

	# Required, the raycast's collisions update one frame after moving otherwise, making the laser
	# overshoot the collision point.
	force_raycast_update()
	_skip_allied_colliders()
	if is_colliding():
		cast_point = to_local(get_collision_point())
		collision_particles.process_material.direction = Vector3(
			get_collision_normal().x, get_collision_normal().y, 0
		)

	collision_particles.emitting = is_colliding()

	_set_fill_end(cast_point)
	collision_particles.position = cast_point
	beam_particles.position = cast_point * 0.5
	beam_particles.process_material.emission_box_extents.x = cast_point.length() * 0.5


func appear() -> void:
	if tween and tween.is_running():
		tween.kill()
	tween = create_tween()
	tween.tween_property(fill, "width", line_width, growth_time * 2).from(0.0)
	tween.play()


func disappear() -> void:
	if tween and tween.is_running():
		tween.kill()
	tween = create_tween()
	tween.tween_property(fill, "width", 0, growth_time).from(fill.width)
	tween.play()


func _set_fill_end(cast_point: Vector2) -> void:
	# Godot 4 Line2D.points returns a copy; write the whole array back.
	var origin := Vector2.ZERO
	if fill.points.size() > 0:
		origin = fill.points[0]
	fill.points = PackedVector2Array([origin, cast_point])


func _skip_allied_colliders() -> void:
	var guard := 0
	while is_colliding() and guard < 12:
		var col := get_collider()
		if col is CollisionObject2D and col.get("team_id") == skip_team_id:
			add_exception(col)
			force_raycast_update()
			guard += 1
			continue
		break
