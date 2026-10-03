#include "npc_runtime.h"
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
	Array list = ship->get("weapon_slots");
	if (i < 0 || i >= list.size())
		return nullptr;
	ObjectValue slot(list[i]);
	return object(slot, "weapon");
}
ObjectValue Impl::definition(Object *ship, int i) {
	ObjectValue loadout = object(ship, "loadout");
	if (!loadout)
		return nullptr;
	Array list = loadout->get("weapons");
	return i >= 0 && i < list.size() ? ObjectValue(list[i]) : nullptr;
}
void Impl::sync_slots(Object *ship) {
	bool dirty = cached_ship != id(ship);
	for (int i = 0; i < 4 && !dirty; ++i)
		dirty = id(weapon_at(ship, i)) != slots[i].weapon;
	if (!dirty) {
		for (auto &s : slots)
			if (s.kind == 2) {
				double pulse = double(ship->call("hull_max_length")) * 0.5 * 2.51;
				s.preferred = pulse;
				s.maximum = pulse + double(ship->call("hull_radius"));
			}
		return;
	}
	cached_ship = id(ship);
	for (int i = 0; i < 4; ++i) {
		auto &s = slots[i];
		ObjectValue w = weapon_at(ship, i), def = definition(ship, i);
		s.weapon = id(w);
		s.kind = 0;
		if (kind(w, "LaserWeapon") || (def && integer(def, "kind") == 1))
			s.kind = 1;
		else if (kind(w, "MeleeWeapon") || (def && integer(def, "kind") == 2))
			s.kind = 2;
		else if (kind(w, "MissileWeapon") || (def && integer(def, "kind") == 3))
			s.kind = 3;
		if (s.kind == 2) {
			double radius = double(ship->call("hull_radius"));
			s.preferred = double(ship->call("hull_max_length")) * 0.5 * 2.51;
			s.maximum = s.preferred + radius;
		} else {
			s.preferred = number(def, "preferred_range", 450);
			s.maximum = number(def, "max_range", 900);
		}
		// 与脚本 float(bullet_speed) 一致：int64 全范围可转为有限 double，超出 2^53 时
		// 可能舍入整数低位；不为静态告警增加仅原生生效的弹速上限或夹紧规则。
		const int64_t raw_speed =
			kind(w, "ProjectileWeapon") ? integer(w, "bullet_speed", 600) : integer(def, "bullet_speed", 600);
		s.speed = static_cast<double>(raw_speed);
	}
}
Vector2 Impl::ranges(Object *ship, int i) {
	if (i < 0 || i >= 4)
		return Vector2(450, 900);
	if (slots[i].kind == 2) {
		double radius = double(ship->call("hull_radius"));
		double pulse = double(ship->call("hull_max_length")) * 0.5 * 2.51;
		return Vector2(to_real(pulse), to_real(pulse + radius));
	}
	return Vector2(to_real(slots[i].preferred), to_real(slots[i].maximum));
}
bool Impl::ready(Object *ship, int i) {
	ObjectValue w = weapon_at(ship, i);
	return w && boolean(w, "can_fire") && w && bool(w->call("has_ammo_for_shot"));
}
bool Impl::close(Object *ship, int i) {
	return slots[i].kind == 1 || slots[i].kind == 2 || ranges(ship, i).x <= 300;
}
bool Impl::slot_ok(Object *ship, double distance, bool bold) {
	return sticky >= 0 && sticky < 4 && !(blocked_beams && (slots[sticky].kind == 1 || slots[sticky].kind == 2)) &&
		   ready(ship, sticky) && distance <= ranges(ship, sticky).y && (!bold || close(ship, sticky));
}
// NOLINTNEXTLINE(bugprone-easily-swappable-parameters) int 槽位与 double 距离相邻，重排后 bool 仍会相邻
double Impl::score(Object *ship, int i, double distance, bool bold) {
	Vector2 r = ranges(ship, i);
	if (bold)
		return -double(r.x) + (slots[i].kind == 1 ? 80.0 : 0.0);
	double value = -std::abs(double(r.x) - distance);
	ObjectValue w = weapon_at(ship, i);
	double max_ammo = number(w, "max_ammo");
	if (max_ammo > 0)
		value += 40 * number(w, "ammo") / max_ammo;
	return value;
}
void Impl::evaluate_slots(Object *ship, Object *t, bool bold) {
	desired_range = 450;
	max_range = 900;
	primary_slot = 0;
	laser = false;
	melee = false;
	aim_point = position(ship) + facing(ship) * 200;
	const uint64_t target_id = id(t);
	sync_slots(ship);
	t = live(resolve(target_id));
	Array list = ship->get("weapon_slots");
	// 槽位上限恒为 4 且 Array::size() 非负，min 结果落在 [0,4]，收窄到 int 不丢值。
	const int count = static_cast<int>(std::min<int64_t>(4, list.size()));
	if (count <= 0) {
		slot_target = 0;
		return;
	}
	double dist = t ? position(ship).distance_to(position(t)) : 0;
	bool reusable = sticky >= 0 && sticky < count && id(t) == slot_target && bold == slot_bold && slot_distance >= 0 &&
					std::abs(dist - slot_distance) <= 48 && slot_ok(ship, dist, bold);
	if (reusable || (sticky >= 0 && sticky < count && slot_ok(ship, dist, bold)))
		primary_slot = sticky;
	else {
		std::vector<int> ready_slots, pool, in_range, candidates, near;
		for (int i = 0; i < count; ++i)
			if (!(blocked_beams && (slots[i].kind == 1 || slots[i].kind == 2)) && ready(ship, i))
				ready_slots.push_back(i);
		if (ready_slots.empty()) {
			for (int i = 0; i < count; ++i)
				if (!(blocked_beams && (slots[i].kind == 1 || slots[i].kind == 2)))
					pool.push_back(i);
		} else
			pool = ready_slots;
		for (int i : pool)
			if (dist <= ranges(ship, i).y)
				in_range.push_back(i);
		candidates = in_range.empty() ? pool : in_range;
		if (bold) {
			for (int i : candidates)
				if (std::find(ready_slots.begin(), ready_slots.end(), i) != ready_slots.end() && close(ship, i))
					near.push_back(i);
			if (!near.empty())
				candidates = near;
		}
		int best = candidates.empty() ? 0 : candidates[0];
		constexpr double no_score = -std::numeric_limits<double>::infinity();
		double best_score = no_score, sticky_score = no_score;
		bool sticky_okay = false;
		for (int i : candidates) {
			double s = score(ship, i, dist, bold);
			if (i == sticky) {
				sticky_score = s;
				sticky_okay = true;
			}
			if (s > best_score) {
				best_score = s;
				best = i;
			}
		}
		if (sticky_okay && best != sticky && best_score < sticky_score + 35)
			best = sticky;
		sticky = best;
		primary_slot = best;
	}
	Vector2 r = ranges(ship, primary_slot);
	desired_range = r.x;
	max_range = r.y;
	laser = slots[primary_slot].kind == 1;
	melee = slots[primary_slot].kind == 2;
	if (bold)
		desired_range *= profile.bold;
	if (!melee)
		desired_range = std::max(profile.minimum, desired_range);
	if (!reusable) {
		slot_target = target_id;
		slot_distance = dist;
		slot_bold = bold;
	}
}
bool Impl::friendly_blocking(Object *ship, Object *t) {
	auto *node = Object::cast_to<Node2D>(ship);
	if (!node || !node->is_inside_tree())
		return false;
	Ref<World2D> world = node->get_world_2d();
	if (world.is_null())
		return false;
	if (ray.is_null())
		ray.instantiate();
	ray->set_from(position(ship));
	ray->set_to(position(t));
	ray->set_collision_mask(2);
	Array exclude;
	auto *body = Object::cast_to<CollisionObject2D>(ship);
	if (body)
		exclude.append(body->get_rid());
	ray->set_exclude(exclude);
	Dictionary hit = world->get_direct_space_state()->intersect_ray(ray);
	ObjectValue collider(hit.get("collider", Variant()));
	return kind(collider, "Ship") && number(collider, "team_id") == number(ship, "team_id") && collider != t;
}
void Impl::evaluate_fire(Object *ship, Object *t, bool bold, double delta) {
	const uint64_t target_id = id(t);
	fire.fill(false);
	held.fill(false);
	can_fire = false;
	if (aim_point == Vector2())
		aim_point = position(ship) + facing(ship) * 200;
	if (!t)
		return;
	Array list = ship->get("weapon_slots");
	// 同 evaluate_slots：min 结果落在 [0,4]，收窄到 int 不丢值。
	const int count = static_cast<int>(std::min<int64_t>(4, list.size()));
	if (!count)
		return;
	primary_slot = std::clamp(primary_slot, 0, count - 1);
	laser = slots[primary_slot].kind == 1;
	melee = slots[primary_slot].kind == 2;
	bool missile = slots[primary_slot].kind == 3;
	Vector2 r = ranges(ship, primary_slot);
	double distance = position(ship).distance_to(position(t));
	ObjectValue slot(list[primary_slot]);
	Vector2 muzzle = slot ? position(slot) : position(ship) + facing(ship) * 31;
	aim_point = laser || melee || missile ? position(t)
										  : intercept(muzzle, slots[primary_slot].speed, position(t), velocity(t));
	Vector2 to = aim_point - position(ship);
	if (to.length_squared() < .0001)
		return;
	double deg =
		laser ? 3.0 : 6.0 + (2.0 - 6.0) * std::clamp((distance - r.x) / std::max(double(r.y - r.x), 1.0), 0.0, 1.0);
	if (missile)
		deg = 8;
	bool aligned = melee || std::abs(double(facing(ship).angle_to(to.normalized()))) * 180 / NPC_PI < deg;
	bool in_max = distance <= max_range;
	if (melee)
		in_max = kind(t, "Ship") &&
				 position(ship).distance_squared_to(position(t)) <=
					 std::pow(double(ship->call("hull_max_length")) * 0.5 * 2.51 + double(t->call("hull_radius")), 2);
	can_fire = ready(ship, primary_slot) && in_max && aligned;
	t = live(resolve(target_id));
	if (!t) {
		can_fire = false;
		return;
	}
	if (laser) {
		if (distance >= r.x && !bold)
			can_fire = false;
		double hp = number(ship, "hp_max") > 0 ? number(ship, "hp") / number(ship, "hp_max") : 1;
		if (hp < profile.flee + .15 && !bold)
			can_fire = false;
		if (can_fire && friendly_blocking(ship, t))
			can_fire = false;
	}
	if (missile) {
		ObjectValue w = weapon_at(ship, primary_slot);
		if (!kind(w, "MissileWeapon")) {
			missile_hold = 0;
			return;
		}
		if (bool(w->call("has_lock"))) {
			missile_hold = 0;
			if (ready(ship, primary_slot))
				fire[primary_slot] = true;
			return;
		}
		if (!w || !can_fire) {
			missile_hold = 0;
			return;
		}
		missile_hold += std::max(delta, 0.0);
		ObjectValue painted(w->call("peek_hostile", ship, facing(ship), integer(ship, "team_id")));
		if (missile_hold >= .2 && painted)
			missile_hold = 0;
		else
			held[primary_slot] = true;
	} else if (can_fire)
		fire[primary_slot] = true;
}
