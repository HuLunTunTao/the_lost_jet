#include "godot/npc/npc_runtime.h"
#include "godot/shared/interface_names.h"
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
	_personality = integer(o, symbols().personality);
	_style = integer(o, symbols().attack_style);
	_duty = integer(o, symbols().duty);
	_engage = number(o, symbols().engage_radius, 900);
	_leash = number(o, symbols().leash_radius, 400);
	_flee = number(o, symbols().flee_hp_ratio, .15);
	_exit_hp = number(o, symbols().flee_exit_hp_ratio, .5);
	_safe_seconds = number(o, symbols().flee_safe_seconds, 4);
	_fuel = number(o, symbols().low_fuel_ratio, .2);
	_max_speed = number(o, symbols().max_speed, 350);
	_bold = number(o, symbols().bold_range_multiplier, .65);
	_minimum = number(o, symbols().minimum_safe_range, 80);
	_noise = number(o, symbols().aim_noise_deg, 3);
	_hz = number(o, symbols().decision_hz, 6);
	_guard = number(o, symbols().guard_offset, 90);
}
bool Impl::Profile::valid() const {
	if (_personality < 0 || _personality > 3 || _style < 0 || _style > 1 || _duty < 0 || _duty > 1)
		return false;
	for (double value :
		 {_engage, _leash, _flee, _exit_hp, _safe_seconds, _fuel, _max_speed, _bold, _minimum, _noise, _hz, _guard})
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
	if (next == _state)
		return;
	_previous = _state;
	_state = next;
	if (_state == Mode::FLEE)
		_safe_elapsed = 0;
}
Object *Impl::guard(Object *context) {
	Variant value = context->get(symbols().guard_target);
	Object *g = validated_object(value);
	if (!g || !Object::cast_to<Node2D>(g)) {
		if (value.get_type() != Variant::NIL)
			context->set(symbols().guard_target, Variant());
		return nullptr;
	}
	if (kind(g, symbols().type_ship) && boolean(g, symbols().is_dead)) {
		context->set(symbols().guard_target, Variant());
		return nullptr;
	}
	if (kind(g, symbols().type_combatant) && !live(g))
		return nullptr;
	return Object::cast_to<Node2D>(g);
}
// NOLINTNEXTLINE(bugprone-easily-swappable-parameters) 船体与 NpcPilot 上下文按位置传递是既有调用契约
void Impl::perceive(Object *ship, Object *context, double delta) {
	_perception_cooldown -= delta;
	Object *t = live(resolve(_target));
	_target = id(t);
	if (_built && _perception_cooldown > 0) {
		_nearest = t ? position(ship).distance_to(position(t)) : INFINITY;
		return;
	}
	_perception_cooldown = _perception_interval;
	_built = true;
	ObjectValue r = roster(ship);
	Object *g = guard(context);
	const uint64_t guard_id = id(g);
	Vector2 origin = _profile._duty == 1 && g ? position(g) : position(ship);
	auto *node = Object::cast_to<Node>(ship);
	if (!node || !node->is_inside_tree()) {
		_target = 0;
		return;
	}
	Array enemies, allies;
	if (!r) {
		Array list = node->get_tree()->get_nodes_in_group(symbols().plane);
		for (int64_t i = 0; i < list.size(); ++i) {
			Object *o = live(list[i]);
			if (!kind(o, symbols().type_ship) || o == ship)
				continue;
			if (number(o, symbols().team_id) == number(ship, symbols().team_id))
				allies.append(o);
			else
				enemies.append(o);
		}
	}
	if (r)
		t = live(r->call(symbols().nearest_hostile_combatant, origin, integer(ship, symbols().team_id), ship));
	else {
		t = nullptr;
		double best = INFINITY;
		Array list = node->get_tree()->get_nodes_in_group(symbols().combatant);
		for (int64_t i = 0; i < list.size(); ++i) {
			Object *o = live(list[i]);
			if (!o || o == ship || number(o, symbols().team_id) == number(ship, symbols().team_id))
				continue;
			double d = position(o).distance_squared_to(origin);
			if (d < best) {
				best = d;
				t = o;
			}
		}
	}
	_target = id(t);
	if (t) {
		_last_pos = position(t);
		_last_valid = true;
	}
	_nearest = INFINITY;
	Vector2 flee;
	if (t) {
		Vector2 offset = position(ship) - position(t);
		double d = offset.length_squared();
		_nearest = d > 0 ? std::sqrt(d) : 0;
		flee += d < 1 ? Vector2(1, 0) : offset / to_real(d);
	}
	if (!r && !t)
		for (int64_t i = 0; i < enemies.size(); ++i) {
			Object *o = live(enemies[i]);
			if (!o)
				continue;
			Vector2 offset = position(ship) - position(o);
			double d = offset.length_squared();
			if (d < _nearest * _nearest)
				_nearest = d > 0 ? std::sqrt(d) : 0;
			flee += d < 1 ? Vector2(1, 0) : offset / to_real(d);
		}
	if (r) {
		Dictionary teams = r->get(symbols().ships_by_team);
		allies = teams.get(integer(ship, symbols().team_id), Array());
	}
	for (int64_t i = 0; i < allies.size(); ++i) {
		Object *o = live(allies[i]);
		if (!kind(o, symbols().type_ship) || o == ship)
			continue;
		Vector2 to = position(o) - position(ship);
		if (to.length_squared() > 1)
			flee += to.normalized() * .2;
	}
	if (_home != position(ship)) {
		Vector2 to = _home - position(ship);
		if (to.length_squared() > 1)
			flee += to.normalized() * .35;
	}
	_flee_direction = flee.length_squared() < .0001 ? -facing(ship) : flee.normalized();
	// threat_near_protectee 是可观察感知字段；保持原查询的 pending 推进时序。
	g = resolve(guard_id);
	if (g && r)
		r->call(symbols().nearest_hostile_combatant, position(g), integer(ship, symbols().team_id), ship);
}
void Impl::tick_state(Object *ship, Object *context, double delta) {
	double hp = number(ship, symbols().hp_max) > 0 ? number(ship, symbols().hp) / number(ship, symbols().hp_max) : 1;
	Object *g = guard(context);
	ObjectValue formation = node_property(context, symbols().formation),
				escort = node_property(context, symbols().escort);
	Object *t = live(resolve(_target));
	_target = id(t);
	bool engageable = t && position(ship).distance_to(position(t)) <= _profile.effective();
	switch (_state) {
	case Mode::IDLE:
		if ((escort && g) || (g && _profile._duty == 1))
			transition(Mode::GUARD);
		else if (hp < _profile._flee && _nearest < INFINITY)
			transition(Mode::FLEE);
		else if (formation && !bool(formation->call(symbols().is_arrived)))
			transition(Mode::TRAVEL);
		else if (engageable)
			transition(Mode::ATTACK);
		break;
	case Mode::ATTACK:
		if (hp < _profile._flee)
			transition(Mode::FLEE);
		else if (g && _profile._duty == 1)
			transition(Mode::GUARD);
		else if (_profile._personality == 2 && position(ship).distance_to(_home) > _profile._leash)
			transition(Mode::RETURN);
		else if (!t) {
			if (_last_valid) {
				if (position(ship).distance_to(_last_pos) <= 48) {
					_last_valid = false;
					transition(Mode::IDLE);
				}
			} else
				transition(Mode::IDLE);
		}
		break;
	case Mode::FLEE:
		if (_nearest > std::max(_profile.effective() * .75, 200.0))
			_safe_elapsed += delta;
		else
			_safe_elapsed = 0;
		if (hp >= _profile._exit_hp || _safe_elapsed >= _profile._safe_seconds)
			transition(hp < _profile._flee || _previous == Mode::FLEE ? Mode::IDLE : _previous);
		break;
	case Mode::GUARD:
		if (hp < _profile._flee)
			transition(Mode::FLEE);
		else if (!g)
			transition(engageable ? Mode::ATTACK : Mode::IDLE);
		break;
	case Mode::RETURN:
		if (hp < _profile._flee)
			transition(Mode::FLEE);
		else if (position(ship).distance_to(_home) <= 48)
			transition(Mode::IDLE);
		break;
	case Mode::TRAVEL:
		if (hp < _profile._flee && _nearest < INFINITY)
			transition(Mode::FLEE);
		else if (!formation)
			transition(Mode::IDLE);
		else {
			bool arrived = formation->call(symbols().is_arrived);
			if (!formation || (arrived && position(ship).distance_to(Vector2(formation->call(
											  "slot_position", integer(context, symbols().formation_slot)))) <= 56))
				transition(Mode::IDLE);
		}
		break;
	}
}
// NOLINTNEXTLINE(bugprone-easily-swappable-parameters) 船体与 NpcPilot 上下文按位置传递是既有调用契约
void Impl::fill_intent(Object *ship, Object *context) {
	_intent._mode = _state;
	_intent._fire = _intent._target != 0;
	_intent._thrust = !_low_fuel;
	Vector2 pos = position(ship);
	if (_state == Mode::IDLE) {
		_intent._goal = pos;
		_intent._fire = false;
		_intent._thrust = false;
		return;
	}
	if (_state == Mode::TRAVEL) {
		_intent._fire = false;
		ObjectValue formation = node_property(context, symbols().formation);
		if (!formation) {
			node_property(context, symbols().formation);
			_intent._goal = pos;
			return;
		}
		Vector2 slot = formation->call(symbols().slot_position, integer(context, symbols().formation_slot));
		if (!formation) {
			node_property(context, symbols().formation);
			_intent._goal = pos;
			_intent._thrust = false;
			return;
		}
		_intent._ff = formation->get(symbols().anchor_velocity);
		ObjectValue grid = object(formation, symbols().nav_grid);
		_intent._grid = id(grid);
		if (grid && grid->has_method(symbols().has_line_of_sight) &&
			!bool(grid->call(symbols().has_line_of_sight, pos, slot)) && grid) {
			PackedVector2Array path = grid->call(symbols().find_path, pos, slot, false);
			if (path.size() >= 2)
				slot = path[1];
		}
		_intent._goal = slot + _intent._ff * .12;
		return;
	}
	if (_state == Mode::RETURN) {
		_intent._grid = id(nav_grid(ship));
		_intent._goal = _home;
		return;
	}
	if (_state == Mode::FLEE) {
		_intent._fire = true;
		_intent._thrust = true;
		Vector2 dir = _flee_direction;
		if (dir.length_squared() < .0001)
			dir = -facing(ship);
		_intent._goal = pos + dir.normalized() * 420;
		ObjectValue grid = nav_grid(ship);
		_intent._grid = id(grid);
		if (grid && grid->has_method(symbols().find_path) && grid->has_method(symbols().has_line_of_sight) &&
			!bool(grid->call(symbols().has_line_of_sight, pos, _intent._goal)) && grid) {
			PackedVector2Array path = grid->call(symbols().find_path, pos, _intent._goal, false);
			if (path.size() >= 2)
				_intent._goal = path[1];
		}
		return;
	}
	if (_state == Mode::ATTACK) {
		ObjectValue grid = nav_grid(ship);
		Object *t = live(resolve(_intent._target));
		_intent._grid = id(grid);
		_intent._target = id(t);
		if (!t) {
			_intent._fire = false;
			_intent._goal = _last_valid ? _last_pos : pos;
			if (!_last_valid)
				_intent._thrust = false;
			return;
		}
		Object *host = host_building(t);
		Vector2 away = pos - position(host ? host : t);
		double range = _intent._range;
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
		bool los = grid && grid->has_method(symbols().has_line_of_sight)
					   ? bool(grid->call(symbols().has_line_of_sight, pos, position(t)))
					   : blocker(ship, t) == nullptr;
		if (!los) {
			_intent._fire = false;
			_intent._goal = approach(ship, t, goal, grid);
		} else
			_intent._goal = goal;
		return;
	}
	ObjectValue escort = node_property(context, symbols().escort);
	Object *g = guard(context);
	Shape prim;
	double inflate;
	if (escort) {
		_intent._goal = escort->call(symbols().slot_position, integer(context, symbols().escort_slot));
		if (!escort) {
			node_property(context, symbols().escort);
			_intent._goal = pos;
			_intent._thrust = false;
			return;
		}
		_intent._ff = escort->get(symbols().protectee_velocity);
		_intent._center = escort->call(symbols().protectee_position);
		if (!escort) {
			node_property(context, symbols().escort);
			_intent._thrust = false;
			return;
		}
		_intent._radius = number(escort, symbols().ring_radius_px);
		g = node_property(escort, symbols().protectee);
		if (kind(g, symbols().type_ship) && boolean(g, symbols().is_dead)) {
			escort->set(symbols().protectee, Variant());
			g = nullptr;
		}
		prim = primary(g);
		inflate = number(escort, symbols().contour_inflate);
	} else {
		if (!g) {
			_intent._goal = pos;
			_intent._thrust = false;
			return;
		}
		double hold = std::max(_profile._minimum, _profile._guard);
		_intent._center = position(g);
		_intent._radius = hold;
		prim = primary(g);
		inflate = std::max(hold - (prim.shape.is_valid() ? half_extent(prim) : 16), 16.0);
		Object *t = live(resolve(_intent._target));
		_intent._target = id(t);
		Vector2 away = t ? position(t) - position(g) : pos - position(g);
		if (away.length_squared() < 1) {
			away = facing(ship);
			if (away.length_squared() < .0001)
				away = Vector2(1, 0);
		}
		_intent._goal = prim.shape.is_null() ? position(g) + away.normalized() * to_real(std::max(inflate, 16.0))
											 : ray_surface(prim, position(g), away, inflate);
	}
	if (g && prim.shape.is_valid() && prim.shape->get_class() != StringName("CircleShape2D")) {
		Surface q = query(prim, pos, inflate);
		_intent._contour = true;
		_intent._closest = q.closest;
		_intent._normal = q.normal;
		_intent._sdf = q.sdf;
	}
}
Dictionary Impl::inspect() const {
	Dictionary d;
#ifdef NPC_SANITIZED
	d["sanitizers"] = "address,undefined";
#else
	d["sanitizers"] = "none";
#endif
	d["v_smooth"] = _v_smooth;
	d["heading"] = _heading;
	d["state"] = name(_state);
	d["previous"] = name(_previous);
	d["mode"] = int(_intent._mode);
	d["target_id"] = _intent._target;
	d["primary_target_id"] = _target;
	d["aim"] = _aim;
	d["thrusting"] = _thrusting;
	d["full_poll_count"] = _full_polls;
	d["desired_range"] = _desired_range;
	d["max_range"] = _max_range;
	d["aim_point"] = _aim_point;
	d["primary_slot"] = _primary_slot;
	d["nearest"] = _nearest;
	d["flee_direction"] = _flee_direction;
	d["last_seen_pos"] = _last_pos;
	d["last_seen_valid"] = _last_valid;
	d["move_goal"] = _intent._goal;
	d["allow_fire"] = _intent._fire;
	d["allow_thrust"] = _intent._thrust;
	d["safe_elapsed"] = _safe_elapsed;
	d["profile_max_speed"] = _profile._max_speed;
	d["cooldown"] = _cooldown;
	d["rng_state"] = _rng.is_valid() ? _rng->get_state() : uint64_t(0);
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
	if (!kind(profile, symbols().type_npc_profile) || !Object::cast_to<RandomNumberGenerator>(rng))
		return false;
	if (!is_known_state(initial))
		return false;
	Impl::Profile config;
	config.read(profile);
	if (!config.valid())
		return false;
	_impl = std::make_unique<Impl>();
	auto &s = *_impl;
	s._profile = config;
	s._rng = Ref<RandomNumberGenerator>(Object::cast_to<RandomNumberGenerator>(rng));
	s._perception_interval = 1 / std::max(s._profile._hz, .5);
	s._perception_cooldown = s._rng->randf() * s._perception_interval;
	s._cooldown = s._rng->randf() / std::max(s._profile._hz, .5);
	s._state = Impl::parse(initial);
	_last_error = ErrorCode::OK;
	return true;
}
bool NpcController::poll(Object *ship, Object *context, Object *command, double delta, bool block_beams) {
	_last_error = ErrorCode::INVALID_INPUT;
	if (!kind(ship, symbols().type_ship) || !kind(context, symbols().type_npc_pilot) ||
		!kind(command, symbols().type_ship_command) || !std::isfinite(delta) || delta < 0)
		return false;
	if (_impl->_rng.is_null()) {
		_last_error = ErrorCode::NOT_READY;
		return false;
	}
	ObjectValue config = object(context, symbols().profile);
	if (!kind(config, symbols().type_npc_profile))
		return false;
	if (!position(ship).is_finite() || !velocity(ship).is_finite() || !facing(ship).is_finite())
		return false;
	Array triggers = command->get(symbols().fire_slots), held_triggers = command->get(symbols().fire_held);
	if (triggers.size() != 4 || held_triggers.size() != 4)
		return false;
	Impl::Profile candidate_profile;
	candidate_profile.read(config);
	if (!candidate_profile.valid())
		return false;
	auto &s = *_impl;
	Vector2 candidate_home = s._home_set ? Vector2(context->get(symbols().home_position)) : position(ship);
	if (!candidate_home.is_finite())
		return false;
	const uint64_t ship_id = id(ship), context_id = id(context), command_id = id(command);
	// 入口拒绝不更新配置/时钟/RNG；脚本回调的世界副作用不在事务范围内。
	s._profile = candidate_profile;
	s._blocked_beams = block_beams;
	s._hit_left = std::max(0.0, s._hit_left - delta);
	if (!s._home_set) {
		s._home = candidate_home;
		context->set(symbols().home_position, s._home);
		s._home_set = true;
		if (s._state == Impl::Mode::FLEE)
			s._safe_elapsed = 0;
		s._cooldown = 0;
	} else
		s._home = candidate_home;
	s._low_fuel = !boolean(ship, symbols().infinite_fuel) && number(ship, symbols().fuel_amount_max) > 0 &&
				  number(ship, symbols().fuel_amount) / number(ship, symbols().fuel_amount_max) < s._profile._fuel;
	context->set(symbols().low_fuel, s._low_fuel);
	s._cooldown -= delta;
	if (s._cooldown > 0) {
		Object *t = live(resolve(s._intent._target));
		if (!t)
			t = live(resolve(s._target));
		bool firing = false;
		for (int i = 0; i < 4; ++i)
			if (s._intent._fire && (s._fire[i] || s._held[i]))
				firing = true;
		if (firing ||
			(t && position(ship).distance_squared_to(position(t)) <= s._profile.effective() * s._profile.effective()))
			s.evaluate_fire(ship, t, s._last_bold, delta);
		s.steer(ship, delta, false);
	} else {
		s._cooldown = 1 / std::max(s._profile._hz, .5);
		++s._full_polls;
		s.perceive(ship, context, delta);
		s.tick_state(ship, context, delta);
		s._intent = Impl::Intent();
		s._intent._target =
			s._state == Impl::Mode::IDLE || s._state == Impl::Mode::TRAVEL ? 0 : id(live(resolve(s._target)));
		s._last_bold = s._profile._style == 1 && s._state == Impl::Mode::ATTACK;
		s.evaluate_slots(ship, live(resolve(s._intent._target)), s._last_bold);
		s.evaluate_fire(ship, live(resolve(s._intent._target)), s._last_bold, delta);
		s._intent._range = s._desired_range;
		s.fill_intent(ship, context);
		s.steer(ship, delta, true);
	}
	// 晚期拒绝不写入任何命令字段；决策状态已推进，不允许直接脚本重试。
	_last_error = ErrorCode::OUTPUT_CHANGED;
	if (resolve(ship_id) != ship || resolve(context_id) != context || resolve(command_id) != command)
		return false;
	Vector2 direction = s._aim;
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
	Array fire = command->get(symbols().fire_slots), held = command->get(symbols().fire_held);
	if (fire.size() != 4 || held.size() != 4)
		return false;
	const bool thrust = s._thrusting && s._intent._thrust && (!s._low_fuel || s._intent._mode == Impl::Mode::FLEE);
	std::array<bool, 4> desired_fire{}, desired_held{};
	for (int i = 0; i < 4; ++i) {
		desired_fire[i] = s._intent._fire && s._fire[i];
		desired_held[i] = s._intent._fire && s._held[i];
	}
	command->set(symbols().aim_direction, direction);
	command->set(symbols().thrusting, thrust);
	for (int i = 0; i < 4; ++i) {
		fire[i] = desired_fire[i];
		held[i] = desired_held[i];
	}
	command->set(symbols().fire_slots, fire);
	command->set(symbols().fire_held, held);
	context->set(symbols().full_poll_count, s._full_polls);
	_last_error = ErrorCode::OK;
	return true;
}
void NpcController::notify_hit() {
	if (_impl->_hit_left <= 0) {
		_impl->_cooldown = 0;
		_impl->_hit_left = .1;
	}
}
bool NpcController::transition(const String &name) {
	if (!is_known_state(name))
		return false;
	if (_impl->_home_set)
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
