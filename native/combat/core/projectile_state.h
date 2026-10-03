#pragma once

#include "math_types.h"
#include <cstdint>
#include <vector>

namespace combat {
// 单一权威弹状态。life 的 float 写回与旧 PackedFloat32Array 一致；回调期间只能保存值副本。
struct ProjectileState {
	Vec2 position;
	Vec2 velocity;
	float color[4] = {1, 1, 1, 1};
	float life = 5.0f;
	int32_t team = 0;
	int32_t damage = 0;
	int32_t damage_type = 0;
	uint64_t owner = 0;
	uint64_t host = 0;
};

class ProjectileStorage {
	std::vector<ProjectileState> _items;

public:
	bool append(const ProjectileState &state);
	void retire(std::size_t index);
	void clear();
	std::size_t size() const;
	std::size_t capacity() const;
	ProjectileState &at(std::size_t index);
	const ProjectileState &at(std::size_t index) const;
};
} // namespace combat
