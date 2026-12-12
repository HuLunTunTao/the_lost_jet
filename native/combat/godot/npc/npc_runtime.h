#pragma once
#include "godot/npc/npc_controller.h"
#include "godot/shared/combat_support.h"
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
		int64_t _personality = 0;
		int64_t _style = 0;
		int64_t _duty = 0;
		double _engage = 900;
		double _leash = 400;
		double _flee = .15;
		double _exit_hp = .5;
		double _safe_seconds = 4;
		double _fuel = .2;
		double _max_speed = 350;
		double _bold = .65;
		double _minimum = 80;
		double _noise = 3;
		double _hz = 6;
		double _guard = 90;
		void read(Object *o);
		bool valid() const;
		double effective() const {
			return _personality == 1 ? _engage * 1.5 : _engage;
		}
	} _profile;
	struct Intent {
		Mode _mode = Mode::IDLE;
		uint64_t _target = 0;
		uint64_t _grid = 0;
		Vector2 _goal;
		Vector2 _ff;
		Vector2 _center;
		Vector2 _closest;
		Vector2 _normal = Vector2(1, 0);
		double _range = 450;
		double _radius = 0;
		double _sdf = 0;
		bool _fire = false;
		bool _thrust = false;
		bool _contour = false;
	} _intent;
	godot::Ref<godot::RandomNumberGenerator> _rng;
	Mode _state = Mode::IDLE;
	Mode _previous = Mode::IDLE;
	bool _home_set = false;
	bool _built = false;
	bool _last_valid = false;
	bool _low_fuel = false;
	bool _last_bold = false;
	Vector2 _home;
	Vector2 _last_pos;
	Vector2 _flee_direction = Vector2(1, 0);
	Vector2 _separation;
	uint64_t _target = 0;
	double _cooldown = 0;
	// 累计自上次完整决策以来的真实经过时间，避免低频分支误用单帧 delta。
	double _full_elapsed = 0;
	// 全图选敌间隔，按真实每帧时间递减。完整决策约 6Hz，扫描本身不跟着每拍跑。
	double _scan_cooldown = 0;
	// 锁上可击毁目标后的最短保持，以及刚换走的目标的回切禁令。都按真实帧时间递减。
	double _lock_left = 0;
	double _switch_ban_left = 0;
	uint64_t _switch_ban_id = 0;
	// 连续扫描都明显更近的挑战者。中间没扫到的帧不增加次数。
	uint64_t _pending_target = 0;
	int _pending_hits = 0;
	double _hit_left = 0;
	double _safe_elapsed = 0;
	double _nearest = std::numeric_limits<double>::infinity();
	int64_t _full_polls = 0;
	double _accel = 100.0;
	double _zeta = 25.0;
	double _rot_speed = 10.0;
	double _hull_radius = 23.0;
	double _hull_max_length = 46.0;
	struct Slot {
		uint64_t _slot_node = 0;
		uint64_t _weapon = 0;
		int _kind = -1;
		// 与脚本求拦截点前的标量转换一致，输入边界转 double，不改资源弹速。
		double _speed = 600;
		double _preferred = 450;
		double _maximum = 900;
	};
	std::array<Slot, 4> _slots;
	std::array<bool, 4> _fire{};
	std::array<bool, 4> _held{};
	int _primary_slot = 0;
	int _sticky = -1;
	uint64_t _cached_ship = 0;
	uint64_t _slot_target = 0;
	double _desired_range = 450;
	double _max_range = 900;
	double _slot_distance = -1;
	bool _slot_bold = false;
	bool _can_fire = false;
	bool _laser = false;
	bool _melee = false;
	bool _blocked_beams = false;
	Vector2 _aim_point;
	godot::Ref<godot::PhysicsRayQueryParameters2D> _ray;
	// 转向、速度控制与推瞄仲裁状态，所有计时均按真实帧时间推进。
	Vector2 _aim = Vector2(1, 0);
	Vector2 _heading = Vector2(1, 0);
	Vector2 _v_smooth;
	bool _thrusting = false;
	bool _was_thrusting = false;
	double _thrust_strength = 1.0;
	bool _want_speed = false;
	bool _commit_aim = false;
	double _mode_lock_left = 0;
	double _orbit_sign = 0;
	double _noise_rad = 0;
	double _avoid_sign = 1;
	static Mode parse(const godot::String &name);
	static godot::String name(Mode mode);
	void transition(Mode next);
	Object *guard(Object *context);
	void perceive(Object *ship, Object *context);
	void tick_state(Object *ship, Object *context, double full_dt);
	void fill_intent(Object *ship, Object *context);
	npc::ObjectValue weapon_at(Object *ship, int i);
	npc::ObjectValue definition(Object *ship, int i);
	void sync_slots(Object *ship);
	Vector2 ranges(Object *ship, int i);
	bool ready(Object *ship, int i);
	bool has_ammo(Object *ship, int i);
	bool close(Object *ship, int i);
	bool slot_usable(Object *ship, int i, double distance, bool bold);
	bool slot_ok(Object *ship, double distance, bool bold);
	double score(Object *ship, int i, double distance, bool bold);
	void evaluate_slots(Object *ship, Object *target, bool bold);
	void evaluate_fire(Object *ship, Object *target, bool bold);
	bool friendly_blocking(Object *ship, Object *target);
	Vector2 desired_velocity(Object *ship, double speed);
	Vector2 avoid(Object *ship, Vector2 v, Object *grid);
	Vector2 orbit_heading(Object *ship);
	Vector2 outward(Vector2 from) const;
	Vector2 reject_inward(Object *ship, Vector2 direction);
	bool inward(Object *ship, Vector2 direction);
	Vector2 shot_direction(Object *ship);
	bool thrust_aligned(Vector2 face, Vector2 direction) const;
	void steer(Object *ship, double delta, bool full, double full_dt);
	godot::Dictionary inspect() const;
};
