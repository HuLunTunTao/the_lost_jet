#include "godot/projectile/projectile_simulation.h"
#include "core/projectile_draw.h"
#include "godot/candidate/combat_candidate_query.h"
#include "godot/shared/combat_support.h"
#include <algorithm>
#include <cmath>
#include <godot_cpp/classes/capsule_shape2d.hpp>
#include <godot_cpp/classes/circle_shape2d.hpp>
#include <godot_cpp/classes/physics_direct_space_state2d.hpp>
#include <godot_cpp/classes/physics_ray_query_parameters2d.hpp>
#include <godot_cpp/classes/rectangle_shape2d.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <limits>

namespace {
using namespace godot;
using combat::ProjectileState;
Vector2 vec(combat::Vec2 p) {
	return {p.x, p.y};
}
combat::Vec2 value(Vector2 p) {
	return {p.x, p.y};
}
double segment_distance(Vector2 p, Vector2 a, Vector2 b) {
	const Vector2 ab = b - a;
	const double length = ab.length_squared();
	const double t = length > 0.0001 ? std::clamp(double((p - a).dot(ab)) / length, 0.0, 1.0) : 0.0;
	return p.distance_squared_to(a + ab * npc::to_real(t));
}
double max_scale(const Transform2D &xf) {
	const auto s = xf.get_scale();
	return std::max(std::abs(double(s.x)), std::abs(double(s.y)));
}
// 与 NpcHull.sdf_shape 相同的近似和运算顺序；不引入精确扫掠改变命中集合。
double sdf(const npc::Shape &item, Vector2 p) {
	const auto &xf = item.xf;
	if (auto *circle = Object::cast_to<CircleShape2D>(item.shape.ptr())) {
		const double radius = circle->get_radius() * max_scale(xf) + 7.0;
		return double(p.distance_to(xf.get_origin())) - std::max(radius, 1.0);
	}
	const auto scale = xf.get_scale();
	const Vector2 local = (p - xf.get_origin()).rotated(-xf.get_rotation());
	if (auto *rect = Object::cast_to<RectangleShape2D>(item.shape.ptr())) {
		const auto half = rect->get_size() * npc::to_real(0.5);
		const Vector2 extent(std::abs(half.x * scale.x), std::abs(half.y * scale.y));
		const Vector2 q(std::abs(local.x) - extent.x, std::abs(local.y) - extent.y);
		return (q.x > 0 && q.y > 0 ? double(q.length()) : std::max(double(q.x), double(q.y))) - 7.0;
	}
	if (auto *capsule = Object::cast_to<CapsuleShape2D>(item.shape.ptr())) {
		const double radius = capsule->get_radius() * max_scale(xf);
		const double height = capsule->get_height() * std::abs(double(scale.y));
		const double half_segment = std::max(height * 0.5 - radius, 0.0);
		const Vector2 d = local - Vector2(0, npc::to_real(std::clamp(double(local.y), -half_segment, half_segment)));
		const double distance = d.length();
		return (distance <= 0.0001 ? -radius : distance - radius) - 7.0;
	}
	return double(p.distance_to(xf.get_origin())) - std::max(16.0 * max_scale(xf) + 7.0, 1.0);
}
bool body_hit(uint64_t handle, Vector2 a, Vector2 b) {
	Object *body = npc::resolve(handle);
	auto *node = Object::cast_to<Node2D>(body);
	if (!node) {
		return false;
	}
	const bool ship = npc::kind(body, "Ship");
	if (ship || node->is_in_group("station_turret")) {
		const Vector2 origin = node->get_global_position();
		double radius = 24.0;
		if (ship) {
			radius = std::max(double(body->call("hull_radius")), 16.0);
			if (!npc::resolve(handle)) {
				return false;
			}
		} else {
			const auto scale = node->get_global_scale();
			radius = 30.0 * std::max(std::abs(double(scale.x)), std::abs(double(scale.y)));
		}
		radius += 7.0;
		return segment_distance(origin, a, b) <= radius * radius;
	}
	const auto shapes = npc::shapes(body);
	for (const auto &shape : shapes) {
		if (sdf(shape, a) <= 0 || sdf(shape, b) <= 0) {
			return true;
		}
		if (auto *circle = Object::cast_to<CircleShape2D>(shape.shape.ptr())) {
			// 原 _shape_hits 对此处使用有符号 max scale，保持现有边界行为。
			const auto scale = shape.xf.get_scale();
			const double radius = circle->get_radius() * std::max(double(scale.x), double(scale.y)) + 7.0;
			if (segment_distance(shape.xf.get_origin(), a, b) <= radius * radius) {
				return true;
			}
		} else if (sdf(shape, (a + b) * npc::to_real(0.5)) <= 0) {
			return true;
		}
	}
	return false;
}
// cancelled 借用模拟器成员，必须观察回调内取消；调用均传 _cancel_requested，合同验证取消后零结算。
// NOLINTNEXTLINE(bugprone-easily-swappable-parameters)
bool try_target(const ProjectileState &bullet, uint64_t handle, Vector2 a, Vector2 b, uint64_t bridge_id,
				const bool &cancelled) {
	Object *target = npc::resolve(handle);
	auto *node = Object::cast_to<Node>(target);
	if (!node || !npc::kind(target, "Combatant") || handle == bullet.owner || (bullet.host && handle == bullet.host)) {
		return false;
	}
	if (bullet.host && node->is_in_group("station_turret") && npc::id(node->get_parent()) == bullet.host) {
		return false;
	}
	const auto team = npc::integer(target, "team_id");
	if (!npc::resolve(handle) || team == bullet.team || !body_hit(handle, a, b)) {
		return false;
	}
	Object *bridge = npc::resolve(bridge_id);
	target = npc::resolve(handle);
	if (!bridge || !target || cancelled) {
		return false;
	}
	bridge->call("_native_apply_damage", target, double(bullet.damage), bullet.damage_type);
	return true;
}
} // namespace

void ProjectileSimulation::_bind_methods() {
	using godot::ClassDB;
	ClassDB::bind_method(godot::D_METHOD("spawn", "parameters"), &ProjectileSimulation::spawn);
	ClassDB::bind_method(godot::D_METHOD("tick", "delta", "roster", "buildings", "space", "bridge"),
						 &ProjectileSimulation::tick);
	ClassDB::bind_method(godot::D_METHOD("clear"), &ProjectileSimulation::clear);
	ClassDB::bind_method(godot::D_METHOD("count"), &ProjectileSimulation::count);
	ClassDB::bind_method(godot::D_METHOD("idle_count"), &ProjectileSimulation::idle_count);
	ClassDB::bind_method(godot::D_METHOD("retired_count"), &ProjectileSimulation::retired_count);
	ClassDB::bind_method(godot::D_METHOD("position", "index"), &ProjectileSimulation::position);
	ClassDB::bind_method(godot::D_METHOD("inspect", "index"), &ProjectileSimulation::inspect);
	ClassDB::bind_method(godot::D_METHOD("set_lifetime", "index", "life"), &ProjectileSimulation::set_lifetime);
	ClassDB::bind_method(godot::D_METHOD("get_last_error"), &ProjectileSimulation::get_last_error);
	ClassDB::bind_method(godot::D_METHOD("build_draw", "world_to_local", "capacity", "offset"),
						 &ProjectileSimulation::build_draw);
}
bool ProjectileSimulation::spawn(const godot::Dictionary &p) {
	using namespace godot;
	_error = "invalid spawn input";
	for (const char *key : {"origin", "direction"}) {
		if (p.get(key, Variant()).get_type() != Variant::VECTOR2) {
			return false;
		}
	}
	for (const char *key : {"team", "damage", "damage_type", "owner", "host"}) {
		if (p.get(key, Variant()).get_type() != Variant::INT) {
			return false;
		}
	}
	const Vector2 origin = p["origin"];
	Vector2 direction = p["direction"];
	if (p.get("color", Variant()).get_type() != Variant::COLOR ||
		(p.get("speed", Variant()).get_type() != Variant::INT &&
		 p.get("speed", Variant()).get_type() != Variant::FLOAT)) {
		return false;
	}
	const Color color = p["color"];
	const double speed = p["speed"];
	const Variant life_value = p.get("life", 5.0);
	if (life_value.get_type() != Variant::FLOAT && life_value.get_type() != Variant::INT) {
		return false;
	}
	const double life = life_value;
	const int64_t team = p["team"], damage = p["damage"], type = p["damage_type"];
	if (!std::isfinite(life) || life < 0 || life > std::numeric_limits<float>::max() || !origin.is_finite() ||
		!direction.is_finite() || !std::isfinite(speed) || std::abs(speed) > 1e6 || !std::isfinite(color.r) ||
		!std::isfinite(color.g) || !std::isfinite(color.b) || !std::isfinite(color.a) || team < INT32_MIN ||
		team > INT32_MAX || damage < INT32_MIN || damage > INT32_MAX || type < 0 || type > 3) {
		return false;
	}
	// 低频发射经引擎内建 normalized，避免宿主与 godot-cpp 编译方式的末位差异。
	direction = double(Variant(direction).call("length_squared")) < 0.0001
					? Vector2(1, 0)
					: Vector2(Variant(direction).call("normalized"));
	ProjectileState state;
	state.life = static_cast<float>(life);
	state.position = value(origin);
	state.velocity = value(direction * npc::to_real(speed));
	state.color[0] = color.r;
	state.color[1] = color.g;
	state.color[2] = color.b;
	state.color[3] = color.a;
	// 范围已按原 PackedInt32Array 协议验证。
	state.team = static_cast<int32_t>(team);
	state.damage = static_cast<int32_t>(damage);
	state.damage_type = static_cast<int32_t>(type);
	state.owner = static_cast<uint64_t>(int64_t(p["owner"]));
	state.host = static_cast<uint64_t>(int64_t(p["host"]));
	if (!_storage.append(state)) {
		_error = "projectile capacity overflow";
		return false;
	}
	_error = "";
	return true;
}

// Godot ABI 的 Variant 与数值/Array 可互转；绑定参数具名，内部调用不依赖位置重排。
// NOLINTNEXTLINE(bugprone-easily-swappable-parameters)
bool ProjectileSimulation::tick(double delta, const godot::Variant &roster_value, const godot::Array &buildings,
								const godot::Variant &space_value, const godot::Variant &bridge_value) {
	using namespace godot;
	if (_ticking) {
		_tick_rejected = true;
		_cancel_requested = true;
		_error = "reentrant projectile tick";
		return false;
	}
	if (!std::isfinite(delta) || delta < 0) {
		_error = "invalid or reentrant projectile tick";
		return false;
	}
	Object *bridge = npc::validated_object(bridge_value);
	if (!bridge || !bridge->has_method("_native_apply_damage")) {
		_error = "missing damage bridge";
		return false;
	}
	const uint64_t bridge_id = npc::id(bridge);
	const uint64_t roster_id = npc::id(npc::validated_object(roster_value));
	const uint64_t space_id = npc::id(npc::validated_object(space_value));
	_ticking = true;
	_tick_rejected = false;
	_cancel_requested = false;
	_retired = 0;
	_error = "";
	bool ok = true;
	std::size_t index = 0;
	while (index < _storage.size() && !_cancel_requested && npc::resolve(bridge_id)) {
		_storage.at(index).life = static_cast<float>(double(_storage.at(index).life) - delta);
		if (_storage.at(index).life <= 0) {
			_storage.retire(index);
			++_retired;
			continue;
		}
		// 命中回调可 spawn 扩容；只借用数值副本，结束后按索引重新获取状态。
		const ProjectileState bullet = _storage.at(index);
		const Vector2 travel = vec(bullet.velocity) * npc::to_real(delta);
		const double distance = travel.length();
		const double step_count = distance > 24.0 ? std::max(1.0, std::ceil(distance / 24.0)) : 1.0;
		if (!travel.is_finite() || step_count > INT32_MAX) {
			_error = "projectile travel overflow";
			ok = false;
			break;
		}
		// step_count 有限且在[1,INT32_MAX]。
		const auto steps = static_cast<int32_t>(step_count);
		const Vector2 step = travel / npc::to_real(step_count);
		_candidates.clear();
		Object *roster = npc::resolve(roster_id);
		if (roster) {
			Variant prepared = roster->call("prepare_projectile_query", vec(bullet.position), 88.0 + distance);
			if (prepared.get_type() == Variant::INT && int64_t(prepared) < 0) {
				_error = "candidate index preparation failed";
				ok = false;
				break;
			}
			Ref<CombatCandidateQuery> query(Object::cast_to<CombatCandidateQuery>(npc::validated_object(prepared)));
			if (prepared.get_type() != Variant::NIL && query.is_null()) {
				_error = "invalid candidate adapter result";
				ok = false;
				break;
			}
			if (query.is_valid()) {
				_candidate_ids.clear();
				if (!query->query_ids(vec(bullet.position), 88.0 + distance, _candidate_ids)) {
					_error = "native candidate query failed";
					ok = false;
					break;
				}
				for (const auto id : _candidate_ids) {
					if (_cancel_requested) {
						break;
					}
					if (auto *live = npc::live(npc::resolve(static_cast<uint64_t>(id)))) {
						_candidates.push_back(npc::id(live));
					}
				}
			} else {
				Array near;
				roster = npc::resolve(roster_id);
				if (roster) {
					roster->call("collect_near", vec(bullet.position), 88.0 + distance, near);
				}
				for (int64_t n = 0; n < near.size(); ++n) {
					if (auto *object = npc::validated_object(near[n])) {
						_candidates.push_back(npc::id(object));
					}
				}
			}
		}
		if (_cancel_requested || !npc::resolve(bridge_id)) {
			break;
		}
		Vector2 a = vec(bullet.position);
		bool hit = false;
		for (int32_t s = 0; s < steps && !hit && !_cancel_requested; ++s) {
			const Vector2 b = a + step;
			for (const auto id : _candidates) {
				Object *target = npc::resolve(id);
				if (target && !npc::kind(target, "Building") &&
					try_target(bullet, id, a, b, bridge_id, _cancel_requested)) {
					hit = true;
					break;
				}
			}
			for (int64_t n = 0; n < buildings.size() && !hit && !_cancel_requested; ++n) {
				Object *target = npc::validated_object(buildings[n]);
				if (Object::cast_to<Node2D>(target) && a.distance_squared_to(npc::position(target)) <= 250000.0) {
					hit = try_target(bullet, npc::id(target), a, b, bridge_id, _cancel_requested);
				}
			}
			if (!hit && !_cancel_requested) {
				auto *space = Object::cast_to<PhysicsDirectSpaceState2D>(npc::resolve(space_id));
				if (space) {
					Ref<PhysicsRayQueryParameters2D> ray = PhysicsRayQueryParameters2D::create(a, b);
					ray->set_collision_mask(4);
					ray->set_collide_with_areas(false);
					ray->set_collide_with_bodies(true);
					ray->set_hit_from_inside(true);
					Dictionary result = space->intersect_ray(ray);
					Object *target = npc::validated_object(result.get("collider", Variant()));
					if (target && !npc::kind(target, "Combatant")) {
						hit = true;
						bridge = npc::resolve(bridge_id);
						if (bridge && target->has_method("hit")) {
							bridge->call("_native_apply_damage", target, double(bullet.damage), bullet.damage_type);
						}
					}
				}
			}
			a = b;
		}
		if (_cancel_requested || !npc::resolve(bridge_id)) {
			break;
		}
		_storage.at(index).position = value(a);
		if (hit) {
			_storage.retire(index);
			++_retired;
		} else {
			++index;
		}
	}
	if (!npc::resolve(bridge_id)) {
		_error = "damage bridge released during callback";
		ok = false;
	}
	if (_tick_rejected) {
		_error = "reentrant projectile tick rejected";
		ok = false;
	}
	_ticking = false;
	if (_clear_requested) {
		_storage.clear();
		_clear_requested = false;
		_error = "simulation cleared during callback";
		ok = false;
	}
	return ok;
}
void ProjectileSimulation::clear() {
	if (_ticking) {
		_clear_requested = true;
		_cancel_requested = true;
		return;
	}
	_storage.clear();
	_draw_buffer = godot::PackedFloat32Array();
}
int64_t ProjectileSimulation::count() const {
	return static_cast<int64_t>(_storage.size());
}
int64_t ProjectileSimulation::idle_count() const {
	return static_cast<int64_t>(_storage.capacity() - _storage.size());
}
int64_t ProjectileSimulation::retired_count() const {
	return _retired;
}
godot::Vector2 ProjectileSimulation::position(int64_t index) const {
	return index < 0 || static_cast<uint64_t>(index) >= _storage.size()
			   ? godot::Vector2(std::numeric_limits<godot::real_t>::infinity(),
								std::numeric_limits<godot::real_t>::infinity())
			   : vec(_storage.at(static_cast<std::size_t>(index)).position);
}
godot::Dictionary ProjectileSimulation::inspect(int64_t index) const {
	godot::Dictionary result;
	if (index >= 0 && static_cast<uint64_t>(index) < _storage.size()) {
		const auto &p = _storage.at(static_cast<std::size_t>(index));
		result["position"] = vec(p.position);
		result["velocity"] = vec(p.velocity);
		result["life"] = double(p.life);
		result["damage"] = p.damage;
	}
	return result;
}
bool ProjectileSimulation::set_lifetime(int64_t index, double life) {
	if (index < 0 || static_cast<uint64_t>(index) >= _storage.size() || !std::isfinite(life) ||
		std::abs(life) > std::numeric_limits<float>::max()) {
		return false;
	}
	_storage.at(static_cast<std::size_t>(index)).life = static_cast<float>(life);
	return true;
}
godot::String ProjectileSimulation::get_last_error() const {
	return _error;
}
godot::Dictionary ProjectileSimulation::build_draw(const godot::Transform2D &xf, int64_t capacity,
												   godot::Vector2 offset) {
	godot::Dictionary result;
	result["ok"] = false;
	if (capacity < 0 || capacity > INT64_MAX / 48 || !xf.is_finite() || !offset.is_finite()) {
		result["error"] = "invalid draw input";
		return result;
	}
	if (_draw_buffer.size() != capacity * 12 && _draw_buffer.resize(capacity * 12) != godot::OK) {
		result["error"] = "draw allocation failed";
		return result;
	}
	float *output = _draw_buffer.ptrw();
	const auto written = std::min(_storage.size(), static_cast<std::size_t>(capacity));
	const combat::DrawTransform transform{{xf[0].x, xf[0].y}, {xf[1].x, xf[1].y}, {xf[2].x, xf[2].y}};
	godot::Vector2 minimum(std::numeric_limits<godot::real_t>::infinity(),
						   std::numeric_limits<godot::real_t>::infinity());
	godot::Vector2 maximum = -minimum;
	for (std::size_t i = 0; i < written; ++i) {
		const auto &p = _storage.at(i);
		const auto instance = combat::build_instance(p.position, p.velocity, p.color, transform, value(offset));
		for (const auto v : instance.values) {
			if (!std::isfinite(v)) {
				result["error"] = "draw transform overflow";
				return result;
			}
		}
		std::copy_n(instance.values, 12, output + i * 12);
		minimum = minimum.min(vec(instance.origin));
		maximum = maximum.max(vec(instance.origin));
	}
	result["ok"] = true;
	result["buffer"] = _draw_buffer;
	result["written"] = static_cast<int64_t>(written);
	result["min"] = written ? minimum : godot::Vector2();
	result["max"] = written ? maximum : godot::Vector2();
	return result;
}
