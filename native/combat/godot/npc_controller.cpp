#include "npc_runtime.h"
#include <algorithm>
#include <cmath>
#include <godot_cpp/classes/scene_tree.hpp>
#include <godot_cpp/core/class_db.hpp>
using namespace godot;
using namespace npc;
using Impl = NpcController::Impl;
static bool is_known_state(const String &state) {
	return state == "Idle" || state == "Attack" || state == "Flee" || state == "Guard" || state == "Return" ||
		   state == "Travel";
}
void Impl::Profile::read(Object *o) {
	personality = integer(o, "personality");
	style = integer(o, "attack_style");
	duty = integer(o, "duty");
	engage = number(o, "engage_radius", 900);
	leash = number(o, "leash_radius", 400);
	flee = number(o, "flee_hp_ratio", .15);
	exit_hp = number(o, "flee_exit_hp_ratio", .5);
	safe_seconds = number(o, "flee_safe_seconds", 4);
	fuel = number(o, "low_fuel_ratio", .2);
	max_speed = number(o, "max_speed", 350);
	bold = number(o, "bold_range_multiplier", .65);
	minimum = number(o, "minimum_safe_range", 80);
	noise = number(o, "aim_noise_deg", 3);
	hz = number(o, "decision_hz", 6);
	guard = number(o, "guard_offset", 90);
}
bool Impl::Profile::valid() const {
	if (personality < 0 || personality > 3 || style < 0 || style > 1 || duty < 0 || duty > 1)
		return false;
	for (double value : {engage, leash, flee, exit_hp, safe_seconds, fuel, max_speed, bold, minimum, noise, hz, guard})
		if (!std::isfinite(value))
			return false;
	return true;
}
Impl::Mode Impl::parse(const String &n) {
	if (n == "Attack")
		return Mode::ATTACK;
	if (n == "Flee")
		return Mode::FLEE;
	if (n == "Guard")
		return Mode::GUARD;
	if (n == "Return")
		return Mode::RETURN;
	if (n == "Travel")
		return Mode::TRAVEL;
	return Mode::IDLE;
}
String Impl::name(Mode mode) {
	switch (mode) {
	case Mode::ATTACK:
		return "Attack";
	case Mode::FLEE:
		return "Flee";
	case Mode::GUARD:
		return "Guard";
	case Mode::RETURN:
		return "Return";
	case Mode::TRAVEL:
		return "Travel";
	default:
		return "Idle";
	}
}
void Impl::transition(Mode next) {
	if (next == state)
		return;
	previous = state;
	state = next;
	if (state == Mode::FLEE)
		safe_elapsed = 0;
}
Object *Impl::guard(Object *context) {
	Variant value = context->get("guard_target");
	Object *g = validated_object(value);
	if (!g || !Object::cast_to<Node2D>(g)) {
		if (value.get_type() != Variant::NIL)
			context->set("guard_target", Variant());
		return nullptr;
	}
	if (kind(g, "Ship") && boolean(g, "is_dead")) {
		context->set("guard_target", Variant());
		return nullptr;
	}
	if (kind(g, "Combatant") && !live(g))
		return nullptr;
	return Object::cast_to<Node2D>(g);
}
// NOLINTNEXTLINE(bugprone-easily-swappable-parameters) 船体与 NpcPilot 上下文按位置传递是既有调用契约
void Impl::perceive(Object *ship, Object *context, double delta) {
	perception_cooldown -= delta;
	Object *t = live(resolve(target));
	target = id(t);
	if (built && perception_cooldown > 0) {
		nearest = t ? position(ship).distance_to(position(t)) : INFINITY;
		return;
	}
	perception_cooldown = perception_interval;
	built = true;
	ObjectValue r = roster(ship);
	Object *g = guard(context);
	const uint64_t guard_id = id(g);
	Vector2 origin = profile.duty == 1 && g ? position(g) : position(ship);
	auto *node = Object::cast_to<Node>(ship);
	if (!node || !node->is_inside_tree()) {
		target = 0;
		return;
	}
	Array enemies, allies;
	if (!r) {
		Array list = node->get_tree()->get_nodes_in_group("plane");
		for (int64_t i = 0; i < list.size(); ++i) {
			Object *o = live(list[i]);
			if (!kind(o, "Ship") || o == ship)
				continue;
			if (number(o, "team_id") == number(ship, "team_id"))
				allies.append(o);
			else
				enemies.append(o);
		}
	}
	if (r)
		t = live(r->call("nearest_hostile_combatant", origin, integer(ship, "team_id"), ship));
	else {
		t = nullptr;
		double best = INFINITY;
		Array list = node->get_tree()->get_nodes_in_group("combatant");
		for (int64_t i = 0; i < list.size(); ++i) {
			Object *o = live(list[i]);
			if (!o || o == ship || number(o, "team_id") == number(ship, "team_id"))
				continue;
			double d = position(o).distance_squared_to(origin);
			if (d < best) {
				best = d;
				t = o;
			}
		}
	}
	target = id(t);
	if (t) {
		last_pos = position(t);
		last_valid = true;
	}
	nearest = INFINITY;
	Vector2 flee;
	if (t) {
		Vector2 offset = position(ship) - position(t);
		double d = offset.length_squared();
		nearest = d > 0 ? std::sqrt(d) : 0;
		flee += d < 1 ? Vector2(1, 0) : offset / to_real(d);
	}
	if (!r && !t)
		for (int64_t i = 0; i < enemies.size(); ++i) {
			Object *o = live(enemies[i]);
			if (!o)
				continue;
			Vector2 offset = position(ship) - position(o);
			double d = offset.length_squared();
			if (d < nearest * nearest)
				nearest = d > 0 ? std::sqrt(d) : 0;
			flee += d < 1 ? Vector2(1, 0) : offset / to_real(d);
		}
	if (r) {
		Dictionary teams = r->get("ships_by_team");
		allies = teams.get(integer(ship, "team_id"), Array());
	}
	for (int64_t i = 0; i < allies.size(); ++i) {
		Object *o = live(allies[i]);
		if (!kind(o, "Ship") || o == ship)
			continue;
		Vector2 to = position(o) - position(ship);
		if (to.length_squared() > 1)
			flee += to.normalized() * .2;
	}
	if (home != position(ship)) {
		Vector2 to = home - position(ship);
		if (to.length_squared() > 1)
			flee += to.normalized() * .35;
	}
	flee_direction = flee.length_squared() < .0001 ? -facing(ship) : flee.normalized();
	// threat_near_protectee 是可观察感知字段；保持原查询的 pending 推进时序。
	g = resolve(guard_id);
	if (g && r)
		r->call("nearest_hostile_combatant", position(g), integer(ship, "team_id"), ship);
}
void Impl::tick_state(Object *ship, Object *context, double delta) {
	double hp = number(ship, "hp_max") > 0 ? number(ship, "hp") / number(ship, "hp_max") : 1;
	Object *g = guard(context);
	ObjectValue formation = node_property(context, "formation"), escort = node_property(context, "escort");
	Object *t = live(resolve(target));
	target = id(t);
	bool engageable = t && position(ship).distance_to(position(t)) <= profile.effective();
	switch (state) {
	case Mode::IDLE:
		if ((escort && g) || (g && profile.duty == 1))
			transition(Mode::GUARD);
		else if (hp < profile.flee && nearest < INFINITY)
			transition(Mode::FLEE);
		else if (formation && !bool(formation->call("is_arrived")))
			transition(Mode::TRAVEL);
		else if (engageable)
			transition(Mode::ATTACK);
		break;
	case Mode::ATTACK:
		if (hp < profile.flee)
			transition(Mode::FLEE);
		else if (g && profile.duty == 1)
			transition(Mode::GUARD);
		else if (profile.personality == 2 && position(ship).distance_to(home) > profile.leash)
			transition(Mode::RETURN);
		else if (!t) {
			if (last_valid) {
				if (position(ship).distance_to(last_pos) <= 48) {
					last_valid = false;
					transition(Mode::IDLE);
				}
			} else
				transition(Mode::IDLE);
		}
		break;
	case Mode::FLEE:
		if (nearest > std::max(profile.effective() * .75, 200.0))
			safe_elapsed += delta;
		else
			safe_elapsed = 0;
		if (hp >= profile.exit_hp || safe_elapsed >= profile.safe_seconds)
			transition(hp < profile.flee || previous == Mode::FLEE ? Mode::IDLE : previous);
		break;
	case Mode::GUARD:
		if (hp < profile.flee)
			transition(Mode::FLEE);
		else if (!g)
			transition(engageable ? Mode::ATTACK : Mode::IDLE);
		break;
	case Mode::RETURN:
		if (hp < profile.flee)
			transition(Mode::FLEE);
		else if (position(ship).distance_to(home) <= 48)
			transition(Mode::IDLE);
		break;
	case Mode::TRAVEL:
		if (hp < profile.flee && nearest < INFINITY)
			transition(Mode::FLEE);
		else if (!formation)
			transition(Mode::IDLE);
		else {
			bool arrived = formation->call("is_arrived");
			if (!formation || (arrived && position(ship).distance_to(Vector2(formation->call(
											  "slot_position", integer(context, "formation_slot")))) <= 56))
				transition(Mode::IDLE);
		}
		break;
	}
}
// NOLINTNEXTLINE(bugprone-easily-swappable-parameters) 船体与 NpcPilot 上下文按位置传递是既有调用契约
void Impl::fill_intent(Object *ship, Object *context) {
	intent.mode = state;
	intent.fire = intent.target != 0;
	intent.thrust = !low_fuel;
	Vector2 pos = position(ship);
	if (state == Mode::IDLE) {
		intent.goal = pos;
		intent.fire = false;
		intent.thrust = false;
		return;
	}
	if (state == Mode::TRAVEL) {
		intent.fire = false;
		ObjectValue formation = node_property(context, "formation");
		if (!formation) {
			node_property(context, "formation");
			intent.goal = pos;
			return;
		}
		Vector2 slot = formation->call("slot_position", integer(context, "formation_slot"));
		if (!formation) {
			node_property(context, "formation");
			intent.goal = pos;
			intent.thrust = false;
			return;
		}
		intent.ff = formation->get("anchor_velocity");
		ObjectValue grid = object(formation, "nav_grid");
		intent.grid = id(grid);
		if (grid && grid->has_method("has_line_of_sight") && !bool(grid->call("has_line_of_sight", pos, slot)) &&
			grid) {
			PackedVector2Array path = grid->call("find_path", pos, slot, false);
			if (path.size() >= 2)
				slot = path[1];
		}
		intent.goal = slot + intent.ff * .12;
		return;
	}
	if (state == Mode::RETURN) {
		intent.grid = id(nav_grid(ship));
		intent.goal = home;
		return;
	}
	if (state == Mode::FLEE) {
		intent.fire = true;
		intent.thrust = true;
		Vector2 dir = flee_direction;
		if (dir.length_squared() < .0001)
			dir = -facing(ship);
		intent.goal = pos + dir.normalized() * 420;
		ObjectValue grid = nav_grid(ship);
		intent.grid = id(grid);
		if (grid && grid->has_method("find_path") && grid->has_method("has_line_of_sight") &&
			!bool(grid->call("has_line_of_sight", pos, intent.goal)) && grid) {
			PackedVector2Array path = grid->call("find_path", pos, intent.goal, false);
			if (path.size() >= 2)
				intent.goal = path[1];
		}
		return;
	}
	if (state == Mode::ATTACK) {
		ObjectValue grid = nav_grid(ship);
		Object *t = live(resolve(intent.target));
		intent.grid = id(grid);
		intent.target = id(t);
		if (!t) {
			intent.fire = false;
			intent.goal = last_valid ? last_pos : pos;
			if (!last_valid)
				intent.thrust = false;
			return;
		}
		Object *host = host_building(t);
		Vector2 away = pos - position(host ? host : t);
		double range = intent.range;
		if (host) {
			range += extent(host);
			if (away.length_squared() < 1)
				away = position(t) - position(host);
			if (away.length_squared() < .0001)
				away = facing(ship);
			if (away.length_squared() < .0001)
				away = Vector2(1, 0);
		} else if (away.length_squared() < .0001)
			away = Vector2(1, 0);
		Vector2 goal = position(host ? host : t) + away.normalized() * to_real(range);
		bool los = grid && grid->has_method("has_line_of_sight")
					   ? bool(grid->call("has_line_of_sight", pos, position(t)))
					   : blocker(ship, t) == nullptr;
		if (!los) {
			intent.fire = false;
			intent.goal = approach(ship, t, goal, grid);
		} else
			intent.goal = goal;
		return;
	}
	ObjectValue escort = node_property(context, "escort");
	Object *g = guard(context);
	Shape prim;
	double inflate;
	if (escort) {
		intent.goal = escort->call("slot_position", integer(context, "escort_slot"));
		if (!escort) {
			node_property(context, "escort");
			intent.goal = pos;
			intent.thrust = false;
			return;
		}
		intent.ff = escort->get("protectee_velocity");
		intent.center = escort->call("protectee_position");
		if (!escort) {
			node_property(context, "escort");
			intent.thrust = false;
			return;
		}
		intent.radius = number(escort, "ring_radius_px");
		g = node_property(escort, "protectee");
		if (kind(g, "Ship") && boolean(g, "is_dead")) {
			escort->set("protectee", Variant());
			g = nullptr;
		}
		prim = primary(g);
		inflate = number(escort, "contour_inflate");
	} else {
		if (!g) {
			intent.goal = pos;
			intent.thrust = false;
			return;
		}
		double hold = std::max(profile.minimum, profile.guard);
		intent.center = position(g);
		intent.radius = hold;
		prim = primary(g);
		inflate = std::max(hold - (prim.shape.is_valid() ? half_extent(prim) : 16), 16.0);
		Object *t = live(resolve(intent.target));
		intent.target = id(t);
		Vector2 away = t ? position(t) - position(g) : pos - position(g);
		if (away.length_squared() < 1) {
			away = facing(ship);
			if (away.length_squared() < .0001)
				away = Vector2(1, 0);
		}
		intent.goal = prim.shape.is_null() ? position(g) + away.normalized() * to_real(std::max(inflate, 16.0))
										   : ray_surface(prim, position(g), away, inflate);
	}
	if (g && prim.shape.is_valid() && prim.shape->get_class() != StringName("CircleShape2D")) {
		Surface q = query(prim, pos, inflate);
		intent.contour = true;
		intent.closest = q.closest;
		intent.normal = q.normal;
		intent.sdf = q.sdf;
	}
}
Dictionary Impl::inspect() const {
	Dictionary d;
#ifdef NPC_SANITIZED
	d["sanitizers"] = "address,undefined";
#else
	d["sanitizers"] = "none";
#endif
	d["v_smooth"] = v_smooth;
	d["heading"] = heading;
	d["state"] = name(state);
	d["previous"] = name(previous);
	d["mode"] = int(intent.mode);
	d["target_id"] = intent.target;
	d["primary_target_id"] = target;
	d["aim"] = aim;
	d["thrusting"] = thrusting;
	d["full_poll_count"] = full_polls;
	d["desired_range"] = desired_range;
	d["max_range"] = max_range;
	d["aim_point"] = aim_point;
	d["primary_slot"] = primary_slot;
	d["nearest"] = nearest;
	d["flee_direction"] = flee_direction;
	d["last_seen_pos"] = last_pos;
	d["last_seen_valid"] = last_valid;
	d["move_goal"] = intent.goal;
	d["allow_fire"] = intent.fire;
	d["allow_thrust"] = intent.thrust;
	d["safe_elapsed"] = safe_elapsed;
	d["profile_max_speed"] = profile.max_speed;
	d["cooldown"] = cooldown;
	d["rng_state"] = rng.is_valid() ? rng->get_state() : uint64_t(0);
	return d;
}
NpcController::NpcController() : _impl(std::make_unique<Impl>()) {}
NpcController::~NpcController() = default;
void NpcController::_bind_methods() {
	ClassDB::bind_method(D_METHOD("setup", "profile", "rng", "initial"), &NpcController::setup);
	ClassDB::bind_method(D_METHOD("poll", "ship", "context", "command", "delta", "block_beams"), &NpcController::poll);
	ClassDB::bind_method(D_METHOD("notify_hit"), &NpcController::notify_hit);
	ClassDB::bind_method(D_METHOD("transition", "state"), &NpcController::transition);
	ClassDB::bind_method(D_METHOD("inspect"), &NpcController::inspect);
	ClassDB::bind_method(D_METHOD("get_last_error"), &NpcController::get_last_error);
}
bool NpcController::setup(Object *profile, Object *rng, const String &initial) {
	_last_error = ErrorCode::INVALID_INPUT;
	if (!kind(profile, "NpcProfile") || !Object::cast_to<RandomNumberGenerator>(rng))
		return false;
	if (!is_known_state(initial))
		return false;
	Impl::Profile config;
	config.read(profile);
	if (!config.valid())
		return false;
	_impl = std::make_unique<Impl>();
	auto &s = *_impl;
	s.profile = config;
	s.rng = Ref<RandomNumberGenerator>(Object::cast_to<RandomNumberGenerator>(rng));
	s.perception_interval = 1 / std::max(s.profile.hz, .5);
	s.perception_cooldown = s.rng->randf() * s.perception_interval;
	s.cooldown = s.rng->randf() / std::max(s.profile.hz, .5);
	s.state = Impl::parse(initial);
	_last_error = ErrorCode::OK;
	return true;
}
bool NpcController::poll(Object *ship, Object *context, Object *command, double delta, bool block_beams) {
	_last_error = ErrorCode::INVALID_INPUT;
	if (!kind(ship, "Ship") || !kind(context, "NpcPilot") || !kind(command, "ShipCommand") || !std::isfinite(delta) ||
		delta < 0)
		return false;
	if (_impl->rng.is_null()) {
		_last_error = ErrorCode::NOT_READY;
		return false;
	}
	ObjectValue config = object(context, "profile");
	if (!kind(config, "NpcProfile"))
		return false;
	if (!position(ship).is_finite() || !velocity(ship).is_finite() || !facing(ship).is_finite())
		return false;
	Array triggers = command->get("fire_slots"), held_triggers = command->get("fire_held");
	if (triggers.size() != 4 || held_triggers.size() != 4)
		return false;
	Impl::Profile candidate_profile;
	candidate_profile.read(config);
	if (!candidate_profile.valid())
		return false;
	auto &s = *_impl;
	Vector2 candidate_home = s.home_set ? Vector2(context->get("home_position")) : position(ship);
	if (!candidate_home.is_finite())
		return false;
	const uint64_t ship_id = id(ship), context_id = id(context), command_id = id(command);
	// 入口拒绝不更新配置/时钟/RNG；脚本回调的世界副作用不在事务范围内。
	s.profile = candidate_profile;
	s.blocked_beams = block_beams;
	s.hit_left = std::max(0.0, s.hit_left - delta);
	if (!s.home_set) {
		s.home = candidate_home;
		context->set("home_position", s.home);
		s.home_set = true;
		if (s.state == Impl::Mode::FLEE)
			s.safe_elapsed = 0;
		s.cooldown = 0;
	} else
		s.home = candidate_home;
	s.low_fuel = !boolean(ship, "infinite_fuel") && number(ship, "fuel_amount_max") > 0 &&
				 number(ship, "fuel_amount") / number(ship, "fuel_amount_max") < s.profile.fuel;
	context->set("low_fuel", s.low_fuel);
	s.cooldown -= delta;
	if (s.cooldown > 0) {
		Object *t = live(resolve(s.intent.target));
		if (!t)
			t = live(resolve(s.target));
		bool firing = false;
		for (int i = 0; i < 4; ++i)
			if (s.intent.fire && (s.fire[i] || s.held[i]))
				firing = true;
		if (firing ||
			(t && position(ship).distance_squared_to(position(t)) <= s.profile.effective() * s.profile.effective()))
			s.evaluate_fire(ship, t, s.last_bold, delta);
		s.steer(ship, delta, false);
	} else {
		s.cooldown = 1 / std::max(s.profile.hz, .5);
		++s.full_polls;
		s.perceive(ship, context, delta);
		s.tick_state(ship, context, delta);
		s.intent = Impl::Intent();
		s.intent.target =
			s.state == Impl::Mode::IDLE || s.state == Impl::Mode::TRAVEL ? 0 : id(live(resolve(s.target)));
		s.last_bold = s.profile.style == 1 && s.state == Impl::Mode::ATTACK;
		s.evaluate_slots(ship, live(resolve(s.intent.target)), s.last_bold);
		s.evaluate_fire(ship, live(resolve(s.intent.target)), s.last_bold, delta);
		s.intent.range = s.desired_range;
		s.fill_intent(ship, context);
		s.steer(ship, delta, true);
	}
	// 晚期拒绝不写入任何命令字段；决策状态已推进，不允许直接脚本重试。
	_last_error = ErrorCode::OUTPUT_CHANGED;
	if (resolve(ship_id) != ship || resolve(context_id) != context || resolve(command_id) != command)
		return false;
	Vector2 direction = s.aim;
	if (!direction.is_finite()) {
		_last_error = ErrorCode::OUTPUT_FAILURE;
		return false;
	}
	direction = direction.length_squared() < .0001 ? facing(ship) : direction.normalized();
	if (!direction.is_finite()) {
		_last_error = ErrorCode::OUTPUT_FAILURE;
		return false;
	}
	if (resolve(context_id) != context || resolve(command_id) != command)
		return false;
	Array fire = command->get("fire_slots"), held = command->get("fire_held");
	if (fire.size() != 4 || held.size() != 4)
		return false;
	const bool thrust = s.thrusting && s.intent.thrust && (!s.low_fuel || s.intent.mode == Impl::Mode::FLEE);
	std::array<bool, 4> desired_fire{}, desired_held{};
	for (int i = 0; i < 4; ++i) {
		desired_fire[i] = s.intent.fire && s.fire[i];
		desired_held[i] = s.intent.fire && s.held[i];
	}
	command->set("aim_direction", direction);
	command->set("thrusting", thrust);
	for (int i = 0; i < 4; ++i) {
		fire[i] = desired_fire[i];
		held[i] = desired_held[i];
	}
	command->set("fire_slots", fire);
	command->set("fire_held", held);
	context->set("full_poll_count", s.full_polls);
	_last_error = ErrorCode::OK;
	return true;
}
void NpcController::notify_hit() {
	if (_impl->hit_left <= 0) {
		_impl->cooldown = 0;
		_impl->hit_left = .1;
	}
}
bool NpcController::transition(const String &name) {
	if (!is_known_state(name))
		return false;
	if (_impl->home_set)
		_impl->transition(Impl::parse(name));
	return true;
}
Dictionary NpcController::inspect() const {
	return _impl->inspect();
}

String NpcController::get_last_error() const {
	switch (_last_error) {
	case ErrorCode::INVALID_INPUT:
		return "invalid_input";
	case ErrorCode::NOT_READY:
		return "not_ready";
	case ErrorCode::OUTPUT_CHANGED:
		return "output_changed";
	case ErrorCode::OUTPUT_FAILURE:
		return "output_failure";
	default:
		return String();
	}
}
