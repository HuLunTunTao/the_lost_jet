#include "core/combat_candidate_index.h"

#include <cmath>
#include <cstdlib>
#include <iostream>
#include <limits>

static void check(bool condition) {
	if (!condition) {
		std::cerr << "combat_candidate_index_test: FAIL\n";
		std::exit(1);
	}
}

int main(int argc, char **) {
	if (argc > 1)
		check(false);
	combat::CombatCandidateIndex index;
	index.append({0, 0}, 20);
	index.append({0, 0}, 10);
	index.append({-1, 0}, 30);
	index.append({0, -1}, 40);
	std::vector<int64_t> out;
	check(index.query({0, 0}, 0, out));
	check((out == std::vector<int64_t>{20, 10}));
	check(index.query({0, 0}, 1, out));
	check((out == std::vector<int64_t>{40, 30, 20, 10}));
	check(index.query({-1, 0}, 1, out));
	check((out == std::vector<int64_t>{40, 30, 20, 10}));
	check(!index.query({0, 0}, -1, out) && out.empty());
	check(!index.query({0, 0}, 16385, out) && out.empty());
	check(!index.query({std::numeric_limits<float>::infinity(), 0}, 1, out));
	check(!index.query({0, 0}, std::numeric_limits<double>::quiet_NaN(), out));
	check(!index.query({std::numeric_limits<float>::max(), 0}, 1, out));
	using Op = combat::CandidateOperation;
	check(index.apply_updates({{Op::REMOVE, {0, 0}, 20}, {Op::APPEND, {0, 0}, 20}}));
	check(index.query({0, 0}, 0, out));
	check((out == std::vector<int64_t>{10, 20}));
	// 后半批非法也不能先提交前半批；错误格子、重复插入与重复删除均拒绝。
	check(!index.apply_updates({{Op::REMOVE, {0, 0}, 10}, {Op::APPEND, {0, 0}, 20}}));
	check(!index.apply_updates({{Op::REMOVE, {1, 0}, 10}}));
	check(!index.apply_updates({{Op::REMOVE, {0, 0}, 10}, {Op::REMOVE, {0, 0}, 10}}));
	// 越界枚举值模拟不可信输入；CandidateOperation 是 scoped enum，落到其底层类型范围内是良定义的，本例验证该值被拒绝。
	// NOLINTNEXTLINE(clang-analyzer-optin.core.EnumCastOutOfRange)
	check(!index.apply_updates({{static_cast<Op>(2), {0, 0}, 10}}));
	check(!index.apply_updates({{Op::APPEND, {0, 0}, 0}}));
	check(index.query({0, 0}, 0, out));
	check((out == std::vector<int64_t>{10, 20}));
	check(index.apply_updates(
		{{Op::REMOVE, {0, 0}, 10}, {Op::APPEND, {1, 0}, 10}, {Op::REMOVE, {0, 0}, 20}, {Op::APPEND, {1, 0}, 20}}));
	check(index.query({1, 1}, 0, out) && out.empty());
	check(index.query({257, 1}, 0, out));
	check((out == std::vector<int64_t>{10, 20}));
	// 公开入口不能制造跨桶幽灵；拒绝后桶顺序和位置均保留。
	check(!index.append({1, 0}, 10));
	check(!index.append({0, 0}, 10));
	check(!index.append({0, 0}, 0));
	check(index.query({257, 1}, 0, out) && (out == std::vector<int64_t>{10, 20}));
	check(index.apply_updates({{Op::APPEND, {2, 0}, 50}, {Op::REMOVE, {2, 0}, 50}}));
	check(!index.apply_updates(
		{{Op::REMOVE, {1, 0}, 10}, {Op::APPEND, {2, 0}, 10}, {Op::REMOVE, {2, 0}, 10}, {Op::REMOVE, {2, 0}, 10}}));
	check(index.query({257, 1}, 0, out) && (out == std::vector<int64_t>{10, 20}));
	using Status = combat::CandidateQueryStatus;
	check(index.query_status({0, 0}, 64 * 256, out) == Status::OK);
	check(index.query_status({0, 0}, std::nextafter(64 * 256.0, 0.0), out) == Status::OK);
	check(index.query_status({0, 0}, std::nextafter(64 * 256.0, INFINITY), out) == Status::UNSUPPORTED_RANGE);
	check(index.query_status({0, 0}, NAN, out) == Status::INVALID_INPUT && out.empty());
	index.clear();
	for (int64_t id = 1; id <= 32768; ++id) {
		index.append({0, 0}, id);
	}
	check(index.query({1, 1}, 88, out) && out.size() == 32768);
	check(out.front() == 1 && out.back() == 32768);
	index.clear();
	check(index.query({1, 1}, 88, out) && out.empty());
	std::cout << "combat_candidate_index_test: OK\n";
}
