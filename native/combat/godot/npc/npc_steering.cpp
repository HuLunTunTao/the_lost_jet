#include "godot/npc/npc_runtime.h"
#include "godot/shared/interface_names.h"
#include <algorithm>
#include <cmath>
#include <godot_cpp/core/math.hpp>
using namespace godot;
using namespace npc;
using Impl = NpcController::Impl;
static double clamp(double v, double lo, double hi) {
	return std::clamp(v, lo, hi);
}
static double wrap(double v) {
	return Math::wrapf(v, -NPC_PI, NPC_PI);
}
// 按舰船真实推力与阻尼算物理刹停速度包络，防止高速冲过目标点后再往返折返。
static Vector2 arrive_phys(Vector2 from, Vector2 to, double max_speed, double brake_accel) {
	Vector2 d = to - from;
	double len = d.length();
	if (len < 4.0)
		return Vector2();
	double safe = std::sqrt(2.0 * std::max(brake_accel, 35.0) * len);
	double spd = std::min(max_speed, safe);
	return d * to_real(spd / len);
}
static Vector2 limit_ff(Vector2 v, Vector2 ff, double speed) {
	if (v.length() <= speed)
		return v;
	if (ff.length() >= speed)
		return ff.limit_length(to_real(speed));
	return ff + (v - ff).limit_length(to_real(speed - ff.length()));
}
// 五个同型向量不用位置参数，调用点按字段赋值，避免相邻 Vector2 对调仍能通过编译。
struct ContourVelocity {
	Vector2 from;
	Vector2 slot;
	Vector2 closest;
	Vector2 normal;
	double sdf = 0;
	Vector2 formation_velocity;
	double speed = 0;
};
static Vector2 contour_velocity(const ContourVelocity &request) {
	Vector2 from = request.from;
	Vector2 slot = request.slot;
	Vector2 closest = request.closest;
	Vector2 normal = request.normal;
	double sdf = request.sdf;
	Vector2 ff = request.formation_velocity;
	double speed = request.speed;
	normal = normal.length_squared() < .0001 ? Vector2(1, 0) : normal.normalized();
	Vector2 tan(-normal.y, normal.x), along = slot - closest;
	if (tan.dot(along) < 0)
		tan = -tan;
	if (sdf < 0) {
		double push = std::max(-sdf, 24.0) * 2.4;
		Vector2 rel = normal * to_real(std::max(push, speed * .55));
		double inward = rel.dot(-normal);
		if (inward > 0)
			rel += normal * to_real(inward);
		return limit_ff(ff + rel, ff, speed);
	}
	if (sdf > 4) {
		Vector2 to = closest + tan * to_real(std::max(sdf * .45, 48.0)) - from;
		if (to.length_squared() < 1)
			to = tan;
		Vector2 heading = to.normalized();
		double close = heading.dot(-normal);
		if (close > .35) {
			heading += normal * to_real(close - .35);
			heading = heading.length_squared() < .0001 ? tan : heading.normalized();
		}
		return limit_ff(ff + heading * to_real(speed), ff, speed);
	}
	Vector2 v = ff + tan * along.dot(tan) * 2.8 + normal * to_real(-sdf) * 2.4;
	if (sdf <= 0) {
		Vector2 rel = v - ff;
		double inward = rel.dot(-normal);
		if (inward > 0)
			rel += normal * to_real(inward);
		v = ff + rel;
	}
	return limit_ff(v, ff, speed);
}
static Vector2 orbit_velocity(Vector2 from, Vector2 center, Vector2 slot, double radius, Vector2 ff, double speed) {
	double r = std::max(radius, 1.0);
	Vector2 offset = from - center, so = slot - center;
	double dist = offset.length();
	Vector2 sd = so.length_squared() > .0001 ? so.normalized() : Vector2(1, 0);
	if (dist < 16)
		return limit_ff(sd * to_real(speed) + ff, ff, speed);
	Vector2 radial = offset / to_real(dist), tan(-radial.y, radial.x);
	double da = wrap(double(so.angle()) - double(offset.angle()));
	if (dist > r + 4) {
		double gamma = std::asin(clamp(r / dist, 0, .999));
		double sign = da > 0 ? 1 : -1;
		if (std::abs(da) < .02)
			sign = tan.dot(ff) >= 0 ? 1 : -1;
		Vector2 graze = (-radial).rotated(to_real(sign * gamma));
		if (graze.length_squared() < .0001)
			graze = tan * to_real(sign);
		return limit_ff(ff + graze.normalized() * to_real(speed), ff, speed);
	}
	Vector2 vt = tan * to_real(da) * to_real(r) * 2.8;
	double error = r - dist;
	Vector2 vr = radial * to_real(error) * 2.4;
	if (dist < r * .72) {
		vt *= to_real(clamp(dist / std::max(r * .72, 1.0), .12, 1));
		vr = radial * to_real(std::max(error, r * .25)) * 2.4;
	}
	Vector2 v = ff + vt + vr;
	if (dist <= r) {
		Vector2 rel = v - ff;
		double inward = rel.dot(-radial);
		if (inward > 0)
			rel -= (-radial) * to_real(inward);
		v = ff + rel;
	}
	return limit_ff(v, ff, speed);
}
Vector2 Impl::avoid(Object *ship, Vector2 v, Object *grid) {
	if (v.length_squared() < 16 || !grid)
		return v;
	ObjectValue grid_value(grid);
	Vector2 dir = v.normalized();
	bool blocked = false;
	const std::array<double, 3> samples{52, 96, 140};
	for (double d : samples) {
		if (!grid_value)
			return v;
		blocked = grid_value->call(symbols().is_blocked, position(ship) + dir * to_real(d));
		if (blocked)
			break;
	}
	if (!blocked)
		return v;
	Vector2 best = v;
	int best_clear = -1;
	std::array<double, 4> angles{_avoid_sign * .61, -_avoid_sign * .61, _avoid_sign * 1.05, -_avoid_sign * 1.05};
	for (double angle : angles) {
		Vector2 candidate = dir.rotated(to_real(angle));
		int clear = 0;
		for (double d : samples) {
			if (!grid_value)
				return v;
			if (!bool(grid_value->call(symbols().is_blocked, position(ship) + candidate * to_real(d))))
				++clear;
		}
		if (clear > best_clear) {
			best_clear = clear;
			best = candidate * v.length();
			_avoid_sign = angle > 0 ? 1 : -1;
		}
	}
	return best;
}
Vector2 Impl::desired_velocity(Object *ship, double speed) {
	const Vector2 pos = position(ship);
	const double accel = _accel;
	const double zeta = _zeta;
	const double brake_accel = accel * 0.65 + zeta;
	ObjectValue grid(resolve(_intent._grid));
	if (_intent._mode == Mode::IDLE)
		return Vector2();
	if (_intent._mode == Mode::GUARD && _intent._radius > 1) {
		ContourVelocity contour;
		contour.from = pos;
		contour.slot = _intent._goal;
		contour.closest = _intent._closest;
		contour.normal = _intent._normal;
		contour.sdf = _intent._sdf;
		contour.formation_velocity = _intent._ff;
		contour.speed = speed;
		return _intent._contour
				   ? contour_velocity(contour)
				   : orbit_velocity(pos, _intent._center, _intent._goal, _intent._radius, _intent._ff, speed);
	}
	if (_intent._mode == Mode::GUARD && _intent._ff.length() <= 6)
		return arrive_phys(pos, _intent._goal, speed, brake_accel);
	if (_intent._mode == Mode::TRAVEL || _intent._mode == Mode::GUARD) {
		Vector2 ff = _intent._ff, to = _intent._goal - pos, v;
		if (ff.length() < 6)
			v = to.length() < 26 ? Vector2() : arrive_phys(pos, _intent._goal, speed * .6, brake_accel);
		else {
			// 局部名不用 heading，避免遮蔽转向状态里的同名成员。
			Vector2 travel_axis = ff.normalized();
			double along = to.dot(travel_axis);
			Vector2 lateral = to - travel_axis * to_real(along);
			double correction = along >= 0	   ? std::min(along * 1.15, speed * .6)
								: along > -420 ? std::max(along * 0.85, -double(ff.length()) * 0.65)
											   : along * 0.9;
			v = ff + travel_axis * to_real(correction) + (lateral * 1.45).limit_length(to_real(speed * .48));
		}
		if (v.length() > speed)
			v = v.limit_length(to_real(speed));
		return grid ? avoid(ship, v, grid) : v;
	}
	if (_intent._mode == Mode::FLEE) {
		Vector2 d = _intent._goal - pos;
		if (d.length_squared() < .0001)
			d = facing(ship);
		Vector2 v = d.normalized() * to_real(speed);
		return grid ? avoid(ship, v, grid) : v;
	}
	if (_intent._mode == Mode::RETURN || (_intent._mode == Mode::ATTACK && !_intent._fire)) {
		Vector2 goal = _intent._goal;
		if (grid && grid->has_method(symbols().has_line_of_sight) &&
			!bool(grid->call(symbols().has_line_of_sight, pos, goal)) && grid) {
			PackedVector2Array path = grid->call(symbols().find_path, pos, goal, false);
			if (path.size() >= 2)
				goal = path[1];
		}
		Vector2 v = arrive_phys(pos, goal, speed * .9, brake_accel);
		return grid ? avoid(ship, v, grid) : v;
	}
	// ATTACK 有视线：极坐标平滑速度场 + 目标速度前馈 + 切向掠袭（不逼船 180° 撅屁股倒飞）。
	Object *t = live(resolve(_intent._target));
	_intent._target = id(t);
	if (!t)
		return arrive_phys(pos, _intent._goal, speed, brake_accel);
	Object *host = host_building(t);
	const Vector2 anchor = position(host ? host : t);
	const Vector2 target_vel = host ? Vector2() : velocity(t);
	const Vector2 offset = pos - anchor;
	const double dist = offset.length();
	const Vector2 radial = dist > .001 ? offset / to_real(dist) : Vector2(1, 0);
	const Vector2 tangent(-radial.y, radial.x);
	const Vector2 rel_cur_v = velocity(ship) - target_vel;
	const double rel_tan = tangent.dot(rel_cur_v);
	if (_orbit_sign == 0)
		_orbit_sign = rel_tan >= 0 ? 1.0 : -1.0;
	else if (rel_tan * _orbit_sign < -120.0)
		_orbit_sign *= -1.0;
	const double range = std::max(_intent._range, 80.0);
	const double err = dist - range;
	const double band = clamp(range * 0.22, 40.0, 90.0);
	double v_radial = 0.0;
	if (err > band) {
		v_radial = -std::min(speed, std::sqrt(2.0 * brake_accel * err));
	} else if (err >= -band) {
		v_radial = -(err / band) * speed * 0.35;
	} else {
		// 太近时轻柔外扩并依靠切向高速掠过拉弧，避免原地急停掉头。
		v_radial = std::min(speed * 0.52, (-err - band) * 1.25 + speed * 0.16);
	}
	const double centripetal_max = std::sqrt(accel * std::max(range, 90.0) * 1.15);
	const double orbit_blend = clamp(1.0 - std::max(err, 0.0) / std::max(range * 1.6, 260.0), 0.12, 1.0);
	const double v_tangent = std::min(speed * 0.68, centripetal_max) * orbit_blend;
	Vector2 rel_desired = radial * to_real(v_radial) + tangent * to_real(_orbit_sign * v_tangent);
	Vector2 v = target_vel * 0.72 + rel_desired + _separation * to_real(speed * 0.45);
	if (v.length() > speed)
		v = v.limit_length(to_real(speed));
	return grid ? avoid(ship, v, grid) : v;
}
Vector2 Impl::orbit_heading(Object *ship) {
	if (_intent._contour && _intent._normal.length_squared() > .0001) {
		Vector2 n = _intent._normal.normalized(), tan(-n.y, n.x);
		if (tan.dot(_intent._goal - _intent._closest) < 0)
			tan = -tan;
		return tan.length_squared() > .0001 ? tan.normalized() : n;
	}
	Vector2 from = position(ship) - _intent._center;
	if (from.length_squared() <= 1) {
		Vector2 out = _intent._goal - _intent._center;
		return out.length_squared() > 1 ? out.normalized() : facing(ship);
	}
	Vector2 radial = from.normalized(), to = _intent._goal - position(ship), tan = to - radial * to.dot(radial);
	return tan.length_squared() > 1 ? tan.normalized() : Vector2(-radial.y, radial.x);
}
Vector2 Impl::outward(Vector2 from) const {
	return _intent._contour && _intent._normal.length_squared() > .0001 ? _intent._normal.normalized()
		   : from.length_squared() > .0001								? from.normalized()
																		: Vector2(1, 0);
}
bool Impl::inward(Object *ship, Vector2 direction) {
	if (direction.length_squared() < .0001)
		return false;
	if (_intent._contour && _intent._normal.length_squared() > .0001)
		return direction.normalized().dot(-_intent._normal.normalized()) > .18;
	Vector2 from = position(ship) - _intent._center;
	return from.length_squared() >= 1 && direction.normalized().dot(-from.normalized()) > .18;
}
Vector2 Impl::reject_inward(Object *ship, Vector2 direction) {
	if (direction.length_squared() < .0001)
		return direction;
	Vector2 radial;
	bool near;
	if (_intent._contour) {
		radial = outward(position(ship) - _intent._center);
		near = _intent._sdf < 28;
	} else {
		Vector2 from = position(ship) - _intent._center;
		double dist = from.length();
		if (dist < 1)
			return direction;
		radial = from / to_real(dist);
		near = dist <= _intent._radius + 28;
	}
	if (!near)
		return direction;
	double inward_speed = direction.normalized().dot(-radial);
	if (inward_speed <= 0)
		return direction;
	Vector2 stripped = direction.normalized() + radial * to_real(inward_speed);
	return stripped.length_squared() < .0001 ? Vector2(-radial.y, radial.x) : stripped.normalized();
}
Vector2 Impl::shot_direction(Object *ship) {
	Object *t = live(resolve(_intent._target));
	_intent._target = id(t);
	if (t) {
		if (_aim_point != Vector2()) {
			Vector2 to = _aim_point - position(ship);
			if (to.length_squared() > .0001)
				return to.normalized();
		}
		Vector2 to = position(t) - position(ship);
		if (to.length_squared() > .0001)
			return to.normalized();
	}
	if (_intent._radius > 1)
		return orbit_heading(ship);
	Vector2 goal = _intent._goal - position(ship);
	return goal.length_squared() > 1 ? goal.normalized() : facing(ship);
}
bool Impl::thrust_aligned(Vector2 face, Vector2 direction) const {
	return direction.length_squared() >= .0001 &&
		   std::abs(double(face.angle_to(direction))) * 180.0 / NPC_PI < (_was_thrusting ? 54.0 : 40.0);
}
void Impl::steer(Object *ship, double delta, bool full, double full_dt) {
	delta = std::max(delta, .0001);
	_intent._target = id(live(resolve(_intent._target)));
	const Vector2 face = facing(ship);
	const Vector2 cur_v = velocity(ship);
	const double accel = _accel;
	const double zeta = _zeta;
	if (full) {
		Vector2 desired = desired_velocity(ship, _profile._max_speed);
		const double smooth_dt = std::max(full_dt, delta);
		_v_smooth = _v_smooth.length_squared() < .0001
						? desired
						: _v_smooth.lerp(desired, to_real(1.0 - std::exp(-smooth_dt / .09)));
	}
	Vector2 target_v = _v_smooth;
	bool escape = false;
	const bool guard_ring = _intent._mode == Mode::GUARD && _intent._radius > 1.0;
	if (guard_ring) {
		// 护航防穿心与向心加速度限速：无论是否开火都提前抵消向内惯性，避免撞保护对象。
		const bool contour = _intent._contour && _intent._normal.length_squared() > .0001;
		const Vector2 offset = position(ship) - _intent._center;
		const double distance = offset.length();
		const double gap = std::max(contour ? _intent._sdf : distance - _intent._radius, 0.0);
		const double relative_limit = std::min(_profile._max_speed, std::max(std::sqrt(accel * _intent._radius) * .82,
																			 std::sqrt(2.0 * accel * gap) * .68));
		Vector2 relative = (target_v - _intent._ff).limit_length(to_real(relative_limit));
		if (distance > 1.0) {
			const Vector2 radial = contour ? _intent._normal.normalized() : offset / to_real(distance);
			const double inward_speed = std::max(-double((cur_v - _intent._ff).dot(radial)), 0.0);
			const double stopping = inward_speed * inward_speed / (2.0 * accel) + inward_speed * .28;
			const double margin = contour ? _intent._sdf + _intent._radius * .28 : distance - _intent._radius * .72;
			if (margin < stopping || (contour ? _intent._sdf < -6.0 : distance < _intent._radius * .82)) {
				relative = (relative + radial * to_real(std::max(relative_limit - double(relative.dot(radial)), 0.0)))
							   .limit_length(to_real(relative_limit));
				escape = true;
			}
		}
		target_v = (_intent._ff + relative).limit_length(to_real(_profile._max_speed));
	}
	// 全模式统一 Delta-V 速度修正：抵消太空低阻尼下的横向漂移。
	Vector2 correction = target_v - cur_v;
	if (target_v.length_squared() > 16.0)
		correction += target_v.normalized() * to_real(zeta * 0.16);
	if (_intent._mode == Mode::TRAVEL && _intent._ff.length() > 6.0) {
		// 编队巡航禁止调头逆着锚点倒喷，冲过槽位时依靠自然阻尼滑行回落，避免往返摇摆。
		const Vector2 travel_axis = _intent._ff.normalized();
		const double corr_along = correction.dot(travel_axis);
		if (corr_along < 0.0) {
			Vector2 lateral = correction - travel_axis * to_real(corr_along);
			correction = lateral.length() > 22.0 ? lateral : Vector2();
		}
	}
	const double dv_err = correction.length();
	Vector2 thrust_dir = dv_err > .001 ? correction / to_real(dv_err) : face;
	if (guard_ring && !escape)
		thrust_dir = reject_inward(ship, thrust_dir);
	double on_err = 18.0;
	double off_err = 9.0;
	if (_intent._mode == Mode::ATTACK && _intent._fire) {
		on_err = clamp(_profile._max_speed * 0.22, 48.0, 90.0);
		off_err = on_err * 0.45;
	} else if (guard_ring) {
		on_err = _intent._fire ? 26.0 : 10.0;
		off_err = _intent._fire ? 12.0 : 5.0;
	} else if (_intent._mode == Mode::TRAVEL) {
		on_err = 14.0;
		off_err = 7.0;
	}
	const bool need_thrust = _intent._thrust && (escape || dv_err > (_was_thrusting ? off_err : on_err));
	_want_speed = need_thrust;
	const Vector2 shot = shot_direction(ship);
	Object *t = live(resolve(_intent._target));
	const bool in_range = t && position(ship).distance_to(position(t)) <= _max_range;
	const bool want_aim = _intent._fire && in_range;
	// 推瞄仲裁：同向直接边瞄边喷；大角度机动按速度误差与真实帧时间短滞回切换。
	_mode_lock_left = std::max(0.0, _mode_lock_left - delta);
	const bool force_move = _intent._mode == Mode::TRAVEL || _intent._mode == Mode::FLEE ||
							_intent._mode == Mode::RETURN || (_intent._mode == Mode::ATTACK && !_intent._fire) ||
							(guard_ring && (!want_aim || escape));
	const bool both = dv_err <= .001 || std::abs(double(thrust_dir.angle_to(shot))) * 180.0 / NPC_PI < 34.0;
	if (_intent._mode == Mode::IDLE) {
		_commit_aim = false;
	} else if (force_move) {
		_commit_aim = false;
	} else if (!want_aim) {
		_commit_aim = false;
	} else if (both) {
		_commit_aim = true;
	} else {
		// 速度误差不大就继续瞄着当前目标。阈值低于此的切向修正不把机头拉开。
		const double high_err = guard_ring ? 62.0 : clamp(_profile._max_speed * 0.55, 180.0, 240.0);
		const double aim_angle_deg = std::abs(double(face.angle_to(shot))) * 180.0 / NPC_PI;
		const bool about_to_shoot = aim_angle_deg < 16.0 && (_can_fire || ready(ship, _primary_slot));
		if (_commit_aim) {
			if (need_thrust && dv_err > high_err && _mode_lock_left <= 0.0 && !about_to_shoot) {
				_commit_aim = false;
				// 给一次转向留够船体转完的时间，避免 0.2 秒来回扳、弧线扫过旁边的船。
				_mode_lock_left = 0.8;
			}
		} else {
			if (!need_thrust || (_mode_lock_left <= 0.0 && dv_err < high_err * 1.15)) {
				_commit_aim = true;
				_mode_lock_left = 1.0;
			}
		}
	}
	Vector2 raw = face;
	if (_intent._mode == Mode::IDLE) {
		raw = face;
		_thrusting = false;
		_thrust_strength = 0.0;
	} else if (_commit_aim) {
		raw = _intent._fire ? shot : thrust_dir;
		_thrusting = need_thrust && both && thrust_aligned(face, thrust_dir);
		if (_thrusting && guard_ring && inward(ship, raw))
			_thrusting = false;
		_thrust_strength = clamp(dv_err / std::max(accel * 0.45, 25.0), 0.28, 1.0);
	} else {
		raw = dv_err > 4.0 ? thrust_dir : (guard_ring ? orbit_heading(ship) : shot);
		_thrusting = need_thrust && thrust_aligned(face, thrust_dir);
		if (escape && _intent._thrust)
			_thrusting = face.dot(thrust_dir) > .15;
		_thrust_strength = escape ? 1.0 : clamp(dv_err / std::max(accel * 0.45, 25.0), 0.28, 1.0);
	}
	if (_thrusting && guard_ring && !escape) {
		bool near = _intent._contour ? _intent._sdf < 28.0
									 : position(ship).distance_to(_intent._center) < _intent._radius + 28.0;
		if (near && inward(ship, face))
			_thrusting = false;
	}
	if (raw.length_squared() < .0001)
		raw = face;
	raw = raw.normalized();
	if (_heading.length_squared() < .0001) {
		_heading = raw;
	} else {
		// 跟随船体真实转向能力，不再用过低的固定 200°/s 拖慢战机瞄准。
		const double step = std::max(_rot_speed * 1.35, 7.5) * delta;
		_heading = Vector2::from_angle(
			to_real(_heading.angle() + clamp(wrap(double(raw.angle()) - double(_heading.angle())), -step, step)));
	}
	// 仅在战斗瞄准态施加轻微连续噪声，巡航与和平护航保持零噪声。
	const bool apply_noise =
		_intent._mode != Mode::TRAVEL && !(guard_ring && !_intent._fire) && _intent._mode != Mode::IDLE;
	if (apply_noise && !_rng.is_null() && _profile._noise > .001) {
		const double sigma = _profile._noise * NPC_PI / 180.0 * (_commit_aim ? 0.35 : 0.65);
		const double u = std::max(double(_rng->randf()), 1e-6), v = _rng->randf();
		_noise_rad += -_noise_rad * std::min(delta / .45, 1.0);
		_noise_rad += std::sqrt(-2.0 * std::log(u)) * std::cos(NPC_TAU * v) * sigma * std::sqrt(delta / .45) * .22;
		_noise_rad = clamp(_noise_rad, -sigma * 2.0, sigma * 2.0);
	} else {
		_noise_rad = 0.0;
	}
	_aim = _heading.rotated(to_real(_noise_rad));
	_aim = _aim.length_squared() < .0001 ? face : _aim.normalized();
	_was_thrusting = _thrusting;
}
