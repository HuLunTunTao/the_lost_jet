#include "godot/npc/npc_runtime.h"
#include "godot/shared/interface_names.h"
#include <algorithm>
#include <cmath>
#include <godot_cpp/classes/scene_tree.hpp>
#include <godot_cpp/core/class_db.hpp>
using namespace godot;
using namespace npc;
using Impl = NpcController::Impl;
// 选敌节拍和换锁门槛。间隔落在 0.5–1 秒；保持和回切禁令长于一次交错通过。
constexpr double kScanInterval = 0.75;
constexpr double kTargetLockSeconds = 2.0;
constexpr double kSwitchBanSeconds = 2.0;
constexpr double kCloserMarginPx = 120.0;
constexpr double kCloserRatio = 0.72;
static bool is_known_state(const String &state) {
	return state == "Idle" || state == "Attack" || state == "Flee" || state == "Guard" || state == "Return" ||
		   state == "Travel";
}
static double effective_target_distance(Object *target, Vector2 origin) {
	double dist = origin.distance_to(position(target));
	if (boolean(target, symbols().invincible))
		return dist * 2.5 + 300.0;
	return dist;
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
	_mode_lock_left = 0;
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
void Impl::perceive(Object *ship, Object *context) {
	_built = true;
	_separation = Vector2();
	Object *prev = live(resolve(_target));
	_target = id(prev);
	const uint64_t ship_id = id(ship);
	const int64_t my_team = integer(ship, symbols().team_id);
	const Vector2 ship_pos = position(ship);
	ObjectValue r = roster(ship);
	Object *g = guard(context);
	const uint64_t guard_id = id(g);
	Vector2 origin = _profile._duty == 1 && g ? position(g) : ship_pos;
	auto *node = Object::cast_to<Node>(ship);
	if (!node || !node->is_inside_tree()) {
		_target = 0;
		_nearest = INFINITY;
		return;
	}
	Object *candidate = nullptr;
	Array fallback_allies;
	const bool prev_hostile = prev && prev != ship && integer(prev, symbols().team_id) != my_team;
	const bool prev_killable = prev_hostile && !boolean(prev, symbols().invincible);
	// 间隔未到就沿用当前锁。没目标时也等间隔，避免决策频率变成扫描频率。
	const bool scanned = _scan_cooldown <= 0.0;
	if (!scanned) {
		candidate = prev;
	} else if (r) {
		candidate = live(r->call(symbols().nearest_hostile_combatant, origin, my_team, ship));
		// 最近敌方是无敌建筑/炮台时，改找附近可击毁敌舰。已经锁着敌舰就不要再被炮台抢走。
		if (candidate && boolean(candidate, symbols().invincible) && r &&
			r->has_method(symbols().nearest_hostile_ship)) {
			const uint64_t cand_id = id(candidate);
			const double ship_search = std::max(_profile.effective() * 1.35, 1200.0);
			Object *hostile_ship = live(r->call(symbols().nearest_hostile_ship, origin, my_team, ship_search));
			candidate = live(resolve(cand_id));
			if (hostile_ship && !boolean(hostile_ship, symbols().invincible)) {
				if (prev_killable || !candidate ||
					origin.distance_to(position(hostile_ship)) < effective_target_distance(candidate, origin))
					candidate = hostile_ship;
			} else if (prev_killable) {
				candidate = prev;
			}
		} else if (prev_killable && candidate && boolean(candidate, symbols().invincible)) {
			candidate = prev;
		}
		_scan_cooldown = kScanInterval;
	} else {
		double best = INFINITY;
		Array list = node->get_tree()->get_nodes_in_group(symbols().combatant);
		for (int64_t i = 0; i < list.size(); ++i) {
			Object *o = live(list[i]);
			if (!o || o == ship)
				continue;
			if (integer(o, symbols().team_id) == my_team) {
				if (kind(o, symbols().type_ship))
					fallback_allies.append(o);
				continue;
			}
			if (prev_killable && boolean(o, symbols().invincible))
				continue;
			double eff = effective_target_distance(o, origin);
			if (eff < best) {
				best = eff;
				candidate = o;
			}
		}
		if (!candidate && prev_killable)
			candidate = prev;
		_scan_cooldown = kScanInterval;
	}
	const uint64_t candidate_id = id(candidate);
	// 名册回调之后重新解析。可击毁目标要连续两次扫描都近一截，并且过了最短保持，才允许换锁。
	if (resolve(ship_id) != ship) {
		_target = 0;
		_nearest = INFINITY;
		return;
	}
	candidate = live(resolve(candidate_id));
	prev = live(resolve(_target));
	if (prev && (prev == ship || integer(prev, symbols().team_id) == my_team))
		prev = nullptr;
	const bool prev_ok = prev && integer(prev, symbols().team_id) != my_team;
	const bool prev_live_killable = prev_ok && !boolean(prev, symbols().invincible);
	const double keep_limit = std::max(_profile.effective() * 1.45, _max_range * 1.25);
	Object *chosen = candidate;
	if (prev_live_killable && origin.distance_to(position(prev)) <= keep_limit) {
		chosen = prev;
		const bool banned = candidate && id(candidate) == _switch_ban_id && _switch_ban_left > 0.0;
		const bool challenger = scanned && candidate && candidate != prev &&
								!boolean(candidate, symbols().invincible) && !banned;
		if (challenger) {
			const double prev_dist = origin.distance_to(position(prev));
			const double cand_dist = origin.distance_to(position(candidate));
			const bool much_closer = cand_dist + kCloserMarginPx <= prev_dist && cand_dist < prev_dist * kCloserRatio;
			if (much_closer && id(candidate) == _pending_target) {
				_pending_hits += 1;
			} else if (much_closer) {
				_pending_target = id(candidate);
				_pending_hits = 1;
			} else {
				_pending_target = 0;
				_pending_hits = 0;
			}
			if (_lock_left <= 0.0 && much_closer && _pending_hits >= 2) {
				_switch_ban_id = id(prev);
				_switch_ban_left = kSwitchBanSeconds;
				_lock_left = kTargetLockSeconds;
				_pending_target = 0;
				_pending_hits = 0;
				chosen = candidate;
			}
		}
	} else if (prev_ok && boolean(prev, symbols().invincible) && candidate &&
			   !boolean(candidate, symbols().invincible)) {
		chosen = candidate;
		_lock_left = kTargetLockSeconds;
		_pending_target = 0;
		_pending_hits = 0;
	} else if (!prev_live_killable && candidate && !boolean(candidate, symbols().invincible)) {
		chosen = candidate;
		_lock_left = kTargetLockSeconds;
		_pending_target = 0;
		_pending_hits = 0;
	} else if (!chosen && prev) {
		chosen = prev;
	}
	if (prev_live_killable && chosen && chosen != prev && !boolean(chosen, symbols().invincible)) {
		if (_switch_ban_id != id(prev)) {
			_switch_ban_id = id(prev);
			_switch_ban_left = kSwitchBanSeconds;
		}
		if (_lock_left <= 0.0)
			_lock_left = kTargetLockSeconds;
	}
	_target = id(chosen);
	if (chosen) {
		_last_pos = position(chosen);
		_last_valid = true;
	}
	// 最近威胁距离使用真实最近敌方（若 candidate 存在且更近），保证逃跑安全计时准确。
	_nearest = INFINITY;
	Object *threat = chosen;
	if (candidate && chosen) {
		const double dc = ship_pos.distance_to(position(candidate));
		const double dt = ship_pos.distance_to(position(chosen));
		if (dc < dt) {
			_nearest = dc;
			threat = candidate;
		} else {
			_nearest = dt;
		}
	} else if (chosen) {
		_nearest = ship_pos.distance_to(position(chosen));
	}
	// 仅在需要时遍历同队舰船：ATTACK 计算轻量防挤撞分离，FLEE 计算正确量纲的汇合向量。
	const bool need_separation = _state == Mode::ATTACK;
	const bool need_flee_allies =
		_state == Mode::FLEE || (number(ship, symbols().hp_max) > 0 &&
								 number(ship, symbols().hp) / number(ship, symbols().hp_max) < _profile._flee + .05);
	Array allies;
	if (need_separation || need_flee_allies) {
		if (r) {
			Dictionary teams = r->get(symbols().ships_by_team);
			allies = teams.get(my_team, Array());
		} else {
			allies = fallback_allies;
		}
	}
	if (need_separation && !allies.is_empty()) {
		const double sep_radius = std::max(_hull_radius * 3.4, 76.0);
		const double sep_sq = sep_radius * sep_radius;
		Vector2 sep;
		int neighbors = 0;
		for (int64_t i = 0; i < allies.size(); ++i) {
			Object *o = validated_object(allies[i]);
			auto *other = Object::cast_to<Node2D>(o);
			if (!other || o == ship)
				continue;
			Vector2 diff = ship_pos - other->get_global_position();
			double d2 = diff.length_squared();
			if (d2 >= sep_sq || d2 < .0001)
				continue;
			double d = std::sqrt(d2);
			double strength = (sep_radius - d) / sep_radius;
			sep += (diff / to_real(d)) * to_real(strength * strength);
			if (++neighbors >= 6)
				break;
		}
		if (sep.length_squared() > 1.0)
			sep = sep.normalized();
		_separation = sep;
	}
	// 逃跑向量：统一归一化量纲，敌人斥力为主导，友军/老家仅作辅助引导，绝不压过避敌。
	Vector2 flee;
	Vector2 away_threat;
	if (threat) {
		Vector2 offset = ship_pos - position(threat);
		away_threat = offset.length_squared() < 1.0 ? -facing(ship) : offset.normalized();
		flee += away_threat * 1.4;
	}
	if (need_flee_allies && !allies.is_empty()) {
		Vector2 ally_dir;
		int count = 0;
		for (int64_t i = 0; i < allies.size(); ++i) {
			Object *o = validated_object(allies[i]);
			auto *other = Object::cast_to<Node2D>(o);
			if (!other || o == ship)
				continue;
			Vector2 to = other->get_global_position() - ship_pos;
			if (to.length_squared() > 1.0) {
				ally_dir += to.normalized();
				++count;
			}
		}
		if (count > 0 && ally_dir.length_squared() > .0001)
			flee += ally_dir.normalized() * .25;
	}
	if (_home != ship_pos) {
		Vector2 to = _home - ship_pos;
		if (to.length_squared() > 1.0)
			flee += to.normalized() * .30;
	}
	if (away_threat.length_squared() > .0001 && flee.length_squared() > .0001) {
		// 禁止友军或老家方向把船拉回敌人正面。
		double toward_enemy = flee.normalized().dot(-away_threat);
		if (toward_enemy > .15)
			flee += away_threat * to_real((toward_enemy - .15) * flee.length() + .5);
	}
	_flee_direction = flee.length_squared() < .0001 ? -facing(ship) : flee.normalized();
	// threat_near_protectee 是可观察感知字段；仅在本拍真的重扫、且存在护卫对象时查询。
	if (scanned) {
		g = resolve(guard_id);
		if (g && r)
			r->call(symbols().nearest_hostile_combatant, position(g), my_team, ship);
	}
}
void Impl::tick_state(Object *ship, Object *context, double full_dt) {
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
			_safe_elapsed += full_dt;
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
		_intent._goal = pos + dir.normalized() * 480;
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
		Vector2 anchor = position(host ? host : t);
		Vector2 away = pos - anchor;
		double range = _intent._range;
		if (host) {
			range += extent(host);
			if (away.length_squared() < 1)
				away = position(t) - anchor;
			if (away.length_squared() < .0001)
				away = facing(ship);
			if (away.length_squared() < .0001)
				away = Vector2(1, 0);
		} else if (away.length_squared() < .0001)
			away = Vector2(1, 0);
		_intent._range = range;
		Vector2 goal = anchor + away.normalized() * to_real(range);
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
	d["thrust_strength"] = _thrust_strength;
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
	s._cooldown = s._rng->randf() / std::max(s._profile._hz, .5);
	s._scan_cooldown = s._rng->randf() * kScanInterval;
	s._orbit_sign = s._rng->randf() >= .5 ? 1.0 : -1.0;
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
	// 入口拒绝不修改配置/时钟/RNG；脚本回调的世界副作用不在事务范围内。
	s._profile = candidate_profile;
	s._blocked_beams = block_beams;
	s._hit_left = std::max(0.0, s._hit_left - delta);
	s._scan_cooldown = std::max(0.0, s._scan_cooldown - delta);
	s._lock_left = std::max(0.0, s._lock_left - delta);
	s._switch_ban_left = std::max(0.0, s._switch_ban_left - delta);
	s._full_elapsed += delta;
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
			s.evaluate_fire(ship, t, s._last_bold);
		s.steer(ship, delta, false, 0.0);
	} else {
		const double full_dt = std::max(s._full_elapsed, delta);
		s._full_elapsed = 0.0;
		s._cooldown = 1 / std::max(s._profile._hz, .5);
		++s._full_polls;
		s.perceive(ship, context);
		s.tick_state(ship, context, full_dt);
		s._intent = Impl::Intent();
		s._intent._target =
			s._state == Impl::Mode::IDLE || s._state == Impl::Mode::TRAVEL ? 0 : id(live(resolve(s._target)));
		s._last_bold = s._profile._style == 1 && s._state == Impl::Mode::ATTACK;
		s.evaluate_slots(ship, live(resolve(s._intent._target)), s._last_bold);
		s.evaluate_fire(ship, live(resolve(s._intent._target)), s._last_bold);
		s._intent._range = s._desired_range;
		s.fill_intent(ship, context);
		s.steer(ship, delta, true, full_dt);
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
	const double strength =
		thrust && std::isfinite(s._thrust_strength) ? std::clamp(s._thrust_strength, 0.0, 1.0) : 1.0;
	std::array<bool, 4> desired_fire{}, desired_held{};
	for (int i = 0; i < 4; ++i) {
		desired_fire[i] = s._intent._fire && s._fire[i];
		desired_held[i] = s._intent._fire && s._held[i];
	}
	command->set(symbols().aim_direction, direction);
	command->set(symbols().thrusting, thrust);
	command->set(symbols().thrust_strength, strength);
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
