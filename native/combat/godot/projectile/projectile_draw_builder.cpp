#include "godot/projectile/projectile_draw_builder.h"

#include "core/projectile_draw.h"
#include <godot_cpp/core/class_db.hpp>

#include <algorithm>
#include <cmath>
#include <iterator>
#include <limits>

void ProjectileDrawBuilder::_bind_methods() {
	godot::ClassDB::bind_method(godot::D_METHOD("build", "positions", "velocities", "colors", "count", "world_to_local",
												"capacity", "sprite_offset"),
								&ProjectileDrawBuilder::build);
}

godot::Dictionary ProjectileDrawBuilder::build(const godot::PackedVector2Array &positions,
											   const godot::PackedVector2Array &velocities,
											   const godot::PackedColorArray &colors, int64_t count,
											   const godot::Transform2D &xf, int64_t capacity,
											   godot::Vector2 sprite_offset) {
	godot::Dictionary result;
	result["ok"] = false;
	result["status"] = "invalid_input";
	// resize 及字节数均先验证；不因显示容量截断模拟，也不接受越界 count。
	if (count < 0 || capacity < 0 || count > capacity || count > positions.size() || count > velocities.size() ||
		count > colors.size() || capacity > std::numeric_limits<int64_t>::max() / 48 || !xf.is_finite() ||
		!sprite_offset.is_finite()) {
		result["error"] = "invalid draw input";
		return result;
	}
	if (_buffer.size() != capacity * 12 && _buffer.resize(capacity * 12) != godot::OK) {
		result["status"] = "output_failure";
		result["error"] = "draw buffer allocation failed";
		return result;
	}
	float *output = _buffer.ptrw();
	const auto *pos = positions.ptr();
	const auto *vel = velocities.ptr();
	const auto *col = colors.ptr();
	const combat::DrawTransform transform{{xf[0].x, xf[0].y}, {xf[1].x, xf[1].y}, {xf[2].x, xf[2].y}};
	const combat::Vec2 offset{sprite_offset.x, sprite_offset.y};
	combat::Vec2 minimum{std::numeric_limits<float>::infinity(), std::numeric_limits<float>::infinity()};
	combat::Vec2 maximum{-minimum.x, -minimum.y};
	for (int64_t i = 0; i < count; ++i) {
		if (!pos[i].is_finite() || !vel[i].is_finite() || !std::isfinite(col[i].r) || !std::isfinite(col[i].g) ||
			!std::isfinite(col[i].b) || !std::isfinite(col[i].a)) {
			result["error"] = "non-finite draw input";
			return result;
		}
		const float rgba[]{col[i].r, col[i].g, col[i].b, col[i].a};
		const auto instance =
			combat::build_instance({pos[i].x, pos[i].y}, {vel[i].x, vel[i].y}, rgba, transform, offset);
		if (!std::all_of(std::begin(instance.values), std::end(instance.values),
						 [](float value) { return std::isfinite(value); })) {
			result["status"] = "output_failure";
			result["error"] = "draw transform overflow";
			return result;
		}
		std::copy_n(instance.values, 12, output + i * 12);
		minimum.x = std::min(minimum.x, instance.origin.x);
		minimum.y = std::min(minimum.y, instance.origin.y);
		maximum.x = std::max(maximum.x, instance.origin.x);
		maximum.y = std::max(maximum.y, instance.origin.y);
	}
	result["ok"] = true;
	result["status"] = "ok";
	result["buffer"] = _buffer;
	result["written"] = count;
	result["min"] = count ? godot::Vector2(minimum.x, minimum.y) : godot::Vector2();
	result["max"] = count ? godot::Vector2(maximum.x, maximum.y) : godot::Vector2();
	return result;
}
