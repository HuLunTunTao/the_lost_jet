#include "godot/npc/npc_runtime.h"
#include "godot/shared/interface_names.h"
#include <algorithm>
#include <cmath>
#include <godot_cpp/classes/collision_object2d.hpp>
#include <godot_cpp/classes/physics_direct_space_state2d.hpp>
#include <godot_cpp/classes/world2d.hpp>

using namespace godot;
using namespace npc;
using Impl = NpcController::Impl;
// 二次方程使用 GDScript 标量精度；Vector2 中间结果保留引擎精度。
static Vector2 intercept(Vector2 muzzle, double speed, Vector2 pos, Vector2 vel) {
	Vector2 p = pos - muzzle;
	if (speed <= .001)
		return pos;
	double a = vel.dot(vel) - speed * speed, b = 2 * p.dot(vel), c = p.dot(p), t = -1;
	if (std::abs(a) < .0001) {
		if (std::abs(b) > .0001)
			t = -c / b;
	} else {
		double disc = b * b - 4 * a * c;
		if (disc >= 0) {
			double d = std::sqrt(disc), t1 = (-b - d) / (2 * a), t2 = (-b + d) / (2 * a);
			if (t1 > 0 && t2 > 0)
				t = std::min(t1, t2);
			else if (t1 > 0)
				t = t1;
			else if (t2 > 0)
				t = t2;
		}
	}
	return t <= 0 ? pos : pos + vel * to_real(t);
}
ObjectValue Impl::weapon_at(Object *ship, int i) {
	Array list = ship->get(symbols().weapon_slots);
	if (i < 0 || i >= list.size())
		return nullptr;
	ObjectValue slot(list[i]);
	return object(slot, symbols().weapon);
}
ObjectValue Impl::definition(Object *ship, int i) {
	ObjectValue loadout = object(ship, symbols().loadout);
	if (!loadout)
		return nullptr;
	Array list = loadout->get(symbols().weapons);
	return i >= 0 && i < list.size() ? ObjectValue(list[i]) : nullptr;
}
void Impl::sync_slots(Object *ship) {
	_accel = std::max(number(ship, symbols().propulsion_acceleration, 100.0), 20.0);
	_zeta = std::max(number(ship, symbols().zeta, 25.0), 1.0);
	_rot_speed = std::max(number(ship, symbols().rotation_speed, 10.0), 4.0);
	Array list = ship->get(symbols().weapon_slots);
	const int count = static_cast<int>(std::min<int64_t>(4, list.size()));
	bool dirty = _cached_ship != id(ship);
	for (int i = 0; i < 4 && !dirty; ++i) {
		ObjectValue slot_val = i < count ? ObjectValue(list[i]) : nullptr;
		ObjectValue w_val = slot_val ? object(slot_val, symbols().weapon) : nullptr;
		dirty = id(slot_val) != _slots[i]._slot_node || id(w_val) != _slots[i]._weapon;
	}
	if (!dirty) {
		for (auto &s : _slots)
			if (s._kind == 2) {
				double pulse = _hull_max_length * 0.5 * 2.51;
				s._preferred = pulse;
				s._maximum = pulse + _hull_radius;
			}
		return;
	}
	_cached_ship = id(ship);
	_hull_max_length = std::max(double(ship->call(symbols().hull_max_length)), 16.0);
	_hull_radius = std::max(double(ship->call(symbols().hull_radius)), 8.0);
	for (int i = 0; i < 4; ++i) {
		auto &s = _slots[i];
		ObjectValue slot_val = i < count ? ObjectValue(list[i]) : nullptr;
		ObjectValue w = slot_val ? object(slot_val, symbols().weapon) : nullptr;
		ObjectValue def = definition(ship, i);
		s._slot_node = id(slot_val);
		s._weapon = id(w);
		if (!w) {
			s._kind = -1;
			s._preferred = 0;
			s._maximum = 0;
			s._speed = 0;
			continue;
		}
		s._kind = 0;
		if (kind(w, symbols().type_laser_weapon) || (def && integer(def, symbols().kind) == 1))
			s._kind = 1;
		else if (kind(w, symbols().type_melee_weapon) || (def && integer(def, symbols().kind) == 2))
			s._kind = 2;
		if (s._kind == 2) {
			s._preferred = _hull_max_length * 0.5 * 2.51;
			s._maximum = s._preferred + _hull_radius;
		} else {
			s._preferred = number(def, symbols().preferred_range, 450);
			s._maximum = number(def, symbols().max_range, 900);
		}
		// 与脚本 float(bullet_speed) 一致：int64 全范围可转为有限 double，超出 2^53 时
		// 可能舍入整数低位；不为静态告警增加仅原生生效的弹速上限或夹紧规则。
		const int64_t raw_speed = kind(w, symbols().type_projectile_weapon) ? integer(w, symbols().bullet_speed, 600)
																			: integer(def, symbols().bullet_speed, 600);
		s._speed = static_cast<double>(raw_speed);
	}
}
Vector2 Impl::ranges(Object * /*ship*/, int i) {
	if (i < 0 || i >= 4)
		return Vector2(450, 900);
	return Vector2(to_real(_slots[i]._preferred), to_real(_slots[i]._maximum));
}
bool Impl::ready(Object * /*ship*/, int i) {
	if (i < 0 || i >= 4 || _slots[i]._weapon == 0)
		return false;
	Object *w = resolve(_slots[i]._weapon);
	if (!w || !boolean(w, symbols().can_fire))
		return false;
	w = resolve(_slots[i]._weapon);
	return w && bool(w->call(symbols().has_ammo_for_shot));
}
bool Impl::has_ammo(Object * /*ship*/, int i) {
	if (i < 0 || i >= 4 || _slots[i]._weapon == 0)
		return false;
	Object *w = resolve(_slots[i]._weapon);
	return w && bool(w->call(symbols().has_ammo_for_shot));
}
bool Impl::close(Object *ship, int i) {
	return _slots[i]._kind == 1 || _slots[i]._kind == 2 || ranges(ship, i).x <= 300;
}
bool Impl::slot_usable(Object *ship, int i, double distance, bool bold) {
	if (i < 0 || i >= 4 || _slots[i]._kind < 0)
		return false;
	const int k = _slots[i]._kind;
	if (_blocked_beams && (k == 1 || k == 2))
		return false;
	if (!has_ammo(ship, i))
		return false;
	Vector2 r = ranges(ship, i);
	// 激光只在首选距离内开火。大胆风格也不要用 max_range，否则主槽会被光束吸到贴脸。
	if (k == 1) {
		const double effective_max = double(r.x);
		if (distance > effective_max)
			return false;
		const double hp =
			number(ship, symbols().hp_max) > 0 ? number(ship, symbols().hp) / number(ship, symbols().hp_max) : 1.0;
		if (!bold && hp < _profile._flee + .15)
			return false;
		return true;
	}
	return distance <= double(r.y);
}
bool Impl::slot_ok(Object *ship, double distance, bool bold) {
	// 主槽以弹药与射程为粘性条件，不因单发射击冷却立即切换导致交战距离跳变。
	if (_sticky < 0 || _sticky >= 4 || _slots[_sticky]._kind == 2)
		return false;
	return slot_usable(ship, _sticky, distance, bold);
}
// NOLINTNEXTLINE(bugprone-easily-swappable-parameters) int 槽位与 double 距离相邻，重排后 bool 仍会相邻
double Impl::score(Object *ship, int i, double distance, bool bold) {
	Vector2 r = ranges(ship, i);
	double value = 0.0;
	if (bold) {
		value = -std::abs(double(r.x) * _profile._bold - distance) * 0.35 - double(r.x) * 0.35;
		if (_slots[i]._kind == 1)
			value += 45.0;
	} else {
		value = -std::abs(double(r.x) - distance);
	}
	ObjectValue w = weapon_at(ship, i);
	double max_ammo = number(w, symbols().max_ammo);
	if (max_ammo > 0)
		value += 35.0 * number(w, symbols().ammo) / max_ammo;
	if (ready(ship, i))
		value += 12.0;
	return value;
}
void Impl::evaluate_slots(Object *ship, Object *t, bool bold) {
	_desired_range = 450;
	_max_range = 900;
	_primary_slot = 0;
	_laser = false;
	_melee = false;
	_aim_point = position(ship) + facing(ship) * 200;
	const uint64_t target_id = id(t);
	sync_slots(ship);
	t = live(resolve(target_id));
	Array list = ship->get(symbols().weapon_slots);
	// 槽位上限恒为 4 且 Array::size() 非负，min 结果落在 [0,4]，收窄到 int 不丢值。
	const int count = static_cast<int>(std::min<int64_t>(4, list.size()));
	if (count <= 0) {
		_slot_target = 0;
		return;
	}
	double dist = t ? position(ship).distance_to(position(t)) : 0;
	bool reusable = _sticky >= 0 && _sticky < count && id(t) == _slot_target && bold == _slot_bold &&
					_slot_distance >= 0 && std::abs(dist - _slot_distance) <= 64 && slot_ok(ship, dist, bold);
	if (reusable) {
		_primary_slot = _sticky;
	} else {
		// 主槽用于确定稳定的战术距离与主瞄准提前量；近战圈作为副武器贴脸自动触发，
		// 仅在全船无其它可用远程武器时才作为主槽，避免战机为了放近战而贴死到 38px 互撞。
		// 有动能弹时主槽和交战距离都由动能弹决定。激光只在飞进首选距离后顺手开火。
		std::vector<int> kinetic_ammo, kinetic_any, ranged_ammo, ranged_any, fallback;
		for (int i = 0; i < count; ++i) {
			const int k = _slots[i]._kind;
			if (k < 0 || (_blocked_beams && (k == 1 || k == 2)))
				continue;
			fallback.push_back(i);
			if (k == 2)
				continue;
			ranged_any.push_back(i);
			if (has_ammo(ship, i))
				ranged_ammo.push_back(i);
			if (k == 0) {
				kinetic_any.push_back(i);
				if (has_ammo(ship, i))
					kinetic_ammo.push_back(i);
			}
		}
		std::vector<int> pool = !kinetic_ammo.empty() ? kinetic_ammo
								: !kinetic_any.empty() ? kinetic_any
								: !ranged_ammo.empty() ? ranged_ammo
								: !ranged_any.empty()  ? ranged_any
													   : fallback;
		std::vector<int> in_range;
		for (int i : pool)
			if (slot_usable(ship, i, dist, bold))
				in_range.push_back(i);
		std::vector<int> candidates = in_range.empty() ? pool : in_range;
		int best = candidates.empty() ? 0 : candidates[0];
		constexpr double no_score = -std::numeric_limits<double>::infinity();
		double best_score = no_score, sticky_score = no_score;
		bool sticky_okay = false;
		for (int i : candidates) {
			double s = score(ship, i, dist, bold);
			if (i == _sticky) {
				sticky_score = s;
				sticky_okay = true;
			}
			if (s > best_score) {
				best_score = s;
				best = i;
			}
		}
		if (sticky_okay && best != _sticky && best_score < sticky_score + 45.0)
			best = _sticky;
		_sticky = best;
		_primary_slot = best;
	}
	Vector2 r = ranges(ship, _primary_slot);
	_desired_range = r.x;
	_max_range = r.y;
	for (int i = 0; i < count; ++i) {
		const int k = _slots[i]._kind;
		if (k < 0 || (_blocked_beams && (k == 1 || k == 2)) || !has_ammo(ship, i))
			continue;
		Vector2 ri = ranges(ship, i);
		double eff_max = k == 1 ? double(ri.x) : double(ri.y);
		_max_range = std::max(_max_range, eff_max);
	}
	_laser = _slots[_primary_slot]._kind == 1;
	_melee = _slots[_primary_slot]._kind == 2;
	if (bold)
		_desired_range *= _profile._bold;
	if (!_melee) {
		const double hull_clear = std::max(_hull_radius * 2.4, _profile._minimum);
		_desired_range = std::max(hull_clear, _desired_range);
	}
	if (!reusable) {
		_slot_target = target_id;
		_slot_distance = dist;
		_slot_bold = bold;
	}
}
bool Impl::friendly_blocking(Object *ship, Object *t) {
	auto *node = Object::cast_to<Node2D>(ship);
	if (!node || !node->is_inside_tree())
		return false;
	Ref<World2D> world = node->get_world_2d();
	if (world.is_null())
		return false;
	if (_ray.is_null())
		_ray.instantiate();
	_ray->set_from(position(ship));
	_ray->set_to(position(t));
	_ray->set_collision_mask(2);
	Array exclude;
	auto *body = Object::cast_to<CollisionObject2D>(ship);
	if (body)
		exclude.append(body->get_rid());
	_ray->set_exclude(exclude);
	Dictionary hit = world->get_direct_space_state()->intersect_ray(_ray);
	ObjectValue collider(hit.get("collider", Variant()));
	return kind(collider, symbols().type_ship) &&
		   number(collider, symbols().team_id) == number(ship, symbols().team_id) && collider != t;
}
void Impl::evaluate_fire(Object *ship, Object *t, bool bold) {
	const uint64_t target_id = id(t);
	_fire.fill(false);
	_held.fill(false);
	_can_fire = false;
	const Vector2 ship_pos = position(ship);
	const Vector2 ship_face = facing(ship);
	if (_aim_point == Vector2())
		_aim_point = ship_pos + ship_face * 200;
	if (!t)
		return;
	Array list = ship->get(symbols().weapon_slots);
	// 同 evaluate_slots：min 结果落在 [0,4]，收窄到 int 不丢值。
	const int count = static_cast<int>(std::min<int64_t>(4, list.size()));
	if (!count)
		return;
	_primary_slot = std::clamp(_primary_slot, 0, count - 1);
	_laser = _slots[_primary_slot]._kind == 1;
	_melee = _slots[_primary_slot]._kind == 2;
	const Vector2 target_pos = position(t);
	const Vector2 target_vel = velocity(t);
	const double distance = ship_pos.distance_to(target_pos);
	ObjectValue primary_slot_node(list[_primary_slot]);
	const Vector2 primary_muzzle = primary_slot_node ? position(primary_slot_node) : ship_pos + ship_face * 31;
	_aim_point =
		_laser || _melee ? target_pos : intercept(primary_muzzle, _slots[_primary_slot]._speed, target_pos, target_vel);
	const double hp =
		number(ship, symbols().hp_max) > 0 ? number(ship, symbols().hp) / number(ship, symbols().hp_max) : 1.0;
	bool checked_friendly = false;
	bool friendly_blocked = false;
	for (int i = 0; i < count; ++i) {
		const int k = _slots[i]._kind;
		if (k < 0 || (_blocked_beams && (k == 1 || k == 2)))
			continue;
		if (!ready(ship, i))
			continue;
		t = live(resolve(target_id));
		if (!t) {
			_fire.fill(false);
			_can_fire = false;
			return;
		}
		if (k == 2) {
			// 近战脉冲无须对准，只要敌舰进入冲击波半径即顺手触发。
			if (!kind(t, symbols().type_ship))
				continue;
			const double pulse = double(ship->call(symbols().hull_max_length)) * 0.5 * 2.51;
			const double limit = pulse + double(t->call(symbols().hull_radius));
			if (ship_pos.distance_squared_to(target_pos) <= limit * limit) {
				_fire[i] = true;
				_can_fire = true;
			}
			continue;
		}
		Vector2 r = ranges(ship, i);
		if (k == 1) {
			const double eff_max = double(r.x);
			if (distance >= eff_max)
				continue;
			if (!bold && hp < _profile._flee + .15)
				continue;
			Vector2 to = target_pos - ship_pos;
			if (to.length_squared() < .0001)
				continue;
			if (std::abs(double(ship_face.angle_to(to.normalized()))) * 180.0 / NPC_PI >= 4.5)
				continue;
			if (!checked_friendly) {
				checked_friendly = true;
				friendly_blocked = friendly_blocking(ship, t);
			}
			if (friendly_blocked)
				continue;
			_fire[i] = true;
			_can_fire = true;
			continue;
		}
		// 动能弹：用该槽位自己的弹速计算拦截方向，在射程与散布窗内允许顺手齐射。
		if (distance > double(r.y))
			continue;
		ObjectValue slot_node(list[i]);
		const Vector2 muzzle = slot_node ? position(slot_node) : ship_pos + ship_face * 31;
		const Vector2 lead =
			i == _primary_slot ? _aim_point : intercept(muzzle, _slots[i]._speed, target_pos, target_vel);
		const Vector2 to = lead - ship_pos;
		if (to.length_squared() < .0001)
			continue;
		const double deg =
			7.0 + (2.5 - 7.0) * std::clamp((distance - double(r.x)) / std::max(double(r.y - r.x), 1.0), 0.0, 1.0);
		if (std::abs(double(ship_face.angle_to(to.normalized()))) * 180.0 / NPC_PI < deg) {
			_fire[i] = true;
			_can_fire = true;
		}
	}
}
