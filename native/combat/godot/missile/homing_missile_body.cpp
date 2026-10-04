#include "godot/missile/homing_missile_body.h"
#include "godot/shared/combat_support.h"
#include <algorithm>
#include <cmath>
#include <godot_cpp/classes/kinematic_collision2d.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/utility_functions.hpp>

using namespace godot;
namespace {
bool finite(Vector2 value) {
	return std::isfinite(value.x) && std::isfinite(value.y);
}
bool number(const Dictionary &p, const char *key) {
	const Variant v = p.get(key, Variant());
	return (v.get_type() == Variant::FLOAT || v.get_type() == Variant::INT) && std::isfinite(double(v));
}
HomingMissileBody *body(uint64_t id) {
	auto *result = Object::cast_to<HomingMissileBody>(npc::resolve(id));
	return result && !result->is_queued_for_deletion() ? result : nullptr;
}
} // namespace

void HomingMissileBody::_bind_methods() {
	ClassDB::bind_method(D_METHOD("configure_motion", "parameters"), &HomingMissileBody::configure_motion);
	ClassDB::bind_method(D_METHOD("step", "delta"), &HomingMissileBody::step);
	ClassDB::bind_method(D_METHOD("get_lifetime"), &HomingMissileBody::get_lifetime);
	ClassDB::bind_method(D_METHOD("set_lifetime", "value"), &HomingMissileBody::set_lifetime);
	ClassDB::bind_method(D_METHOD("get_speed"), &HomingMissileBody::get_speed);
	ClassDB::bind_method(D_METHOD("set_speed", "value"), &HomingMissileBody::set_speed);
	ClassDB::bind_method(D_METHOD("get_team_id"), &HomingMissileBody::get_team_id);
	ClassDB::bind_method(D_METHOD("set_team_id", "value"), &HomingMissileBody::set_team_id);
	ClassDB::bind_method(D_METHOD("get_target"), &HomingMissileBody::get_target);
	ClassDB::bind_method(D_METHOD("set_target", "value"), &HomingMissileBody::set_target);
	ClassDB::bind_method(D_METHOD("get_exploded"), &HomingMissileBody::get_exploded);
	ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "lifetime", PROPERTY_HINT_NONE, "", PROPERTY_USAGE_NONE), "set_lifetime",
				 "get_lifetime");
	ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "speed", PROPERTY_HINT_NONE, "", PROPERTY_USAGE_NONE), "set_speed",
				 "get_speed");
	ADD_PROPERTY(PropertyInfo(Variant::INT, "team_id", PROPERTY_HINT_NONE, "", PROPERTY_USAGE_NONE), "set_team_id",
				 "get_team_id");
	ADD_PROPERTY(PropertyInfo(Variant::OBJECT, "target", PROPERTY_HINT_NONE, "", PROPERTY_USAGE_NONE), "set_target",
				 "get_target");
}

bool HomingMissileBody::configure_motion(const Dictionary &p) {
	if (_stepping || !number(p, "life") || !number(p, "turn_rate") || !number(p, "padding") ||
		p.get("origin", Variant()).get_type() != Variant::VECTOR2 ||
		p.get("velocity", Variant()).get_type() != Variant::VECTOR2) {
		return false;
	}
	const Vector2 origin = p["origin"], velocity = p["velocity"];
	const double life = p["life"], turn = p["turn_rate"], padding = p["padding"];
	if (!finite(origin) || !finite(velocity) || std::abs(double(velocity.x)) > 1e6 ||
		std::abs(double(velocity.y)) > 1e6 || life < 0 || life > 1e6 || turn < 0 || turn > 1e6 || padding < 0 ||
		padding > 1e6) {
		return false;
	}
	const Variant owner_value = p.get("owner", Variant()), target_value = p.get("target", Variant());
	if ((owner_value.get_type() != Variant::NIL && owner_value.get_type() != Variant::OBJECT) ||
		(target_value.get_type() != Variant::NIL && target_value.get_type() != Variant::OBJECT)) {
		return false;
	}
	_logic_optimized = bool(p.get("logic_optimized", false));
	_life = life;
	_turn_rate = turn;
	_padding = padding;
	set_target(target_value);
	set_global_position(origin);
	set_velocity(velocity);
	set_rotation(npc::to_real(double(Variant(velocity).call("angle"))));
	if (auto *owner = Object::cast_to<CollisionObject2D>(npc::validated_object(owner_value))) {
		if (!owner->is_queued_for_deletion()) {
			add_collision_exception_with(owner);
		}
	}
	_exploded = false;
	_configured = true;
	return true;
}

void HomingMissileBody::_physics_process(double delta) {
	step(delta);
}

void HomingMissileBody::step(double delta) {
	if (!_configured || _exploded || _stepping || is_queued_for_deletion() || !std::isfinite(delta) || delta <= 0 ||
		delta > 1e6) {
		return;
	}
	_stepping = true;
	const uint64_t self_id = get_instance_id();
	_life -= delta;
	Object *target = live_target();
	// live/hull_radius 是脚本契约，回调可释放目标或本弹，回调后重新解析句柄。
	if (!body(self_id)) {
		return;
	}
	if (!target) {
		_target_id = 0;
	} else {
		const Vector2 to = npc::position(target) - get_global_position();
		if (double(Variant(to).call("length_squared")) >= 1.0) {
			const double current =
				_logic_optimized ? double(get_velocity().angle()) : double(Variant(get_velocity()).call("angle"));
			const double want = _logic_optimized ? double(to.angle()) : double(Variant(to).call("angle"));
			const double step_angle = _turn_rate * delta;
			const double angle = current + std::clamp(UtilityFunctions::wrapf(want - current, -Math::PI, Math::PI),
													  -step_angle, step_angle);
			// 使用宿主内建函数保留脚本的数值舍入点，避免绑定侧 sin/cos 末位差异。
			const Vector2 direction = Variant::call_static(Variant::VECTOR2, "from_angle", angle);
			set_velocity(direction * npc::to_real(_speed));
		}
	}
	set_rotation(npc::to_real(_logic_optimized ? double(get_velocity().angle())
											   : double(Variant(get_velocity()).call("angle"))));
	const Ref<KinematicCollision2D> collision = move_and_collide(get_velocity() * npc::to_real(delta));
	bool detonate = false;
	if (collision.is_valid()) {
		Object *collider = collision->get_collider();
		detonate = !(npc::kind(collider, "Ship") && npc::integer(collider, "team_id") == _team);
	}
	if (!detonate && _life <= 0) {
		detonate = true;
	}
	if (!detonate) {
		target = live_target();
		if (!body(self_id)) {
			return;
		}
		if (target) {
			double radius = 24.0;
			// 存活回调可能换脚本；缓存必须与回调后的脚本身份匹配。
			const bool same_script = _logic_optimized && target->get_script() == Variant(_target_script);
			if (same_script ? _target_is_ship : npc::kind(target, "Ship")) {
				const Variant value = target->call("hull_radius");
				if (!body(self_id)) {
					return;
				}
				target = npc::resolve(_target_id);
				if (target && (value.get_type() == Variant::FLOAT || value.get_type() == Variant::INT) &&
					std::isfinite(double(value))) {
					radius = value;
				}
			}
			if (target) {
				detonate = double(Variant(get_global_position()).call("distance_to", npc::position(target))) <=
						   _padding + radius;
			}
		}
	}
	_stepping = false;
	if (detonate) {
		_exploded = true;
		// 只在引爆时调用规则/表现桥接；保持当次物理更新中的即时伤害和 queue_free。
		call("_native_explode");
		// 回调可能释放本弹，后面不得再访问 this。
	}
}

double HomingMissileBody::get_lifetime() const {
	return _life;
}
void HomingMissileBody::set_lifetime(double value) {
	if (std::isfinite(value) && std::abs(value) <= 1e6)
		_life = value;
}
double HomingMissileBody::get_speed() const {
	return _speed;
}
void HomingMissileBody::set_speed(double value) {
	if (std::isfinite(value) && value >= 0 && value <= 1e6)
		_speed = value;
}
int64_t HomingMissileBody::get_team_id() const {
	return _team;
}
void HomingMissileBody::set_team_id(int64_t value) {
	_team = value;
}
Variant HomingMissileBody::get_target() const {
	auto *target = Object::cast_to<Node>(npc::resolve(_target_id));
	return target && !target->is_queued_for_deletion() ? Variant(target) : Variant();
}
Object *HomingMissileBody::live_target() {
	if (!_logic_optimized) {
		return npc::live(npc::resolve(_target_id));
	}
	const uint64_t handle = _target_id;
	auto *target = Object::cast_to<Node2D>(npc::resolve(handle));
	if (!target || target->is_queued_for_deletion()) {
		return nullptr;
	}
	// 缓存的是脚本资源身份和类型判断，绝不缓存 Node 指针；运行时换脚本立即失效。
	const Variant script_value = target->get_script();
	const Ref<Script> script(Object::cast_to<Script>(npc::validated_object(script_value)));
	if (script != _target_script) {
		_target_script = script;
		_target_is_combatant = npc::kind(target, "Combatant");
		_target_is_ship = npc::kind(target, "Ship");
	}
	if (!_target_is_combatant || !target->has_method("is_combat_dead")) {
		return nullptr;
	}
	const bool dead = target->call("is_combat_dead");
	return dead ? nullptr : npc::resolve(handle);
}

void HomingMissileBody::set_target(const Variant &value) {
	Object *target = npc::validated_object(value);
	_target_id = Object::cast_to<Node2D>(target) ? npc::id(target) : 0;
	_target_script.unref();
	_target_is_combatant = false;
	_target_is_ship = false;
}
bool HomingMissileBody::get_exploded() const {
	return _exploded;
}
