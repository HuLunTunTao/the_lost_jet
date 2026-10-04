#pragma once
#include "godot/missile/experimental/missile_circle_world.h"
#include <array>
#include <godot_cpp/classes/character_body2d.hpp>
#include <godot_cpp/classes/circle_shape2d.hpp>
#include <godot_cpp/classes/multi_mesh.hpp>
#include <godot_cpp/classes/node2d.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <vector>

// 实验后端：连续状态与共享圆形运动代理，场景树只拥有管理器。原节点后端保持为参考。
class MissileSimulation : public godot::Node2D {
	GDCLASS(MissileSimulation, godot::Node2D)
	struct Slot {
		godot::Vector2 position;
		godot::Vector2 velocity;
		godot::Transform2D transform;
		godot::Vector2 scale = godot::Vector2(1, 1);
		double skew = 0.0;
		uint64_t owner = 0;
		uint64_t target = 0;
		uint64_t born_frame = 0;
		uint32_t generation = 0;
		int64_t team = 0;
		double life = 3.5;
		double speed = 0.0;
		double turn = 5.5;
		double padding = 28.0;
		double damage = 0.0;
		double radius = 52.0;
		double age = 0.0;
		double rotation = 0.0;
		int64_t damage_type = 0;
		bool live = false;
	};
	// 固定容量、直接映射的数值读缓存；碰撞只造成缓存miss，不截断弹体或目标。
	struct TargetRead {
		uint64_t id = 0;
		uint64_t epoch = 0;
		godot::Vector2 position;
		double radius = 24.0;
		bool alive = false;
		bool radius_valid = false;
	};
	std::array<TargetRead, 512> _target_reads{};
	uint64_t _target_epoch = 1;
	uint64_t _target_hits = 0, _target_misses = 0;
	bool _target_cache_enabled = false;
	void invalidate_target_reads();
	TargetRead *target_read(uint64_t id);
	std::vector<Slot> _slots;
	std::vector<uint32_t> _active;
	std::vector<uint32_t> _idle;
	uint64_t _proxy_id = 0;
	godot::RID _excluded;
	godot::Ref<godot::CircleShape2D> _shape;
	godot::Ref<godot::MultiMesh> _meshes[3];
	godot::PackedFloat32Array _buffers[3];
	uint32_t _next_generation = 1;
	bool _stepping = false;
	bool _cancel = false;
	bool _ccd_configured = false;
	bool _ccd_enabled = false;
	bool _ccd_connected = false;
	MissileCircleWorld _ccd_world;
	uint64_t _motion_native = 0, _motion_engine = 0;
	void ccd_node_added(godot::Node *node);
	void ccd_node_removed(godot::Node *node);
	void disconnect_ccd();
	static bool stop_if_inactive(uint64_t self);
	void advance(double delta, bool physics_tick);
	void retire(uint32_t index);
	godot::Dictionary state(const Slot &slot, uint32_t index) const;

protected:
	static void _bind_methods();

public:
	~MissileSimulation() override;
	int64_t spawn(const godot::Dictionary &parameters);
	godot::Dictionary get_state(int64_t handle) const;
	godot::Array get_states() const;
	int64_t get_live_count() const;
	int64_t get_capacity() const;
	void configure_draw(const godot::Array &meshes);
	void step(double delta);
	void clear();
	godot::Dictionary get_motion_stats(bool reset);
	void _exit_tree() override;
	void _physics_process(double delta) override;
	void _process(double delta) override;
};
