#pragma once

#include "math_types.h"

#include <cstdint>
#include <unordered_map>
#include <vector>

namespace combat {

struct CandidateCell {
	int32_t x = 0;
	int32_t y = 0;
	bool operator==(const CandidateCell &other) const {
		return x == other.x && y == other.y;
	}
};

struct CandidateCellHash {
	std::size_t operator()(CandidateCell cell) const;
};

enum class CandidateOperation : uint8_t { REMOVE = 0, APPEND = 1 };

struct CandidateUpdate {
	CandidateOperation operation = CandidateOperation::REMOVE;
	CandidateCell cell;
	int64_t id = 0;
};

enum class CandidateQueryStatus : uint8_t { OK, INVALID_INPUT, UNSUPPORTED_RANGE };

// 空间索引：只存 ObjectID 的整数值，不存 Node 指针。桶内顺序由调用者提供，查询不遍历哈希表。
class CombatCandidateIndex {
	std::unordered_map<CandidateCell, std::vector<int64_t>, CandidateCellHash> _buckets;
	std::unordered_map<int64_t, CandidateCell> _locations;

public:
	// 原查询的格子边长；上层协议需固定并明确验证，不能悄悄用更紧的距离筛选。
	static constexpr double CELL_SIZE = 256.0;
	static constexpr int32_t MAX_CELL_RADIUS = 64;
	void clear();
	bool append(CandidateCell cell, int64_t id);
	// 先校验整个批次，再按原修改顺序提交；非法操作不会留下半更新索引。
	bool apply_updates(const std::vector<CandidateUpdate> &updates);
	// 按 dy、dx、桶内顺序返回整桶候选；无阵营/生命/精确距离过滤。超出协议范围明确失败。
	CandidateQueryStatus query_status(Vec2 from, double radius, std::vector<int64_t> &out) const;
	bool query(Vec2 from, double radius, std::vector<int64_t> &out) const {
		return query_status(from, radius, out) == CandidateQueryStatus::OK;
	}
};

} // namespace combat
