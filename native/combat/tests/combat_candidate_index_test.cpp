#include "core/combat_candidate_index.h"

#include <cassert>
#include <iostream>
#include <limits>

int main() {
	combat::CombatCandidateIndex index;
	index.append({0, 0}, 20);
	index.append({0, 0}, 10);
	index.append({-1, 0}, 30);
	index.append({0, -1}, 40);
	std::vector<int64_t> out;
	assert(index.query({0, 0}, 0, out));
	assert((out == std::vector<int64_t>{20, 10}));
	assert(index.query({0, 0}, 1, out));
	assert((out == std::vector<int64_t>{40, 30, 20, 10}));
	assert(index.query({-1, 0}, 1, out));
	assert((out == std::vector<int64_t>{40, 30, 20, 10}));
	assert(!index.query({0, 0}, -1, out) && out.empty());
	assert(!index.query({0, 0}, 16385, out) && out.empty());
	assert(!index.query({std::numeric_limits<float>::infinity(), 0}, 1, out));
	assert(!index.query({0, 0}, std::numeric_limits<double>::quiet_NaN(), out));
	assert(!index.query({std::numeric_limits<float>::max(), 0}, 1, out));
	using Op = combat::CandidateOperation;
	assert(index.apply_updates({{Op::REMOVE, {0, 0}, 20}, {Op::APPEND, {0, 0}, 20}}));
	assert(index.query({0, 0}, 0, out));
	assert((out == std::vector<int64_t>{10, 20}));
	// 后半批非法也不能先提交前半批；错误格子、重复插入与重复删除均拒绝。
	assert(!index.apply_updates({{Op::REMOVE, {0, 0}, 10}, {Op::APPEND, {0, 0}, 20}}));
	assert(!index.apply_updates({{Op::REMOVE, {1, 0}, 10}}));
	assert(!index.apply_updates({{Op::REMOVE, {0, 0}, 10}, {Op::REMOVE, {0, 0}, 10}}));
	assert(!index.apply_updates({{static_cast<Op>(2), {0, 0}, 10}}));
	assert(!index.apply_updates({{Op::APPEND, {0, 0}, 0}}));
	assert(index.query({0, 0}, 0, out));
	assert((out == std::vector<int64_t>{10, 20}));
	assert(index.apply_updates(
		{{Op::REMOVE, {0, 0}, 10}, {Op::APPEND, {1, 0}, 10}, {Op::REMOVE, {0, 0}, 20}, {Op::APPEND, {1, 0}, 20}}));
	assert(index.query({1, 1}, 0, out) && out.empty());
	assert(index.query({257, 1}, 0, out));
	assert((out == std::vector<int64_t>{10, 20}));
	index.clear();
	for (int64_t id = 1; id <= 32768; ++id) {
		index.append({0, 0}, id);
	}
	assert(index.query({1, 1}, 88, out) && out.size() == 32768);
	assert(out.front() == 1 && out.back() == 32768);
	index.clear();
	assert(index.query({1, 1}, 88, out) && out.empty());
	std::cout << "combat_candidate_index_test: OK\n";
}
