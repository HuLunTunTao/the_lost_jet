#include "combat_candidate_index.h"

#include <algorithm>
#include <cmath>
#include <limits>

namespace combat {

std::size_t CandidateCellHash::operator()(CandidateCell cell) const {
	const auto key = (static_cast<uint64_t>(static_cast<uint32_t>(cell.x)) << 32) | static_cast<uint32_t>(cell.y);
	return std::hash<uint64_t>{}(key);
}

void CombatCandidateIndex::clear() {
	_buckets.clear();
	_locations.clear();
}

void CombatCandidateIndex::append(CandidateCell cell, int64_t id) {
	_buckets[cell].push_back(id);
	_locations[id] = cell;
}

bool CombatCandidateIndex::apply_updates(const std::vector<CandidateUpdate> &updates) {
	// 只模拟本批涉及的 ID，不复制整张索引；不存在用 present=false 表示。
	struct PendingLocation {
		bool present = false;
		CandidateCell cell;
	};
	std::unordered_map<int64_t, PendingLocation> pending;
	for (const auto &update : updates) {
		if (update.id == 0) {
			return false;
		}
		auto inserted = pending.emplace(update.id, PendingLocation{});
		auto &location = inserted.first->second;
		if (inserted.second) {
			const auto found = _locations.find(update.id);
			if (found != _locations.end()) {
				location = {true, found->second};
			}
		}
		if (update.operation == CandidateOperation::REMOVE) {
			if (!location.present || !(location.cell == update.cell)) {
				return false;
			}
			location.present = false;
		} else if (update.operation == CandidateOperation::APPEND) {
			if (location.present) {
				return false;
			}
			location = {true, update.cell};
		} else {
			return false;
		}
	}
	for (const auto &update : updates) {
		if (update.operation == CandidateOperation::APPEND) {
			append(update.cell, update.id);
		} else {
			auto found = _buckets.find(update.cell);
			auto &bucket = found->second;
			bucket.erase(std::find(bucket.begin(), bucket.end(), update.id));
			if (bucket.empty()) {
				_buckets.erase(found);
			}
			_locations.erase(update.id);
		}
	}
	return true;
}

bool CombatCandidateIndex::query(Vec2 from, double radius, std::vector<int64_t> &out) const {
	out.clear();
	if (!std::isfinite(from.x) || !std::isfinite(from.y) || !std::isfinite(radius) || radius < 0.0) {
		return false;
	}
	const double cell_radius = std::ceil(radius / CELL_SIZE);
	const double ox = std::floor(static_cast<double>(from.x) / CELL_SIZE);
	const double oy = std::floor(static_cast<double>(from.y) / CELL_SIZE);
	if (cell_radius > MAX_CELL_RADIUS || ox < std::numeric_limits<int32_t>::min() + cell_radius ||
		ox > std::numeric_limits<int32_t>::max() - cell_radius ||
		oy < std::numeric_limits<int32_t>::min() + cell_radius ||
		oy > std::numeric_limits<int32_t>::max() - cell_radius) {
		return false;
	}
	const int32_t r = static_cast<int32_t>(cell_radius);
	const CandidateCell origin{static_cast<int32_t>(ox), static_cast<int32_t>(oy)};
	const double r_sq = radius * radius;
	for (int32_t dy = -r; dy <= r; ++dy) {
		for (int32_t dx = -r; dx <= r; ++dx) {
			const CandidateCell cell{origin.x + dx, origin.y + dy};
			// Rect2 的角点仍按 float32 运算，轴距按原 GDScript 标量 double 运算。
			const float left = static_cast<float>(cell.x) * static_cast<float>(CELL_SIZE);
			const float top = static_cast<float>(cell.y) * static_cast<float>(CELL_SIZE);
			const float right = left + static_cast<float>(CELL_SIZE);
			const float bottom = top + static_cast<float>(CELL_SIZE);
			const double x = std::max({static_cast<double>(left) - from.x, 0.0, static_cast<double>(from.x) - right});
			const double y = std::max({static_cast<double>(top) - from.y, 0.0, static_cast<double>(from.y) - bottom});
			if (x * x + y * y > r_sq) {
				continue;
			}
			const auto found = _buckets.find(cell);
			if (found != _buckets.end()) {
				out.insert(out.end(), found->second.begin(), found->second.end());
			}
		}
	}
	return true;
}

} // namespace combat
