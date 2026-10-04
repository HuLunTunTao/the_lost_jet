#pragma once

#include "../core/combat_candidate_index.h"
#include <godot_cpp/classes/node2d.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <unordered_map>
#include <vector>

// 从场景树物理体派生的只读快照，不是第二份战斗名册。仅显式可信Node物理世界可启用。
class MissileCircleWorld {
	struct Shape {
		godot::Vector2 minimum;
		godot::Vector2 maximum;
		godot::Vector2 center;
		double radius = 0.0;
		bool circle = false;
	};
	struct Body {
		uint64_t id = 0;
		std::vector<Shape> shapes;
	};
	std::vector<uint64_t> _registry;
	std::vector<Body> _bodies;
	std::unordered_map<uint64_t, std::size_t> _lookup;
	combat::CombatCandidateIndex _index;
	std::vector<int64_t> _candidates;
	uint64_t _frame = UINT64_MAX;
	double _extent = 0.0;
	bool _dirty = true;
	bool _complete = false;
	uint64_t _native = 0, _fallback = 0, _overlap = 0, _complex = 0, _snapshots = 0, _candidate_count = 0;
	void rebuild(godot::Node2D *host);

public:
	void initialize(godot::Node *root);
	void added(godot::Node *node);
	void removed(godot::Node *node);
	void invalidate();
	bool trace(godot::Node2D *host, uint64_t frame, godot::Vector2 from, godot::Vector2 travel, uint64_t owner,
			   double &fraction, uint64_t &collider);
	godot::Dictionary stats(bool reset);
};
