class_name NpcSteering
extends RefCounted

## 把「想去哪 / 想打谁」翻译成 aim + thrusting。
## 推进方向 = 瞄准方向，不能横移；必须滞回并保持航向，不能每帧在射击/机动间甩头。

const SPEED_ON := 28.0
const SPEED_OFF := 10.0
const SPEED_OVER := 18.0
const TURN_THEN_THRUST_DEG := 50.0
const TURN_THEN_THRUST_OFF_DEG := 62.0
const HEADING_ALIGN_DEG := 28.0
const V_SMOOTH_GO_ON := 14.0
const V_SMOOTH_GO_OFF := 8.0
const SHOOT_WINDOW_SEC := 0.5
const THRUST_HOLD_SEC := 0.4
const ARRIVE_SLOW_RADIUS := 140.0
const AIM_SLEW_DEG_PER_SEC := 420.0
## 射击跟踪比机动更慢，避免预瞄点每帧跳变导致机头甩动。
const AIM_TRACK_DEG_PER_SEC := 200.0
const AIM_POINT_SMOOTH_TAU := 0.14
const NOISE_TAU := 0.5
const ORBIT_FLIP_SPEED := 45.0
const RANGE_DEADZONE := 36.0
const V_SMOOTH_TAU := 0.16
const TRAVEL_HOLD_DEADZONE := 26.0
const TRAVEL_ALONG_GAIN := 1.1
const TRAVEL_LATERAL_GAIN := 1.4
## 冲到槽位前方超过这个距离才允许掉头回追；以内只松油门滑行等锚点。
const TRAVEL_TURNAROUND_DIST := 420.0
const ORBIT_RADIAL_GAIN := 2.4
const ORBIT_ANGULAR_GAIN := 2.8
const ORBIT_INSIDE_FRAC := 0.72

enum Commit { AIM, THRUST }

var aim_direction: Vector2 = Vector2.RIGHT
var thrusting: bool = false

var _commit: int = Commit.THRUST
var _shoot_window_left: float = 0.0
var _thrust_hold_left: float = THRUST_HOLD_SEC
var _orbit_sign: float = 0.0
var _noise_rad: float = 0.0
var _heading_target: Vector2 = Vector2.RIGHT
var _v_smooth: Vector2 = Vector2.ZERO
var _avoid_sign: float = 1.0
var _was_thrusting: bool = false
var _want_thrust_speed: bool = false
var _use_v_smooth_go: bool = false
var _smoothed_aim_point: Vector2 = Vector2.ZERO
var _aim_smooth_target_id: int = 0


func compute(
		ship: Ship,
		profile: NpcProfile,
		intent: NpcIntent,
		weapon: NpcWeaponPolicy,
		delta: float,
		rng: RandomNumberGenerator
	) -> void:
	delta = maxf(delta, 0.0001)
	intent.target = NpcPerception.live_combatant(intent.target)
	var max_speed := profile.max_speed if profile else 350.0
	var v_des := _desired_velocity(ship, intent, max_speed)
	_lowpass_velocity(v_des, delta)

	var shot_dir := _shot_dir(ship, intent, weapon, delta)
	var go_dir := shot_dir
	if intent.orbit_radius > 1.0:
		# 护航推进只沿圆环，不跟射击方向（射击方向常穿过保护对象）。
		_update_v_smooth_go_hysteresis(10.0, 6.0)
		if _use_v_smooth_go:
			go_dir = _v_smooth.normalized()
		else:
			go_dir = _orbit_heading(ship, intent)
		go_dir = _reject_inward_heading(ship, intent, go_dir)
	else:
		_update_v_smooth_go_hysteresis(V_SMOOTH_GO_ON, V_SMOOTH_GO_OFF)
		if _use_v_smooth_go:
			go_dir = _v_smooth.normalized()
		elif not intent.allow_fire:
			var to_goal := intent.move_goal - ship.global_position
			if to_goal.length_squared() > 1.0:
				go_dir = to_goal.normalized()
			else:
				go_dir = ship.facing_direction()

	var along := ship.velocity.dot(go_dir)
	var want_spd := _v_smooth.length()
	var need_speed := _need_more_speed(along, want_spd, intent.allow_thrust)
	var escape_inward := false
	if intent.orbit_radius > 1.0:
		var from_c := ship.global_position - intent.orbit_center
		var dist := from_c.length()
		if intent.contour_active:
			var n := _outward_normal(intent, from_c)
			if intent.contour_sdf < 0.0 and (ship.velocity.dot(-n) > 12.0 or intent.contour_sdf < -8.0):
				go_dir = n
				need_speed = intent.allow_thrust
				escape_inward = true
		elif dist > 1.0 and dist < intent.orbit_radius:
			var radial := from_c / dist
			if ship.velocity.dot(-radial) > 12.0 or dist < intent.orbit_radius * 0.85:
				go_dir = radial
				need_speed = intent.allow_thrust
				escape_inward = true
	var in_range := false
	if intent.target != null and weapon:
		in_range = ship.global_position.distance_to(intent.target.global_position) <= weapon.max_range
	var want_aim := intent.allow_fire and in_range and weapon != null and (
		weapon.can_fire_primary or _weapon_ready(ship, weapon)
	)
	if intent.mode == NpcIntent.Mode.TRAVEL:
		# 巡航不瞄准开火，始终按去向推进。
		_commit = Commit.THRUST
		_thrust_hold_left = maxf(_thrust_hold_left, 0.05)
	elif intent.mode == NpcIntent.Mode.ATTACK and not intent.allow_fire:
		# 进攻绕障接近：与巡航相同，只推进不瞄准。
		_commit = Commit.THRUST
		_thrust_hold_left = maxf(_thrust_hold_left, 0.05)
	elif intent.mode == NpcIntent.Mode.FLEE or intent.mode == NpcIntent.Mode.RETURN:
		# 撤退/返航优先绕开建筑，与绕障接近相同只推进。
		_commit = Commit.THRUST
		_thrust_hold_left = maxf(_thrust_hold_left, 0.05)
	elif intent.mode == NpcIntent.Mode.GUARD and intent.orbit_radius > 1.0 and (not want_aim or escape_inward):
		# 无射击窗口（或正在向心撞保护对象）时按圆环速度飞。
		_commit = Commit.THRUST
		_thrust_hold_left = maxf(_thrust_hold_left, 0.05)

	var aligned_for_both := absf(rad_to_deg(go_dir.angle_to(shot_dir))) < HEADING_ALIGN_DEG
	_update_commit(need_speed, want_aim, aligned_for_both, delta)

	var raw := go_dir
	var face := ship.facing_direction()
	if _commit == Commit.AIM:
		raw = shot_dir if intent.allow_fire else go_dir
		# 射击航向与去向接近时边瞄边推，像玩家按住鼠标对准再喷气。
		thrusting = need_speed and aligned_for_both and _thrust_aligned(face, raw)
		if thrusting and intent.orbit_radius > 1.0 and _heading_toward_center(ship, intent, shot_dir):
			thrusting = false
	else:
		raw = go_dir
		thrusting = need_speed and _thrust_aligned(face, go_dir)
		if escape_inward and intent.allow_thrust:
			thrusting = face.dot(go_dir) > 0.15
	var ring_dist := ship.global_position.distance_to(intent.orbit_center)
	var near_skin := intent.contour_active and intent.contour_sdf < 28.0
	if not near_skin:
		near_skin = ring_dist < intent.orbit_radius + 28.0
	if thrusting and intent.orbit_radius > 1.0 and near_skin and _heading_toward_center(ship, intent, face):
		thrusting = false

	if raw.length_squared() < 0.0001:
		raw = face
	var follow_velocity := intent.mode == NpcIntent.Mode.GUARD and intent.orbit_radius > 1.0 and not intent.allow_fire
	if follow_velocity:
		# 速度目标不是推力方向：抵消已有横向惯性，让护航跟随移动的保护对象。
		var correction := _guard_follow_velocity(ship, intent, profile) - ship.velocity
		need_speed = intent.allow_thrust and correction.length() > 6.0
		raw = correction.normalized() if correction.length_squared() > 0.0001 else face
	_want_thrust_speed = need_speed
	_blend_heading_toward(raw, delta, _heading_blend_rate(intent))
	if follow_velocity:
		thrusting = _want_thrust_speed and _thrust_aligned(face, _heading_target)
	_finish_aim(face, profile, intent, rng, delta)
	_was_thrusting = thrusting


## 决策冷却期间：只把航向目标限速插值 toward 廉价 peek，不跑 nav/速度场。
func tick(
		ship: Ship,
		profile: NpcProfile,
		intent: NpcIntent,
		weapon: NpcWeaponPolicy,
		delta: float,
		rng: RandomNumberGenerator
	) -> void:
	delta = maxf(delta, 0.0001)
	intent.target = NpcPerception.live_combatant(intent.target)
	var peek := _peek_heading_target(ship, intent, weapon, delta)
	var face := ship.facing_direction()
	if intent.mode == NpcIntent.Mode.GUARD and intent.orbit_radius > 1.0 and not intent.allow_fire:
		var correction := _guard_follow_velocity(ship, intent, profile) - ship.velocity
		_want_thrust_speed = intent.allow_thrust and correction.length() > 6.0
		peek = correction.normalized() if correction.length_squared() > 0.0001 else face
	_blend_heading_toward(peek, delta, _heading_blend_rate(intent))
	thrusting = _want_thrust_speed and _thrust_aligned(face, _heading_target)
	_finish_aim(face, profile, intent, rng, delta)
	_was_thrusting = thrusting


func _finish_aim(
		face: Vector2,
		profile: NpcProfile,
		intent: NpcIntent,
		rng: RandomNumberGenerator,
		delta: float
	) -> void:
	if intent.mode != NpcIntent.Mode.TRAVEL and _commit != Commit.AIM:
		_walk_aim_noise(profile, rng, delta)
	elif _commit == Commit.AIM:
		# 瞄准时不叠加随机游走，避免与跟踪打架。
		var k := 1.0 - exp(-delta / 0.08)
		_noise_rad = lerpf(_noise_rad, 0.0, k)
	else:
		_noise_rad = 0.0
	aim_direction = _heading_target.rotated(_noise_rad)
	if aim_direction.length_squared() < 0.0001:
		aim_direction = face
	else:
		aim_direction = aim_direction.normalized()


func _guard_follow_velocity(ship: Ship, intent: NpcIntent, profile: NpcProfile) -> Vector2:
	# 依据真实推进能力限制转弯/接近速度，配置最高速度不是小护航圈的可实现速度。
	var acceleration := maxf(ship.propulsion_acceleration, 1.0)
	var contour := intent.contour_active and intent.contour_normal.length_squared() > 0.0001
	var gap := maxf(intent.contour_sdf if contour else ship.global_position.distance_to(intent.orbit_center) - intent.orbit_radius, 0.0)
	var relative_limit := minf(profile.max_speed, maxf(sqrt(acceleration * intent.orbit_radius) * 0.8, sqrt(2.0 * acceleration * gap) * 0.65))
	var relative := (_v_smooth - intent.feedforward_velocity).limit_length(relative_limit)
	var offset := ship.global_position - intent.orbit_center
	var distance := offset.length()
	if distance > 1.0:
		var radial := intent.contour_normal.normalized() if contour else offset / distance
		var inward_speed := maxf(-(ship.velocity - intent.feedforward_velocity).dot(radial), 0.0)
		# 提前抵消惯性；几何方向不穿心并不等于向内运动的船能够及时停下。
		var stopping := inward_speed * inward_speed / (2.0 * acceleration) + inward_speed * 0.3
		if (intent.contour_sdf + intent.orbit_radius * (1.0 - ORBIT_INSIDE_FRAC) if contour else distance - intent.orbit_radius * ORBIT_INSIDE_FRAC) < stopping:
			relative = (relative + radial * maxf(relative_limit - relative.dot(radial), 0.0)).limit_length(relative_limit)
	return (intent.feedforward_velocity + relative).limit_length(profile.max_speed)


func _peek_heading_target(ship: Ship, intent: NpcIntent, weapon: NpcWeaponPolicy, delta: float) -> Vector2:
	var shot_dir := _shot_dir(ship, intent, weapon, delta)
	if _commit == Commit.AIM and intent.allow_fire:
		return shot_dir
	if intent.orbit_radius > 1.0:
		# 冷却期间沿用完整决策的追赶方向；不能在远离编队时每帧改回环绕切线。
		var move_heading := _v_smooth.normalized() if _use_v_smooth_go else _orbit_heading(ship, intent)
		return _reject_inward_heading(ship, intent, move_heading)
	if _use_v_smooth_go and _v_smooth.length_squared() >= 36.0:
		return _v_smooth.normalized()
	var to_goal := intent.move_goal - ship.global_position
	if to_goal.length_squared() > 1.0:
		return to_goal.normalized()
	if shot_dir.length_squared() > 0.0001:
		return shot_dir
	return ship.facing_direction()


func _update_v_smooth_go_hysteresis(on_speed: float, off_speed: float) -> void:
	if _v_smooth.length() > on_speed:
		_use_v_smooth_go = true
	elif _v_smooth.length() < off_speed:
		_use_v_smooth_go = false


func _blend_heading_toward(target: Vector2, delta: float, deg_per_sec: float = AIM_SLEW_DEG_PER_SEC) -> void:
	if target.length_squared() < 0.0001:
		return
	target = target.normalized()
	if _heading_target.length_squared() < 0.0001:
		_heading_target = target
		return
	var max_step := deg_to_rad(deg_per_sec) * delta
	var da := wrapf(target.angle() - _heading_target.angle(), -PI, PI)
	_heading_target = Vector2.from_angle(_heading_target.angle() + clampf(da, -max_step, max_step))


func _heading_blend_rate(intent: NpcIntent) -> float:
	if _commit == Commit.AIM and intent.allow_fire:
		return AIM_TRACK_DEG_PER_SEC
	return AIM_SLEW_DEG_PER_SEC


func _smooth_aim_point(raw: Vector2, target_id: int, delta: float) -> Vector2:
	if raw == Vector2.ZERO:
		return _smoothed_aim_point
	if target_id != _aim_smooth_target_id or _smoothed_aim_point == Vector2.ZERO:
		_aim_smooth_target_id = target_id
		_smoothed_aim_point = raw
		return raw
	var k := 1.0 - exp(-delta / AIM_POINT_SMOOTH_TAU)
	_smoothed_aim_point = _smoothed_aim_point.lerp(raw, k)
	return _smoothed_aim_point


func _thrust_aligned(face: Vector2, heading: Vector2) -> bool:
	if heading.length_squared() < 0.0001:
		return false
	var err := absf(rad_to_deg(face.angle_to(heading)))
	if _was_thrusting:
		return err < TURN_THEN_THRUST_OFF_DEG
	return err < TURN_THEN_THRUST_DEG


func _shot_dir(ship: Ship, intent: NpcIntent, weapon: NpcWeaponPolicy, delta: float) -> Vector2:
	var shot_target := NpcPerception.live_combatant(intent.target)
	intent.target = shot_target
	if shot_target != null:
		if weapon and weapon.aim_point != Vector2.ZERO:
			var aim_pt := weapon.aim_point
			if intent.allow_fire:
				aim_pt = _smooth_aim_point(aim_pt, shot_target.get_instance_id(), delta)
			var to_shot := aim_pt - ship.global_position
			if to_shot.length_squared() > 0.0001:
				return to_shot.normalized()
		var to_t := shot_target.global_position - ship.global_position
		if to_t.length_squared() > 0.0001:
			return to_t.normalized()
	if intent.orbit_radius > 1.0:
		return _orbit_heading(ship, intent)
	var to_goal := intent.move_goal - ship.global_position
	if to_goal.length_squared() > 1.0:
		return to_goal.normalized()
	return ship.facing_direction()


func _orbit_heading(ship: Ship, intent: NpcIntent) -> Vector2:
	if intent.contour_active and intent.contour_normal.length_squared() > 0.0001:
		var n := intent.contour_normal.normalized()
		var tan := Vector2(-n.y, n.x)
		var along := intent.move_goal - intent.contour_closest
		if tan.dot(along) < 0.0:
			tan = -tan
		if tan.length_squared() > 0.0001:
			return tan.normalized()
		return n
	var from_c := ship.global_position - intent.orbit_center
	if from_c.length_squared() <= 1.0:
		var out := intent.move_goal - intent.orbit_center
		if out.length_squared() > 1.0:
			return out.normalized()
		return ship.facing_direction()
	var radial := from_c.normalized()
	var to_slot := intent.move_goal - ship.global_position
	var tangent := to_slot - radial * to_slot.dot(radial)
	if tangent.length_squared() > 1.0:
		return tangent.normalized()
	return Vector2(-radial.y, radial.x)


func _outward_normal(intent: NpcIntent, from_c: Vector2) -> Vector2:
	if intent.contour_active and intent.contour_normal.length_squared() > 0.0001:
		return intent.contour_normal.normalized()
	if from_c.length_squared() > 0.0001:
		return from_c.normalized()
	return Vector2.RIGHT


func _heading_toward_center(ship: Ship, intent: NpcIntent, heading: Vector2) -> bool:
	if heading.length_squared() < 0.0001:
		return false
	if intent.contour_active and intent.contour_normal.length_squared() > 0.0001:
		return heading.normalized().dot(-intent.contour_normal.normalized()) > 0.18
	var from_c := ship.global_position - intent.orbit_center
	if from_c.length_squared() < 1.0:
		return false
	return heading.normalized().dot(-from_c.normalized()) > 0.18


func _reject_inward_heading(ship: Ship, intent: NpcIntent, heading: Vector2) -> Vector2:
	if heading.length_squared() < 0.0001:
		return heading
	var radial: Vector2
	var near := false
	if intent.contour_active:
		radial = _outward_normal(intent, ship.global_position - intent.orbit_center)
		near = intent.contour_sdf < 28.0
	else:
		var from_c := ship.global_position - intent.orbit_center
		var dist := from_c.length()
		if dist < 1.0:
			return heading
		radial = from_c / dist
		near = dist <= intent.orbit_radius + 28.0
	if not near:
		return heading
	var inward := heading.normalized().dot(-radial)
	if inward <= 0.0:
		return heading
	var stripped := heading.normalized() + radial * inward
	if stripped.length_squared() < 0.0001:
		return Vector2(-radial.y, radial.x)
	return stripped.normalized()


func _need_more_speed(along: float, want_spd: float, allow_thrust: bool) -> bool:
	if not allow_thrust:
		return false
	# 超速只松油门，绝不掉头反向推进去刹车。
	var over := minf(SPEED_OVER, maxf(want_spd * 0.35, 6.0))
	if along > want_spd + over:
		return false
	var on_margin := minf(SPEED_ON, maxf(want_spd * 0.45, 4.0))
	var off_margin := minf(SPEED_OFF, maxf(on_margin * 0.4, 2.0))
	if _was_thrusting:
		return along < want_spd - off_margin
	return along < want_spd - on_margin


func _update_commit(need_speed: bool, want_aim: bool, aligned_for_both: bool, delta: float) -> void:
	if _commit == Commit.AIM:
		_shoot_window_left -= delta
		# 射击窗口只在进入时启动一次，不每帧刷新。
		# 需要机动且射击方向与去向差得大，才离开瞄准去改航向。
		if _shoot_window_left <= 0.0 and need_speed and not aligned_for_both:
			_commit = Commit.THRUST
			_thrust_hold_left = THRUST_HOLD_SEC
	else:
		_thrust_hold_left -= delta
		if _thrust_hold_left > 0.0:
			return
		if want_aim and (not need_speed or aligned_for_both):
			_commit = Commit.AIM
			_shoot_window_left = SHOOT_WINDOW_SEC
		elif not need_speed and not want_aim:
			_commit = Commit.AIM
			_shoot_window_left = 0.0


func _lowpass_velocity(v_des: Vector2, delta: float) -> void:
	if _v_smooth.length_squared() < 0.0001:
		_v_smooth = v_des
		return
	var k := 1.0 - exp(-delta / V_SMOOTH_TAU)
	_v_smooth = _v_smooth.lerp(v_des, k)


func _desired_velocity(ship: Ship, intent: NpcIntent, max_speed: float) -> Vector2:
	match intent.mode:
		NpcIntent.Mode.ATTACK:
			if not intent.allow_fire:
				return _approach_velocity(ship, intent, max_speed)
			return _attack_velocity(ship, intent, max_speed)
		NpcIntent.Mode.FLEE:
			return _flee_velocity(ship, intent, max_speed)
		NpcIntent.Mode.RETURN:
			return _approach_velocity(ship, intent, max_speed)
		NpcIntent.Mode.GUARD:
			if intent.orbit_radius > 1.0:
				return _orbit_follow_velocity(ship, intent, max_speed)
			if intent.feedforward_velocity.length() > 6.0:
				return _follow_velocity(ship, intent, max_speed)
			return arrive(ship.global_position, intent.move_goal, max_speed)
		NpcIntent.Mode.TRAVEL:
			return _follow_velocity(ship, intent, max_speed)
		_:
			return Vector2.ZERO


func _follow_velocity(ship: Ship, intent: NpcIntent, max_speed: float) -> Vector2:
	var ff := intent.feedforward_velocity
	var to_slot := intent.move_goal - ship.global_position
	var dist := to_slot.length()
	var v: Vector2
	if ff.length() < 6.0:
		# 锚点停着：到位就滑行，不为几像素误差掉头。
		if dist < TRAVEL_HOLD_DEADZONE:
			v = Vector2.ZERO
		else:
			v = arrive(ship.global_position, intent.move_goal, max_speed * 0.6, ARRIVE_SLOW_RADIUS)
	else:
		# 跟随锚点：以锚点速度为基准，沿航向只做「加速追 / 松油门等」，不掉头。
		var heading := ff.normalized()
		var along := to_slot.dot(heading)
		var lateral := to_slot - heading * along
		var along_corr: float
		if along >= 0.0:
			along_corr = minf(along * TRAVEL_ALONG_GAIN, max_speed * 0.6)
		elif along > -TRAVEL_TURNAROUND_DIST:
			# 已越过槽位：只减速让锚点追上，最多减到 0，绝不反向。
			along_corr = maxf(along * TRAVEL_ALONG_GAIN, -ff.length())
		else:
			along_corr = along * TRAVEL_ALONG_GAIN
		var lat_corr := lateral * TRAVEL_LATERAL_GAIN
		lat_corr = lat_corr.limit_length(max_speed * 0.45)
		v = ff + heading * along_corr + lat_corr
	if v.length() > max_speed:
		v = v.limit_length(max_speed)
	# 侧滑偏航补偿：扣掉部分横向漂移，避免绕槽位盘旋；系数放小以免与横向修正打架。
	if v.length() > 8.0:
		var ahead := v.normalized()
		var lat := Vector2(-ahead.y, ahead.x)
		var v_lat := ship.velocity.dot(lat)
		v -= lat * v_lat * 0.35
		if v.length() > max_speed:
			v = v.limit_length(max_speed)
	if intent.nav_grid != null:
		v = _avoid_blocked(ship, v, intent.nav_grid)
	return v


func _avoid_blocked(ship: Ship, v: Vector2, grid) -> Vector2:
	if v.length_squared() < 16.0:
		return v
	var dir := v.normalized()
	var samples: Array[float] = [52.0, 96.0, 140.0]
	var blocked := false
	for d in samples:
		if grid.is_blocked(ship.global_position + dir * d):
			blocked = true
			break
	if not blocked:
		return v
	var best := v
	var best_clear := -1
	var angles: Array[float] = [_avoid_sign * 0.61, -_avoid_sign * 0.61, _avoid_sign * 1.05, -_avoid_sign * 1.05]
	for ang in angles:
		var cand := dir.rotated(ang)
		var clear := 0
		for d in samples:
			if not grid.is_blocked(ship.global_position + cand * d):
				clear += 1
		if clear > best_clear:
			best_clear = clear
			best = cand * v.length()
			_avoid_sign = 1.0 if ang > 0.0 else -1.0
	return best


func _flee_velocity(ship: Ship, intent: NpcIntent, max_speed: float) -> Vector2:
	var flee_dir := intent.move_goal - ship.global_position
	if flee_dir.length_squared() < 0.0001:
		flee_dir = ship.facing_direction()
	var v := flee_dir.normalized() * max_speed
	if intent.nav_grid != null:
		v = _avoid_blocked(ship, v, intent.nav_grid)
	return v


func _approach_velocity(ship: Ship, intent: NpcIntent, max_speed: float) -> Vector2:
	var goal := intent.move_goal
	var grid = intent.nav_grid
	if grid != null and grid.has_method(&"has_line_of_sight"):
		if not grid.has_line_of_sight(ship.global_position, goal):
			var path: PackedVector2Array = grid.find_path(ship.global_position, goal, false)
			if path.size() >= 2:
				goal = path[1]
	var v := arrive(ship.global_position, goal, max_speed * 0.85)
	if grid != null:
		v = _avoid_blocked(ship, v, grid)
	return v


func _attack_velocity(ship: Ship, intent: NpcIntent, max_speed: float) -> Vector2:
	var hold := intent.move_goal
	var v_arrive := arrive(ship.global_position, hold, max_speed)
	var attack_target := NpcPerception.live_combatant(intent.target)
	intent.target = attack_target
	if attack_target == null:
		return v_arrive
	var center_pos := attack_target.global_position
	if attack_target is Building:
		center_pos = attack_target.global_position
	elif attack_target is StationTurret:
		var parent = attack_target.get_parent()
		if parent is Building:
			center_pos = (parent as Building).global_position
	var offset := ship.global_position - center_pos
	var dist := offset.length()
	var radial := offset / dist if dist > 0.001 else Vector2.RIGHT
	var tangent_ccw := Vector2(-radial.y, radial.x)
	var along_ccw := tangent_ccw.dot(ship.velocity)
	if _orbit_sign == 0.0:
		_orbit_sign = 1.0 if along_ccw >= 0.0 else -1.0
	elif along_ccw * _orbit_sign < -ORBIT_FLIP_SPEED:
		_orbit_sign *= -1.0
	var tangent := tangent_ccw * _orbit_sign
	var radial_error := dist - intent.desired_range
	var abs_err := absf(radial_error)
	if abs_err < RANGE_DEADZONE:
		v_arrive = Vector2.ZERO
	var orbit_w := 1.0 - clampf(abs_err / maxf(intent.desired_range, 1.0), 0.0, 1.0)
	if abs_err < RANGE_DEADZONE:
		orbit_w = 1.0
	var v_orbit := tangent * max_speed * 0.55
	var mixed := v_arrive * (1.0 - orbit_w * 0.45) + v_orbit * orbit_w
	if mixed.length() > max_speed:
		mixed = mixed.limit_length(max_speed)
	return mixed


func _orbit_follow_velocity(ship: Ship, intent: NpcIntent, max_speed: float) -> Vector2:
	if intent.contour_active:
		return contour_hold_velocity(
			ship.global_position,
			intent.move_goal,
			intent.contour_closest,
			intent.contour_normal,
			intent.contour_sdf,
			intent.feedforward_velocity,
			max_speed
		)
	return orbit_hold_velocity(
		ship.global_position,
		intent.orbit_center,
		intent.move_goal,
		intent.orbit_radius,
		intent.feedforward_velocity,
		max_speed
	)


## 贴外扩轮廓：沿切向追槽位，禁止穿壳。
static func contour_hold_velocity(
		from: Vector2,
		slot: Vector2,
		closest: Vector2,
		normal: Vector2,
		sdf: float,
		feedforward: Vector2,
		max_speed: float
	) -> Vector2:
	if normal.length_squared() < 0.0001:
		normal = Vector2.RIGHT
	else:
		normal = normal.normalized()
	var tan := Vector2(-normal.y, normal.x)
	var along := slot - closest
	if tan.dot(along) < 0.0:
		tan = -tan
	if sdf < 0.0:
		var push := maxf(-sdf, 24.0) * ORBIT_RADIAL_GAIN
		var v_out := feedforward + normal * maxf(push, max_speed * 0.55)
		var rel := v_out - feedforward
		var inward_spd := rel.dot(-normal)
		if inward_spd > 0.0:
			rel += normal * inward_spd
		return _limit_with_feedforward(feedforward + rel, feedforward, max_speed)
	if sdf > 4.0:
		var lead := maxf(sdf * 0.45, 48.0)
		var target := closest + tan * lead
		var to_t := target - from
		if to_t.length_squared() < 1.0:
			to_t = tan
		var heading := to_t.normalized()
		var close := heading.dot(-normal)
		if close > 0.35:
			heading = heading + normal * (close - 0.35)
			if heading.length_squared() < 0.0001:
				heading = tan
			else:
				heading = heading.normalized()
		return _limit_with_feedforward(feedforward + heading * max_speed, feedforward, max_speed)
	var v_tan := tan * along.dot(tan) * ORBIT_ANGULAR_GAIN
	var v_n := normal * (-sdf) * ORBIT_RADIAL_GAIN
	var v := feedforward + v_tan + v_n
	if sdf <= 0.0:
		var rel2 := v - feedforward
		var inn := rel2.dot(-normal)
		if inn > 0.0:
			rel2 += normal * inn
		v = feedforward + rel2
	return _limit_with_feedforward(v, feedforward, max_speed)


## 绕 center 保持 radius，沿圆周追 slot；圈外走切线切入，禁止俯冲穿心。
static func orbit_hold_velocity(
		from: Vector2,
		center: Vector2,
		slot: Vector2,
		radius: float,
		feedforward: Vector2,
		max_speed: float
	) -> Vector2:
	var r := maxf(radius, 1.0)
	var offset := from - center
	var dist := offset.length()
	var slot_off := slot - center
	var slot_dir := Vector2.RIGHT
	if slot_off.length_squared() > 0.0001:
		slot_dir = slot_off.normalized()
	if dist < 16.0:
		return _limit_with_feedforward(slot_dir * max_speed + feedforward, feedforward, max_speed)
	var radial := offset / dist
	var dang := wrapf(slot_off.angle() - offset.angle(), -PI, PI)
	var tan_ccw := Vector2(-radial.y, radial.x)
	if dist > r + 4.0:
		# 从外部点对圆环作切线切入：瞄准圆心会穿保护对象。
		var gamma := asin(clampf(r / dist, 0.0, 0.999))
		var sign := 1.0 if dang > 0.0 else -1.0
		if absf(dang) < 0.02:
			sign = 1.0 if tan_ccw.dot(feedforward) >= 0.0 else -1.0
		var graze := (-radial).rotated(sign * gamma)
		if graze.length_squared() < 0.0001:
			graze = tan_ccw * sign
		return _limit_with_feedforward(feedforward + graze.normalized() * max_speed, feedforward, max_speed)
	var v_tan := tan_ccw * dang * r * ORBIT_ANGULAR_GAIN
	var radial_err := r - dist
	var v_rad := radial * radial_err * ORBIT_RADIAL_GAIN
	if dist < r * ORBIT_INSIDE_FRAC:
		v_tan *= clampf(dist / maxf(r * ORBIT_INSIDE_FRAC, 1.0), 0.12, 1.0)
		v_rad = radial * maxf(radial_err, r * 0.25) * ORBIT_RADIAL_GAIN
	var v := feedforward + v_tan + v_rad
	# 圈上/圈内削掉相对速度的向心分量。
	if dist <= r:
		var rel := v - feedforward
		var inward_spd := rel.dot(-radial)
		if inward_spd > 0.0:
			rel -= (-radial) * inward_spd
		v = feedforward + rel
	return _limit_with_feedforward(v, feedforward, max_speed)


static func _limit_with_feedforward(v: Vector2, feedforward: Vector2, max_speed: float) -> Vector2:
	if v.length() <= max_speed:
		return v
	var ff_len := feedforward.length()
	if ff_len >= max_speed:
		return feedforward.limit_length(max_speed)
	var extra := v - feedforward
	extra = extra.limit_length(max_speed - ff_len)
	return feedforward + extra


static func arrive(from: Vector2, to: Vector2, max_speed: float, slow_radius: float = ARRIVE_SLOW_RADIUS) -> Vector2:
	var offset := to - from
	var dist := offset.length()
	if dist < 1.0:
		return Vector2.ZERO
	var speed := max_speed * minf(dist / maxf(slow_radius, 1.0), 1.0)
	return offset * (speed / dist)


func _weapon_ready(ship: Ship, weapon: NpcWeaponPolicy) -> bool:
	var w := weapon._weapon_at(ship, weapon.primary_slot)
	return w != null and w.can_fire and w.has_ammo_for_shot()


func _walk_aim_noise(profile: NpcProfile, rng: RandomNumberGenerator, delta: float) -> void:
	if profile == null or rng == null or profile.aim_noise_deg <= 0.001:
		_noise_rad = 0.0
		return
	var sigma := deg_to_rad(profile.aim_noise_deg)
	# Ornstein–Uhlenbeck：慢随机游走，不是每帧白噪声。
	_noise_rad += -_noise_rad * (delta / NOISE_TAU)
	_noise_rad += _gaussian(rng) * sigma * sqrt(delta / NOISE_TAU) * 0.28
	_noise_rad = clampf(_noise_rad, -sigma * 2.2, sigma * 2.2)


func _gaussian(rng: RandomNumberGenerator) -> float:
	var u := maxf(rng.randf(), 1e-6)
	var v := rng.randf()
	return sqrt(-2.0 * log(u)) * cos(TAU * v)
