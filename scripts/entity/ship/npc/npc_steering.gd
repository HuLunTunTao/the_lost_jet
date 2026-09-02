class_name NpcSteering
extends RefCounted

## 把「想去哪 / 想打谁」翻译成 aim + thrusting。
## 推进方向 = 瞄准方向，不能横移，所以每帧在射击与机动之间取舍。

const SPEED_ERR_COAST := 35.0
const ALIGN_DEG := 25.0
const SHOOT_WINDOW_SEC := 0.4
const SHOOT_WINDOW_ERR := 90.0
const ARRIVE_SLOW_RADIUS := 140.0

var aim_direction: Vector2 = Vector2.RIGHT
var thrusting: bool = false
var _shoot_window_left: float = 0.0


func compute(
		ship: Ship,
		profile: NpcProfile,
		intent: NpcIntent,
		weapon: NpcWeaponPolicy,
		delta: float,
		rng: RandomNumberGenerator
	) -> void:
	var max_speed := profile.max_speed if profile else 350.0
	var v_des := _desired_velocity(ship, intent, max_speed)
	var speed_err := v_des - ship.velocity
	var err_len := speed_err.length()
	var thrust_dir := speed_err.normalized() if err_len > 0.001 else ship.facing_direction()
	var shot_dir := ship.facing_direction()
	if weapon and weapon.aim_point != Vector2.ZERO:
		var to_shot := weapon.aim_point - ship.global_position
		if to_shot.length_squared() > 0.0001:
			shot_dir = to_shot.normalized()
	elif intent.target_ship != null and is_instance_valid(intent.target_ship):
		var to_t := intent.target_ship.global_position - ship.global_position
		if to_t.length_squared() > 0.0001:
			shot_dir = to_t.normalized()

	var in_range := false
	if intent.target_ship != null and is_instance_valid(intent.target_ship) and weapon:
		in_range = ship.global_position.distance_to(intent.target_ship.global_position) <= weapon.max_range
	var want_shot := intent.allow_fire and in_range and weapon != null and (
		weapon.can_fire_primary or _weapon_ready(ship, weapon)
	)

	if want_shot and err_len < SHOOT_WINDOW_ERR:
		_shoot_window_left = SHOOT_WINDOW_SEC
	if _shoot_window_left > 0.0:
		_shoot_window_left -= delta
		aim_direction = shot_dir
		thrusting = false
		_apply_aim_noise(profile, rng)
		return

	if err_len < SPEED_ERR_COAST or not intent.allow_thrust:
		aim_direction = shot_dir if intent.allow_fire else (
			(intent.move_goal - ship.global_position).normalized()
			if intent.move_goal.distance_squared_to(ship.global_position) > 1.0
			else ship.facing_direction()
		)
		if aim_direction.length_squared() < 0.0001:
			aim_direction = ship.facing_direction()
		thrusting = false
		_apply_aim_noise(profile, rng)
		return

	var align := absf(rad_to_deg(thrust_dir.angle_to(shot_dir)))
	if intent.allow_fire and align < ALIGN_DEG:
		aim_direction = shot_dir
		thrusting = true
	else:
		aim_direction = thrust_dir
		thrusting = true
	_apply_aim_noise(profile, rng)


func _desired_velocity(ship: Ship, intent: NpcIntent, max_speed: float) -> Vector2:
	match intent.mode:
		NpcIntent.Mode.ATTACK:
			return _attack_velocity(ship, intent, max_speed)
		NpcIntent.Mode.FLEE:
			var flee_dir := (intent.move_goal - ship.global_position)
			if flee_dir.length_squared() < 0.0001:
				flee_dir = ship.facing_direction()
			return flee_dir.normalized() * max_speed
		NpcIntent.Mode.GUARD, NpcIntent.Mode.RETURN:
			return arrive(ship.global_position, intent.move_goal, max_speed)
		_:
			return Vector2.ZERO


func _attack_velocity(ship: Ship, intent: NpcIntent, max_speed: float) -> Vector2:
	var hold := intent.move_goal
	var v_arrive := arrive(ship.global_position, hold, max_speed)
	if intent.target_ship == null or not is_instance_valid(intent.target_ship):
		return v_arrive
	var offset := ship.global_position - intent.target_ship.global_position
	var dist := offset.length()
	var radial := offset / dist if dist > 0.001 else Vector2.RIGHT
	var tangent := Vector2(-radial.y, radial.x)
	if tangent.dot(ship.velocity) < 0.0:
		tangent = -tangent
	var radial_error := dist - intent.desired_range
	var orbit_w := 1.0 - clampf(absf(radial_error) / maxf(intent.desired_range, 1.0), 0.0, 1.0)
	var v_orbit := tangent * max_speed * 0.55
	var mixed := v_arrive * (1.0 - orbit_w * 0.45) + v_orbit * orbit_w
	if mixed.length() > max_speed:
		mixed = mixed.limit_length(max_speed)
	return mixed


static func arrive(from: Vector2, to: Vector2, max_speed: float, slow_radius: float = ARRIVE_SLOW_RADIUS) -> Vector2:
	var offset := to - from
	var dist := offset.length()
	if dist < 1.0:
		return Vector2.ZERO
	var speed := max_speed * minf(dist / maxf(slow_radius, 1.0), 1.0)
	return offset * (speed / dist)


func _weapon_ready(ship: Ship, weapon: NpcWeaponPolicy) -> bool:
	var w := weapon._weapon_at(ship, weapon.primary_slot)
	return w != null and w.can_fire and w.ammo >= w.ammo_cost


func _apply_aim_noise(profile: NpcProfile, rng: RandomNumberGenerator) -> void:
	if profile == null or rng == null or profile.aim_noise_deg <= 0.001:
		return
	if aim_direction.length_squared() < 0.0001:
		return
	var noise := _gaussian(rng) * deg_to_rad(profile.aim_noise_deg)
	aim_direction = aim_direction.rotated(noise)


func _gaussian(rng: RandomNumberGenerator) -> float:
	var u := maxf(rng.randf(), 1e-6)
	var v := rng.randf()
	return sqrt(-2.0 * log(u)) * cos(TAU * v)
