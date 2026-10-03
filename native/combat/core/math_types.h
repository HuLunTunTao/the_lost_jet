#pragma once

namespace combat {

// 对应 Godot single precision 的二维存储；仅值数据，不持有引擎对象或借用。
struct Vec2 {
	float x = 0.0f;
	float y = 0.0f;
};

} // namespace combat
