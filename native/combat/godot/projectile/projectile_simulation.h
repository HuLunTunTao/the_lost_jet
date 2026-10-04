#pragma once
#include "core/projectile_state.h"
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/transform2d.hpp>

class ProjectileSimulation : public godot::RefCounted {
	GDCLASS(ProjectileSimulation, godot::RefCounted)
	combat::ProjectileStorage _storage;
	godot::PackedFloat32Array _draw_buffer;
	std::vector<int64_t> _candidate_ids;
	std::vector<uint64_t> _candidates;
	bool _ticking = false;
	bool _tick_rejected = false;
	bool _clear_requested = false;
	bool _cancel_requested = false;
	godot::String _error;
	int64_t _retired = 0;

protected:
	static void _bind_methods();

public:
	// 参数包仅用于低频发射；运行中目标只存 ObjectID，绝不拥有 Node。
	bool spawn(const godot::Dictionary &parameters);
	// 同步主线程调用。命中即时回调，返回前无活动容器 view 或场景指针借用。
	bool tick(double delta, const godot::Variant &roster, const godot::Array &buildings, const godot::Variant &space,
			  const godot::Variant &bridge);
	void clear();
	int64_t count() const;
	int64_t idle_count() const;
	int64_t retired_count() const;
	godot::Vector2 position(int64_t index) const;
	godot::Dictionary inspect(int64_t index) const;
	bool set_lifetime(int64_t index, double life);
	godot::String get_last_error() const;
	godot::Dictionary build_draw(const godot::Transform2D &xf, int64_t capacity, godot::Vector2 offset);
};
