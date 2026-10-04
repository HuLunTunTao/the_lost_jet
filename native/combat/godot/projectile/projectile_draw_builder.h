#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_color_array.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>
#include <godot_cpp/variant/transform2d.hpp>

class ProjectileDrawBuilder : public godot::RefCounted {
	GDCLASS(ProjectileDrawBuilder, godot::RefCounted)

	godot::PackedFloat32Array _buffer;

protected:
	static void _bind_methods();

public:
	// 输入为世界坐标，输出为弹池局部坐标；借用数组仅在本次调用期间有效。
	godot::Dictionary build(const godot::PackedVector2Array &positions, const godot::PackedVector2Array &velocities,
							const godot::PackedColorArray &colors, int64_t count,
							const godot::Transform2D &world_to_local, int64_t capacity, godot::Vector2 sprite_offset);
};
