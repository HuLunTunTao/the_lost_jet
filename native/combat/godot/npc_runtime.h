#pragma once
#include "npc_controller.h"
#include "npc_support.h"
#include <array>
#include <godot_cpp/classes/resource.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>
#include <limits>
#include <vector>
inline constexpr double NPC_PI = 3.1415926535897932384626433832795;
inline constexpr double NPC_TAU = 2.0 * NPC_PI;

// 私有实现：配置来自 NpcProfile，动态目标通过 ObjectID 每次解析。
struct NpcController::Impl {
	using Object = godot::Object;
	using Vector2 = godot::Vector2;
	enum class Mode : int32_t { IDLE, ATTACK, FLEE, GUARD, RETURN, TRAVEL };
	struct Profile {
		int64_t personality = 0, style = 0, duty = 0;
		double engage = 900, leash = 400, flee = .15, exit_hp = .5, safe_seconds = 4, fuel = .2, max_speed = 350,
			   bold = .65, minimum = 80, noise = 3, hz = 6, guard = 90;
		void read(Object *o);
		bool valid() const;
		double effective() const {
			return personality == 1 ? engage * 1.5 : engage;
		}
	} profile;
	struct Intent {
		Mode mode = Mode::IDLE;
		uint64_t target = 0, grid = 0;
		Vector2 goal, ff, center, closest, normal = Vector2(1, 0);
		double range = 450, radius = 0, sdf = 0;
		bool fire = false, thrust = false, contour = false;
	} intent;
	godot::Ref<godot::RandomNumberGenerator> rng;
	Mode state = Mode::IDLE, previous = Mode::IDLE;
	bool home_set = false, built = false, last_valid = false, low_fuel = false, last_bold = false;
	Vector2 home, last_pos, flee_direction = Vector2(1, 0);
	uint64_t target = 0;
	double cooldown = 0, perception_cooldown = 0, perception_interval = 1.0 / 6.0, hit_left = 0, safe_elapsed = 0,
		   nearest = std::numeric_limits<double>::infinity();
	int64_t full_polls = 0;
	struct Slot {
		uint64_t weapon = 0;
		int kind = -1;
		// 与脚本求拦截点前的标量转换一致，输入边界转 double，不改资源弹速。
		double speed = 600;
		double preferred = 450, maximum = 900;
	};
	std::array<Slot, 4> slots;
	std::array<bool, 4> fire{}, held{};
	int primary_slot = 0, sticky = -1;
	uint64_t cached_ship = 0, slot_target = 0;
	double desired_range = 450, max_range = 900, missile_hold = 0, slot_distance = -1;
	bool slot_bold = false, can_fire = false, laser = false, melee = false, blocked_beams = false;
	Vector2 aim_point;
	godot::Ref<godot::PhysicsRayQueryParameters2D> ray;
	// 转向滞回和低通状态，严格使用原帧时钟与随机流。
	Vector2 aim = Vector2(1, 0), heading = Vector2(1, 0), v_smooth, smooth_aim;
	uint64_t aim_target = 0;
	bool thrusting = false, was_thrusting = false, want_speed = false, use_velocity = false, commit_aim = false;
	double shoot_left = 0, thrust_left = .4, orbit_sign = 0, noise_rad = 0, avoid_sign = 1;
	static Mode parse(const godot::String &name);
	static godot::String name(Mode mode);
	void transition(Mode next);
	Object *guard(Object *context);
	void perceive(Object *ship, Object *context, double delta);
	void tick_state(Object *ship, Object *context, double delta);
	void fill_intent(Object *ship, Object *context);
	npc::ObjectValue weapon_at(Object *ship, int i);
	npc::ObjectValue definition(Object *ship, int i);
	void sync_slots(Object *ship);
	Vector2 ranges(Object *ship, int i);
	bool ready(Object *ship, int i);
	bool close(Object *ship, int i);
	bool slot_ok(Object *ship, double distance, bool bold);
	double score(Object *ship, int i, double distance, bool bold);
	void evaluate_slots(Object *ship, Object *target, bool bold);
	void evaluate_fire(Object *ship, Object *target, bool bold, double delta);
	bool friendly_blocking(Object *ship, Object *target);
	Vector2 desired_velocity(Object *ship, double speed);
	Vector2 avoid(Object *ship, Vector2 v, Object *grid);
	Vector2 orbit_heading(Object *ship);
	Vector2 outward(Vector2 from) const;
	Vector2 reject_inward(Object *ship, Vector2 direction);
	bool inward(Object *ship, Vector2 direction);
	Vector2 shot_direction(Object *ship, double delta);
	bool thrust_aligned(Vector2 face, Vector2 direction) const;
	void steer(Object *ship, double delta, bool full);
	godot::Dictionary inspect() const;
};
