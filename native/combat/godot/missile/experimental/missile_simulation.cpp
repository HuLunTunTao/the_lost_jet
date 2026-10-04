#include "godot/missile/experimental/missile_simulation.h"
#include "godot/shared/combat_support.h"
#include <algorithm>
#include <cmath>
#include <godot_cpp/classes/collision_object2d.hpp>
#include <godot_cpp/classes/engine.hpp>
#include <godot_cpp/classes/kinematic_collision2d.hpp>
#include <godot_cpp/classes/os.hpp>
#include <godot_cpp/classes/physics_server2d.hpp>
#include <godot_cpp/classes/scene_tree.hpp>
#include <godot_cpp/classes/script.hpp>
#include <godot_cpp/classes/world2d.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/utility_functions.hpp>
#include <limits>

using namespace godot;
namespace {
bool trusted_target(Object *target) {
	if (!target) {
		return true;
	}
	npc::ObjectValue value(target->get_script());
	auto *script = Object::cast_to<Script>(value);
	if (!script) {
		return false;
	}
	const String path = script->get_path();
	return path == "res://scripts/entity/ship/ship.gd" || path == "res://scripts/entity/ship/battlecruiser_ship.gd" ||
		   path == "res://scripts/entity/building/space_station.gd" ||
		   path == "res://scripts/entity/building/station_turret.gd";
}

bool number(const Dictionary &p, const char *key) {
	const Variant v = p.get(key, Variant());
	return (v.get_type() == Variant::FLOAT || v.get_type() == Variant::INT) && std::isfinite(double(v));
}

} // namespace

void MissileSimulation::_bind_methods() {
	ClassDB::bind_method(D_METHOD("get_motion_stats", "reset"), &MissileSimulation::get_motion_stats);
	ClassDB::bind_method(D_METHOD("_ccd_node_added", "node"), &MissileSimulation::ccd_node_added);
	ClassDB::bind_method(D_METHOD("_ccd_node_removed", "node"), &MissileSimulation::ccd_node_removed);
	ClassDB::bind_method(D_METHOD("spawn", "parameters"), &MissileSimulation::spawn);
	ClassDB::bind_method(D_METHOD("step", "delta"), &MissileSimulation::step);
	ClassDB::bind_method(D_METHOD("clear"), &MissileSimulation::clear);
	ClassDB::bind_method(D_METHOD("get_state", "handle"), &MissileSimulation::get_state);
	ClassDB::bind_method(D_METHOD("get_states"), &MissileSimulation::get_states);
	ClassDB::bind_method(D_METHOD("get_live_count"), &MissileSimulation::get_live_count);
	ClassDB::bind_method(D_METHOD("get_capacity"), &MissileSimulation::get_capacity);
	ClassDB::bind_method(D_METHOD("configure_draw", "meshes"), &MissileSimulation::configure_draw);
	ADD_SIGNAL(MethodInfo("detonated", PropertyInfo(Variant::DICTIONARY, "parameters")));
}

int64_t MissileSimulation::spawn(const Dictionary &p) {
	if (_cancel || _next_generation > INT32_MAX || !is_inside_tree() ||
		p.get("position", Variant()).get_type() != Variant::VECTOR2 ||
		p.get("velocity", Variant()).get_type() != Variant::VECTOR2 || !number(p, "speed") || !number(p, "life") ||
		!number(p, "turn") || !number(p, "padding") || !number(p, "damage") || !number(p, "radius") ||
		!number(p, "rotation") || p.get("team", Variant()).get_type() != Variant::INT ||
		p.get("damage_type", Variant()).get_type() != Variant::INT) {
		return 0;
	}
	Slot s;
	s.born_frame = Engine::get_singleton()->get_physics_frames();
	s.position = p["position"];
	s.velocity = p["velocity"];
	s.speed = p["speed"];
	s.life = p["life"];
	s.turn = p["turn"];
	s.padding = p["padding"];
	s.damage = p["damage"];
	s.radius = p["radius"];
	s.rotation = p["rotation"];
	s.team = p["team"];
	s.damage_type = p["damage_type"];
	if (!s.position.is_finite() || !s.velocity.is_finite() || s.velocity.length_squared() > 1e12 || s.speed < 0 ||
		s.speed > 1e6 || s.life < 0 || s.life > 1e6 || s.turn < 0 || s.turn > 1e6 || s.padding < 0 || s.padding > 1e6 ||
		s.damage < 0 || s.damage > 1e9 || s.radius < 0 || s.radius > 1e6 || s.damage_type < 0 || s.damage_type > 3) {
		return 0;
	}
	const Variant owner_value = p.get("owner", Variant()), target_value = p.get("target", Variant());
	if ((owner_value.get_type() != Variant::NIL && owner_value.get_type() != Variant::OBJECT) ||
		(target_value.get_type() != Variant::NIL && target_value.get_type() != Variant::OBJECT)) {
		return 0;
	}
	s.target = npc::id(npc::validated_object(target_value));
	s.owner = npc::id(npc::validated_object(owner_value));
	auto *proxy = Object::cast_to<CharacterBody2D>(npc::resolve(_proxy_id));
	if (!proxy) {
		proxy = memnew(CharacterBody2D);
		proxy->set_name("MissileMotionProxy");
		proxy->set_visible(false);
		proxy->set_collision_layer(0);
		proxy->set_collision_mask(6);
		proxy->set_motion_mode(CharacterBody2D::MOTION_MODE_FLOATING);
		proxy->set_physics_process(false);
		proxy->set_process(false);
		add_child(proxy);
		_proxy_id = proxy->get_instance_id();
		_shape.instantiate();
		_shape->set_radius(4.0f);
		PhysicsServer2D::get_singleton()->body_add_shape(proxy->get_rid(), _shape->get_rid());
	}
	if (!_ccd_configured) {
		_ccd_configured = true;
		auto *os = OS::get_singleton();
		_target_cache_enabled = os->get_environment("COMBAT_MISSILE_BATCH_CACHE") == "1";
		_ccd_enabled = os->get_environment("COMBAT_MISSILE_MOTION") == "circle_ccd" &&
					   os->get_environment("COMBAT_MISSILE_CCD_TRUST_NODE_WORLD") == "1";
	}
	if (_ccd_enabled && !_ccd_connected) {
		const Variant root = get_tree()->call("get_root");
		_ccd_world.initialize(Object::cast_to<Node>(npc::validated_object(root)));
		get_tree()->connect("node_added", Callable(this, "_ccd_node_added"));
		get_tree()->connect("node_removed", Callable(this, "_ccd_node_removed"));
		_ccd_connected = true;
	}
	// 代理不承载权威弹状态；初始化从干净的局部变换开始，保留原节点首帧姿态。
	proxy->set_transform(Transform2D());
	proxy->set_global_position(s.position);
	proxy->set_rotation(npc::to_real(s.rotation));
	s.transform = proxy->get_global_transform();
	s.rotation = proxy->get_rotation();
	uint32_t index = 0;
	if (_idle.empty() || _stepping) {
		if (_slots.size() >= UINT32_MAX || _active.size() >= _active.max_size()) {
			return 0;
		}
		// slots数量严格小于UINT32_MAX，句柄低32位保留0为非法。
		index = static_cast<uint32_t>(_slots.size());
		s.generation = _next_generation++;
		_slots.push_back(s);
	} else {
		index = _idle.back();
		_idle.pop_back();
		s.generation = _next_generation++;
		_slots[index] = s;
	}
	_slots[index].live = true;
	_active.push_back(index);
	return static_cast<int64_t>((uint64_t(s.generation) << 32) | (uint64_t(index) + 1));
}

Dictionary MissileSimulation::state(const Slot &s, uint32_t index) const {
	Dictionary p;
	p["position"] = s.position;
	p["velocity"] = s.velocity;
	p["rotation"] = s.rotation;
	p["life"] = s.life;
	p["target_id"] = s.target;
	p["team"] = s.team;
	p["damage"] = s.damage;
	p["damage_type"] = s.damage_type;
	p["radius"] = s.radius;
	p["handle"] = static_cast<int64_t>((uint64_t(s.generation) << 32) | (uint64_t(index) + 1));
	return p;
}
Dictionary MissileSimulation::get_state(int64_t handle) const {
	if (handle <= 0 || (uint64_t(handle) & UINT32_MAX) == 0) {
		return {};
	}
	const uint32_t index = static_cast<uint32_t>(uint64_t(handle) & UINT32_MAX) - 1;
	if (index >= _slots.size() || !_slots[index].live || _slots[index].generation != uint64_t(handle) >> 32) {
		return {};
	}
	return state(_slots[index], index);
}
Array MissileSimulation::get_states() const {
	Array out;
	for (auto index : _active) {
		if (_slots[index].live) {
			out.push_back(state(_slots[index], index));
		}
	}
	return out;
}
int64_t MissileSimulation::get_live_count() const {
	int64_t count = 0;
	for (auto index : _active) {
		count += _slots[index].live;
	}
	return count;
}
int64_t MissileSimulation::get_capacity() const {
	return static_cast<int64_t>(_slots.size());
}
void MissileSimulation::retire(uint32_t index) {
	Slot &s = _slots[index];
	s.live = false;
	// 代际耗尽不再复用该槽；不让旧句柄重新有效，也不生成负数句柄。
	if (s.generation < INT32_MAX) {
		_idle.push_back(index);
	}
}

bool MissileSimulation::stop_if_inactive(uint64_t self) {
	auto *remaining = Object::cast_to<MissileSimulation>(npc::resolve(self));
	if (!remaining) {
		return true;
	}
	if (!remaining->is_inside_tree() || remaining->is_queued_for_deletion()) {
		remaining->_stepping = false;
		remaining->clear();
		return true;
	}
	return false;
}

void MissileSimulation::invalidate_target_reads() {
	if (!_target_cache_enabled) {
		return;
	}
	if (++_target_epoch == 0) {
		for (auto &entry : _target_reads) {
			entry.epoch = 0;
		}
		_target_epoch = 1;
	}
}
MissileSimulation::TargetRead *MissileSimulation::target_read(uint64_t id) {
	// 混合ObjectID位，位置不参与战斗顺序；命中时仍验证完整ID与epoch。
	const uint64_t mixed = (id ^ (id >> 32)) * UINT64_C(11400714819323198485);
	return &_target_reads[(mixed >> 32) & 511];
}

void MissileSimulation::_physics_process(double delta) {
	advance(delta, true);
}
void MissileSimulation::step(double delta) {
	advance(delta, false);
}
void MissileSimulation::advance(double delta, bool physics_tick) {
	if (_stepping || _cancel || !is_inside_tree() || is_queued_for_deletion() || !std::isfinite(delta) || delta <= 0 ||
		delta > 1e6) {
		return;
	}
	if (!physics_tick) {
		_ccd_world.invalidate();
	}
	_stepping = true;
	invalidate_target_reads();
	const uint64_t self = get_instance_id();
	// 当帧生成弹不抢先于原节点的首次物理tick；手动差分step不受宿主帧计数限制。
	const std::size_t count = _active.size();
	const uint64_t frame = Engine::get_singleton()->get_physics_frames();
	for (std::size_t n = 0; n < count && !_cancel; ++n) {
		const uint32_t index = _active[n];
		// 回调spawn可扩容，仅保留值副本，写回前重新按索引取槽。
		Slot s = _slots[index];
		if (!s.live || (physics_tick && s.born_frame >= frame)) {
			continue;
		}
		s.life -= delta;
		Object *raw_target = npc::resolve(s.target);
		TargetRead *read = _target_cache_enabled && raw_target ? target_read(s.target) : nullptr;
		const bool cached = read && read->id == s.target && read->epoch == _target_epoch;
		const bool pure_target = cached || (!_ccd_enabled && !_target_cache_enabled) || trusted_target(raw_target);
		if (!pure_target) {
			// 任意脚本回调可能改动其他目标，不允许旧数值缓存跨越它。
			invalidate_target_reads();
			_ccd_world.invalidate();
		}
		Object *target = cached ? (read->alive ? raw_target : nullptr) : npc::live(raw_target);
		if (stop_if_inactive(self)) {
			return;
		}
		if (_cancel) {
			break;
		}
		if (read && pure_target) {
			if (cached) {
				++_target_hits;
			} else {
				++_target_misses;
				*read = TargetRead{};
				read->id = s.target;
				read->epoch = _target_epoch;
				read->alive = target != nullptr;
				read->position = npc::position(target);
			}
		} else {
			read = nullptr;
		}
		if (!target) {
			s.target = 0;
		} else {
			const Vector2 to = (read ? read->position : npc::position(target)) - s.position;
			if (double(Variant(to).call("length_squared")) >= 1.0) {
				const double angle = double(Variant(s.velocity).call("angle"));
				const double want = double(Variant(to).call("angle"));
				const double limit = s.turn * delta;
				const double next =
					angle + std::clamp(UtilityFunctions::wrapf(want - angle, -Math::PI, Math::PI), -limit, limit);
				const Vector2 direction = Variant::call_static(Variant::VECTOR2, "from_angle", next);
				s.velocity = direction * npc::to_real(s.speed);
			}
		}
		s.rotation = npc::to_real(double(Variant(s.velocity).call("angle")));
		const Vector2 travel = s.velocity * npc::to_real(delta);
		if (!travel.is_finite()) {
			_cancel = true;
			break;
		}
		auto *proxy = Object::cast_to<CharacterBody2D>(npc::resolve(_proxy_id));
		if (!proxy) {
			_cancel = true;
			break;
		}
		// 当前所有武器/船体查询均排除弹体层；共享代理本身layer=0，不进入候选名册。
		RID owner_rid;
		if (auto *owner = Object::cast_to<CollisionObject2D>(npc::resolve(s.owner))) {
			if (!owner->is_queued_for_deletion()) {
				owner_rid = owner->get_rid();
			}
		}
		if (owner_rid != _excluded) {
			auto *server = PhysicsServer2D::get_singleton();
			if (_excluded.is_valid()) {
				server->body_remove_collision_exception(proxy->get_rid(), _excluded);
			}
			if (owner_rid.is_valid()) {
				server->body_add_collision_exception(proxy->get_rid(), owner_rid);
			}
			_excluded = owner_rid;
		}
		// 直接恢复节点缓存值，避免首帧先分解矩阵而改变原scale=1的舍入路径。
		proxy->set_scale(s.scale);
		proxy->set_skew(npc::to_real(s.skew));
		proxy->set_global_position(s.position);
		proxy->set_rotation(npc::to_real(s.rotation));
		Ref<KinematicCollision2D> collision;
		uint64_t ccd_collider = 0;
		double fraction = 1.0;
		const Transform2D before = _ccd_enabled ? proxy->get_global_transform() : Transform2D();
		const bool unit_proxy = !_ccd_enabled || (std::abs(double(before[0].length()) - 1.0) <= 1e-6 &&
												  std::abs(double(before[1].length()) - 1.0) <= 1e-6 &&
												  std::abs(double(before[0].dot(before[1]))) <= 1e-6);
		if (_ccd_enabled && pure_target && (read || trusted_target(target)) && unit_proxy &&
			_ccd_world.trace(this, frame, s.position, travel, owner_rid.is_valid() ? s.owner : 0, fraction,
							 ccd_collider)) {
			++_motion_native;
			Transform2D moved = before;
			moved[2] += travel * npc::to_real(fraction);
			proxy->set_global_transform(moved);
		} else {
			++_motion_engine;
			ccd_collider = 0;
			collision = proxy->move_and_collide(travel);
		}
		s.transform = proxy->get_global_transform();
		s.position = s.transform[2];
		s.rotation = proxy->get_rotation();
		s.scale = proxy->get_scale();
		s.skew = proxy->get_skew();
		bool explode = false;
		if (collision.is_valid() || ccd_collider != 0) {
			Object *collider = ccd_collider != 0 ? ObjectDB::get_instance(ccd_collider) : collision->get_collider();
			if (_target_cache_enabled && !trusted_target(collider)) {
				// 自定义collider的team_id属性访问也可能执行脚本。
				invalidate_target_reads();
				_ccd_world.invalidate();
			}
			explode = !(npc::kind(collider, "Ship") && npc::integer(collider, "team_id") == s.team);
			if (stop_if_inactive(self)) {
				return;
			}
		}
		if (!explode && s.life <= 0) {
			explode = true;
		}
		if (!explode) {
			const bool read_valid = read && read->id == s.target && read->epoch == _target_epoch;
			if (!read_valid && (_ccd_enabled || _target_cache_enabled) && !trusted_target(npc::resolve(s.target))) {
				invalidate_target_reads();
				_ccd_world.invalidate();
			}
			target = read_valid ? (read->alive ? npc::resolve(s.target) : nullptr) : npc::live(npc::resolve(s.target));
			if (!read_valid) {
				read = nullptr;
			}
			if (stop_if_inactive(self)) {
				return;
			}
			if (_cancel) {
				break;
			}
			if (target) {
				double radius = 24.0;
				if (read && read->radius_valid) {
					radius = read->radius;
				} else if (npc::kind(target, "Ship")) {
					const Variant value = target->call("hull_radius");
					if (stop_if_inactive(self)) {
						return;
					}
					target = npc::resolve(s.target);
					if (target && (value.get_type() == Variant::INT || value.get_type() == Variant::FLOAT) &&
						std::isfinite(double(value))) {
						radius = value;
					}
				}
				if (read && read->id == s.target && read->epoch == _target_epoch) {
					read->radius = radius;
					read->radius_valid = true;
				}
				if (target) {
					explode =
						double(
							Variant(s.position).call("distance_to", read ? read->position : npc::position(target))) <=
						s.padding + radius;
				}
			}
		}
		if (_cancel) {
			break;
		}
		_slots[index] = s;
		if (explode) {
			const Dictionary event = state(s, index);
			retire(index);
			emit_signal("detonated", event);
			if (stop_if_inactive(self)) {
				return;
			}
			invalidate_target_reads();
			_ccd_world.invalidate();
		}
	}
	// 稳定压缩；回调产生的新活弹保留在尾部，不用swap-remove改变引爆次序。
	_active.erase(std::remove_if(_active.begin(), _active.end(), [this](uint32_t i) { return !_slots[i].live; }),
				  _active.end());
	_stepping = false;
	if (_cancel) {
		clear();
	}
}

void MissileSimulation::configure_draw(const Array &meshes) {
	if (meshes.size() != 3) {
		return;
	}
	for (int i = 0; i < 3; ++i) {
		_meshes[i] = Ref<MultiMesh>(Object::cast_to<MultiMesh>(npc::validated_object(meshes[i])));
	}
}
void MissileSimulation::_process(double delta) {
	if (!std::isfinite(delta) || delta < 0 || delta > 1e6 || is_queued_for_deletion()) {
		return;
	}
	int64_t counts[3] = {};
	for (auto index : _active) {
		Slot &s = _slots[index];
		if (s.live) {
			s.age += delta;
			// fmod限定[0,3)，整数转换范围已证明。
			++counts[static_cast<int>(std::fmod(s.age * 12.0, 3.0))];
		}
	}
	for (int f = 0; f < 3; ++f) {
		if (_meshes[f].is_null()) {
			return;
		}
		if (counts[f] > INT32_MAX / 2) {
			UtilityFunctions::push_error("missile batch draw capacity overflow");
			clear();
			return;
		}
		int64_t capacity = _meshes[f]->get_instance_count();
		while (capacity < counts[f]) {
			capacity = std::max(int64_t(64), capacity * 2);
		}
		if (_buffers[f].size() != capacity * 8) {
			if (_buffers[f].resize(capacity * 8) != OK) {
				clear();
				UtilityFunctions::push_error("missile batch draw allocation failed");
				return;
			}
			_meshes[f]->set_instance_count(static_cast<int32_t>(capacity));
		}
	}
	int64_t written[3] = {};
	const Transform2D inverse = get_global_transform().affine_inverse();
	for (auto index : _active) {
		const Slot &s = _slots[index];
		if (!s.live) {
			continue;
		}
		const int f = static_cast<int>(std::fmod(s.age * 12.0, 3.0));
		const Transform2D xf = inverse * s.transform * Transform2D(1.5708f, Vector2());
		float *buffer = _buffers[f].ptrw() + written[f]++ * 8;
		buffer[0] = xf[0].x;
		buffer[1] = xf[1].x;
		buffer[2] = 0;
		buffer[3] = xf[2].x;
		buffer[4] = xf[0].y;
		buffer[5] = xf[1].y;
		buffer[6] = 0;
		buffer[7] = xf[2].y;
	}
	for (int f = 0; f < 3; ++f) {
		_meshes[f]->set_buffer(_buffers[f]);
		_meshes[f]->set_visible_instance_count(static_cast<int32_t>(counts[f]));
	}
}
void MissileSimulation::clear() {
	if (_stepping) {
		_cancel = true;
		return;
	}
	if (auto *proxy = Object::cast_to<Node>(npc::resolve(_proxy_id))) {
		if (proxy->get_parent() == this) {
			remove_child(proxy);
		}
		proxy->queue_free();
	}
	_ccd_world.invalidate();
	_proxy_id = 0;
	_excluded = RID();
	_shape.unref();
	_slots.clear();
	_active.clear();
	_idle.clear();
	for (auto &mesh : _meshes) {
		if (mesh.is_valid()) {
			mesh->set_visible_instance_count(0);
		}
	}
	_cancel = false;
}
void MissileSimulation::_exit_tree() {
	disconnect_ccd();
	clear();
}
MissileSimulation::~MissileSimulation() {
	disconnect_ccd();
	_stepping = false;
	clear();
}

void MissileSimulation::ccd_node_added(Node *node) {
	_ccd_world.added(node);
}
void MissileSimulation::ccd_node_removed(Node *node) {
	_ccd_world.removed(node);
}
void MissileSimulation::disconnect_ccd() {
	if (_ccd_connected && get_tree()) {
		get_tree()->disconnect("node_added", Callable(this, "_ccd_node_added"));
		get_tree()->disconnect("node_removed", Callable(this, "_ccd_node_removed"));
	}
	_ccd_connected = false;
}
Dictionary MissileSimulation::get_motion_stats(bool reset) {
	Dictionary result = _ccd_world.stats(reset);
	result["enabled"] = _ccd_enabled;
	result["target_cache_enabled"] = _target_cache_enabled;
	result["target_cache_hits"] = _target_hits;
	result["target_cache_misses"] = _target_misses;
	result["native_motion_steps"] = _motion_native;
	result["engine_motion_steps"] = _motion_engine;
	if (reset) {
		_motion_native = _motion_engine = _target_hits = _target_misses = 0;
	}
	return result;
}
