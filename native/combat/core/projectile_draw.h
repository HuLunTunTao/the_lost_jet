#pragma once

#include "math_types.h"

namespace combat {

struct DrawTransform {
	Vec2 x;
	Vec2 y;
	Vec2 origin;
};

struct DrawInstance {
	float values[12] = {};
	Vec2 origin;
};

// 按现有脚本的运算顺序构建单个实例；在 C++ 批循环内部调用。
DrawInstance build_instance(Vec2 position, Vec2 velocity, const float *color, const DrawTransform &world_to_local,
							Vec2 sprite_offset);

} // namespace combat
