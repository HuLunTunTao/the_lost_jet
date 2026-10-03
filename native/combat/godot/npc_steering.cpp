#include "npc_runtime.h"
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
static Vector2 arrive(Vector2 from, Vector2 to, double speed, double slow = 140) {
	Vector2 d = to - from;
	double len = d.length();
	return len < 1 ? Vector2() : d * to_real(speed * std::min(len / std::max(slow, 1.0), 1.0) / len);
}
static Vector2 limit_ff(Vector2 v, Vector2 ff, double speed) {
	if (v.length() <= speed)
		return v;
	if (ff.length() >= speed)
		return ff.limit_length(to_real(speed));
	return ff + (v - ff).limit_length(to_real(speed - ff.length()));
}
// NOLINTNEXTLINE(bugprone-easily-swappable-parameters) 五个同型向量按位置传递是既有调用契约，重排会降低调用点可读性
static Vector2 contour_velocity(Vector2 from, Vector2 slot, Vector2 closest, Vector2 normal, double sdf, Vector2 ff,
								double speed) {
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
		blocked = grid_value->call("is_blocked", position(ship) + dir * to_real(d));
		if (blocked)
			break;
	}
	if (!blocked)
		return v;
	Vector2 best = v;
	int best_clear = -1;
	std::array<double, 4> angles{avoid_sign * .61, -avoid_sign * .61, avoid_sign * 1.05, -avoid_sign * 1.05};
	for (double angle : angles) {
		Vector2 candidate = dir.rotated(to_real(angle));
		int clear = 0;
		for (double d : samples) {
			if (!grid_value)
				return v;
			if (!bool(grid_value->call("is_blocked", position(ship) + candidate * to_real(d))))
				++clear;
		}
		if (clear > best_clear) {
			best_clear = clear;
			best = candidate * v.length();
			avoid_sign = angle > 0 ? 1 : -1;
		}
	}
	return best;
}
Vector2 Impl::desired_velocity(Object *ship, double speed) {
	Vector2 pos = position(ship);
	ObjectValue grid(resolve(intent.grid));
	if (intent.mode == Mode::IDLE)
		return Vector2();
	if (intent.mode == Mode::GUARD && intent.radius > 1)
		return intent.contour
				   ? contour_velocity(pos, intent.goal, intent.closest, intent.normal, intent.sdf, intent.ff, speed)
				   : orbit_velocity(pos, intent.center, intent.goal, intent.radius, intent.ff, speed);
	if (intent.mode == Mode::GUARD && intent.ff.length() <= 6)
		return arrive(pos, intent.goal, speed);
	if (intent.mode == Mode::TRAVEL || intent.mode == Mode::GUARD) {
		Vector2 ff = intent.ff, to = intent.goal - pos, v;
		if (ff.length() < 6)
			v = to.length() < 26 ? Vector2() : arrive(pos, intent.goal, speed * .6);
		else {
			Vector2 heading = ff.normalized();
			double along = to.dot(heading);
			Vector2 lateral = to - heading * to_real(along);
			double correction = along >= 0	   ? std::min(along * 1.1, speed * .6)
								: along > -420 ? std::max(along * 1.1, -double(ff.length()))
											   : along * 1.1;
			v = ff + heading * to_real(correction) + (lateral * 1.4).limit_length(to_real(speed * .45));
		}
		if (v.length() > speed)
			v = v.limit_length(to_real(speed));
		if (v.length() > 8) {
			Vector2 ahead = v.normalized(), lat(-ahead.y, ahead.x);
			v -= lat * velocity(ship).dot(lat) * .35;
			if (v.length() > speed)
				v = v.limit_length(to_real(speed));
		}
		return grid ? avoid(ship, v, grid) : v;
	}
	if (intent.mode == Mode::FLEE) {
		Vector2 d = intent.goal - pos;
		if (d.length_squared() < .0001)
			d = facing(ship);
		Vector2 v = d.normalized() * to_real(speed);
		return grid ? avoid(ship, v, grid) : v;
	}
	if (intent.mode == Mode::RETURN || (intent.mode == Mode::ATTACK && !intent.fire)) {
		Vector2 goal = intent.goal;
		if (grid && grid->has_method("has_line_of_sight") && !bool(grid->call("has_line_of_sight", pos, goal)) &&
			grid) {
			PackedVector2Array path = grid->call("find_path", pos, goal, false);
			if (path.size() >= 2)
				goal = path[1];
		}
		Vector2 v = arrive(pos, goal, speed * .85);
		return grid ? avoid(ship, v, grid) : v;
	}
	Vector2 v = arrive(pos, intent.goal, speed);
	Object *t = live(resolve(intent.target));
	intent.target = id(t);
	if (!t)
		return v;
	Object *host = host_building(t);
	Vector2 offset = pos - position(host ? host : t);
	double dist = offset.length();
	Vector2 radial = dist > .001 ? offset / to_real(dist) : Vector2(1, 0), tangent(-radial.y, radial.x);
	double along = tangent.dot(velocity(ship));
	if (orbit_sign == 0)
		orbit_sign = along >= 0 ? 1 : -1;
	else if (along * orbit_sign < -45)
		orbit_sign *= -1;
	double error = std::abs(dist - intent.range);
	if (error < 36)
		v = Vector2();
	double weight = 1 - clamp(error / std::max(intent.range, 1.0), 0, 1);
	if (error < 36)
		weight = 1;
	Vector2 mixed =
		v * to_real(1 - weight * .45) + tangent * to_real(orbit_sign) * to_real(speed) * .55 * to_real(weight);
	return mixed.length() > speed ? mixed.limit_length(to_real(speed)) : mixed;
}
Vector2 Impl::orbit_heading(Object *ship) {
	if (intent.contour && intent.normal.length_squared() > .0001) {
		Vector2 n = intent.normal.normalized(), tan(-n.y, n.x);
		if (tan.dot(intent.goal - intent.closest) < 0)
			tan = -tan;
		return tan.length_squared() > .0001 ? tan.normalized() : n;
	}
	Vector2 from = position(ship) - intent.center;
	if (from.length_squared() <= 1) {
		Vector2 out = intent.goal - intent.center;
		return out.length_squared() > 1 ? out.normalized() : facing(ship);
	}
	Vector2 radial = from.normalized(), to = intent.goal - position(ship), tan = to - radial * to.dot(radial);
	return tan.length_squared() > 1 ? tan.normalized() : Vector2(-radial.y, radial.x);
}
Vector2 Impl::outward(Vector2 from) const {
	return intent.contour && intent.normal.length_squared() > .0001 ? intent.normal.normalized()
		   : from.length_squared() > .0001							? from.normalized()
																	: Vector2(1, 0);
}
bool Impl::inward(Object *ship, Vector2 direction) {
	if (direction.length_squared() < .0001)
		return false;
	if (intent.contour && intent.normal.length_squared() > .0001)
		return direction.normalized().dot(-intent.normal.normalized()) > .18;
	Vector2 from = position(ship) - intent.center;
	return from.length_squared() >= 1 && direction.normalized().dot(-from.normalized()) > .18;
}
Vector2 Impl::reject_inward(Object *ship, Vector2 direction) {
	if (direction.length_squared() < .0001)
		return direction;
	Vector2 radial;
	bool near;
	if (intent.contour) {
		radial = outward(position(ship) - intent.center);
		near = intent.sdf < 28;
	} else {
		Vector2 from = position(ship) - intent.center;
		double dist = from.length();
		if (dist < 1)
			return direction;
		radial = from / to_real(dist);
		near = dist <= intent.radius + 28;
	}
	if (!near)
		return direction;
	double inward_speed = direction.normalized().dot(-radial);
	if (inward_speed <= 0)
		return direction;
	Vector2 stripped = direction.normalized() + radial * to_real(inward_speed);
	return stripped.length_squared() < .0001 ? Vector2(-radial.y, radial.x) : stripped.normalized();
}
Vector2 Impl::shot_direction(Object *ship, double delta) {
	Object *t = live(resolve(intent.target));
	intent.target = id(t);
	if (t) {
		if (aim_point != Vector2()) {
			Vector2 p = aim_point;
			if (intent.fire) {
				if (id(t) != aim_target || smooth_aim == Vector2()) {
					aim_target = id(t);
					smooth_aim = p;
				} else
					smooth_aim = smooth_aim.lerp(p, to_real(1 - std::exp(-delta / .14)));
				p = smooth_aim;
			}
			Vector2 to = p - position(ship);
			if (to.length_squared() > .0001)
				return to.normalized();
		}
		Vector2 to = position(t) - position(ship);
		if (to.length_squared() > .0001)
			return to.normalized();
	}
	if (intent.radius > 1)
		return orbit_heading(ship);
	Vector2 goal = intent.goal - position(ship);
	return goal.length_squared() > 1 ? goal.normalized() : facing(ship);
}
bool Impl::thrust_aligned(Vector2 face, Vector2 direction) const {
	return direction.length_squared() >= .0001 &&
		   std::abs(double(face.angle_to(direction))) * 180 / NPC_PI < (was_thrusting ? 62.0 : 50.0);
}
void Impl::steer(Object *ship, double delta, bool full) {
	delta = std::max(delta, .0001);
	intent.target = id(live(resolve(intent.target)));
	Vector2 face = facing(ship), raw;
	if (full) {
		Vector2 desired = desired_velocity(ship, profile.max_speed);
		v_smooth =
			v_smooth.length_squared() < .0001 ? desired : v_smooth.lerp(desired, to_real(1 - std::exp(-delta / .16)));
		Vector2 shot = shot_direction(ship, delta), go = shot;
		double on = intent.radius > 1 ? 10 : 14, off = intent.radius > 1 ? 6 : 8;
		if (v_smooth.length() > on)
			use_velocity = true;
		else if (v_smooth.length() < off)
			use_velocity = false;
		if (intent.radius > 1)
			go = reject_inward(ship, use_velocity ? v_smooth.normalized() : orbit_heading(ship));
		else if (use_velocity)
			go = v_smooth.normalized();
		else if (!intent.fire) {
			Vector2 to = intent.goal - position(ship);
			go = to.length_squared() > 1 ? to.normalized() : face;
		}
		double along = velocity(ship).dot(go), wanted = v_smooth.length(),
			   over = std::min(18.0, std::max(wanted * .35, 6.0));
		double on_margin = std::min(28.0, std::max(wanted * .45, 4.0)),
			   off_margin = std::min(10.0, std::max(on_margin * .4, 2.0));
		bool need =
				 intent.thrust && along <= wanted + over && along < wanted - (was_thrusting ? off_margin : on_margin),
			 escape = false;
		if (intent.radius > 1) {
			Vector2 from = position(ship) - intent.center;
			double dist = from.length();
			if (intent.contour) {
				Vector2 n = outward(from);
				if (intent.sdf < 0 && (velocity(ship).dot(-n) > 12 || intent.sdf < -8)) {
					go = n;
					need = intent.thrust;
					escape = true;
				}
			} else if (dist > 1 && dist < intent.radius) {
				Vector2 radial = from / to_real(dist);
				if (velocity(ship).dot(-radial) > 12 || dist < intent.radius * .85) {
					go = radial;
					need = intent.thrust;
					escape = true;
				}
			}
		}
		Object *t = live(resolve(intent.target));
		bool in_range = t && position(ship).distance_to(position(t)) <= max_range;
		bool want_aim = intent.fire && in_range && (can_fire || ready(ship, primary_slot));
		if (intent.mode == Mode::TRAVEL || (intent.mode == Mode::ATTACK && !intent.fire) || intent.mode == Mode::FLEE ||
			intent.mode == Mode::RETURN || (intent.mode == Mode::GUARD && intent.radius > 1 && (!want_aim || escape))) {
			commit_aim = false;
			thrust_left = std::max(thrust_left, .05);
		}
		bool both = std::abs(double(go.angle_to(shot))) * 180 / NPC_PI < 28;
		if (commit_aim) {
			shoot_left -= delta;
			if (shoot_left <= 0 && need && !both) {
				commit_aim = false;
				thrust_left = .4;
			}
		} else {
			thrust_left -= delta;
			if (thrust_left <= 0) {
				if (want_aim && (!need || both)) {
					commit_aim = true;
					shoot_left = .5;
				} else if (!need && !want_aim) {
					commit_aim = true;
					shoot_left = 0;
				}
			}
		}
		if (commit_aim) {
			raw = intent.fire ? shot : go;
			thrusting = need && both && thrust_aligned(face, raw);
			if (thrusting && intent.radius > 1 && inward(ship, shot))
				thrusting = false;
		} else {
			raw = go;
			thrusting = need && thrust_aligned(face, go);
			if (escape && intent.thrust)
				thrusting = face.dot(go) > .15;
		}
		bool near = intent.contour && intent.sdf < 28;
		if (!near)
			near = position(ship).distance_to(intent.center) < intent.radius + 28;
		if (thrusting && intent.radius > 1 && near && inward(ship, face))
			thrusting = false;
		if (raw.length_squared() < .0001)
			raw = face;
		want_speed = need;
	} else {
		Vector2 shot = shot_direction(ship, delta);
		if (commit_aim && intent.fire)
			raw = shot;
		else if (intent.radius > 1)
			// 与完整决策沿用同一移动方向；近距离仍执行防穿心投影。
			raw = reject_inward(ship, use_velocity ? v_smooth.normalized() : orbit_heading(ship));
		else if (use_velocity && v_smooth.length_squared() >= 36)
			raw = v_smooth.normalized();
		else {
			Vector2 goal = intent.goal - position(ship);
			raw = goal.length_squared() > 1 ? goal.normalized() : shot.length_squared() > .0001 ? shot : face;
		}
	}
	const bool follow_velocity = intent.mode == Mode::GUARD && intent.radius > 1 && !intent.fire;
	if (follow_velocity) {
		// 速度目标不是推力方向：必须抵消已有横向惯性，否则围绕移动目标持续漂移。
		// 转弯及接近速度受真实推进能力约束，不能以配置最高速度冲进小护航圈。
		double acceleration = std::max(number(ship, "propulsion_acceleration"), 1.0);
		const bool contour = intent.contour && intent.normal.length_squared() > .0001;
		double gap =
			std::max(contour ? intent.sdf : double(position(ship).distance_to(intent.center)) - intent.radius, 0.0);
		double relative_limit = std::min(profile.max_speed, std::max(std::sqrt(acceleration * intent.radius) * .8,
																	 std::sqrt(2 * acceleration * gap) * .65));
		Vector2 relative = (v_smooth - intent.ff).limit_length(static_cast<real_t>(relative_limit));
		Vector2 offset = position(ship) - intent.center;
		double distance = offset.length();
		if (distance > 1) {
			Vector2 radial = contour ? intent.normal.normalized() : offset / static_cast<real_t>(distance);
			double inward_speed = std::max(-double((velocity(ship) - intent.ff).dot(radial)), 0.0);
			// 提前抵消惯性；几何方向不穿心并不意味着已经向内运动的船能够及时停下。
			double stopping = inward_speed * inward_speed / (2 * acceleration) + inward_speed * .3;
			if ((contour ? intent.sdf + intent.radius * (1.0 - .72) : distance - intent.radius * .72) < stopping)
				relative = (relative +
							radial * static_cast<real_t>(std::max(relative_limit - double(relative.dot(radial)), 0.0)))
							   .limit_length(static_cast<real_t>(relative_limit));
		}
		Vector2 desired = (intent.ff + relative).limit_length(static_cast<real_t>(profile.max_speed));
		Vector2 correction = desired - velocity(ship);
		want_speed = intent.thrust && correction.length() > 6;
		raw = correction.length_squared() > .0001 ? correction.normalized() : face;
	}
	if (raw.length_squared() >= .0001) {
		raw = raw.normalized();
		if (heading.length_squared() < .0001)
			heading = raw;
		else {
			double step = (commit_aim && intent.fire ? 200 : 420) * NPC_PI / 180 * delta;
			heading = Vector2::from_angle(
				to_real(heading.angle() + clamp(wrap(double(raw.angle()) - double(heading.angle())), -step, step)));
		}
	}
	if (!full || follow_velocity)
		thrusting = want_speed && thrust_aligned(face, heading);
	if (intent.mode != Mode::TRAVEL && !commit_aim) {
		if (rng.is_null() || profile.noise <= .001)
			noise_rad = 0;
		else {
			double sigma = profile.noise * NPC_PI / 180;
			double u = std::max(double(rng->randf()), 1e-6), v = rng->randf();
			noise_rad += -noise_rad * (delta / .5);
			noise_rad += std::sqrt(-2 * std::log(u)) * std::cos(NPC_TAU * v) * sigma * std::sqrt(delta / .5) * .28;
			noise_rad = clamp(noise_rad, -sigma * 2.2, sigma * 2.2);
		}
	} else if (commit_aim)
		noise_rad += (0 - noise_rad) * (1 - std::exp(-delta / .08));
	else
		noise_rad = 0;
	aim = heading.rotated(to_real(noise_rad));
	aim = aim.length_squared() < .0001 ? face : aim.normalized();
	was_thrusting = thrusting;
}
