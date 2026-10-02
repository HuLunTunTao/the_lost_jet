#include "combat_candidate_query.h"

#include <godot_cpp/core/class_db.hpp>

#include <algorithm>
#include <unordered_set>
#include <utility>

void CombatCandidateQuery::_bind_methods() {
	godot::ClassDB::bind_method(godot::D_METHOD("replace_snapshot", "ids", "cells"),
								&CombatCandidateQuery::replace_snapshot);
	godot::ClassDB::bind_method(godot::D_METHOD("query", "from", "radius"), &CombatCandidateQuery::query);
	godot::ClassDB::bind_method(godot::D_METHOD("apply_updates", "ids", "cells", "operations"),
								&CombatCandidateQuery::apply_updates);
}

bool CombatCandidateQuery::apply_updates(const godot::PackedInt64Array &ids, const godot::PackedInt32Array &cells,
										 const godot::PackedInt32Array &operations) {
	if (!_ready || cells.size() % 2 != 0 || ids.size() != cells.size() / 2 || operations.size() != ids.size()) {
		return false;
	}
	_updates.clear();
	_updates.reserve(static_cast<std::size_t>(ids.size()));
	for (int64_t i = 0; i < ids.size(); ++i) {
		if (operations[i] != 0 && operations[i] != 1) {
			return false;
		}
		_updates.push_back(
			{static_cast<combat::CandidateOperation>(operations[i]), {cells[i * 2], cells[i * 2 + 1]}, ids[i]});
	}
	return _index.apply_updates(_updates);
}

bool CombatCandidateQuery::replace_snapshot(const godot::PackedInt64Array &ids, const godot::PackedInt32Array &cells) {
	if (cells.size() % 2 != 0 || ids.size() != cells.size() / 2) {
		return false;
	}
	std::unordered_set<int64_t> seen;
	for (int64_t i = 0; i < ids.size(); ++i) {
		if (ids[i] == 0 || !seen.insert(ids[i]).second) {
			return false;
		}
	}
	combat::CombatCandidateIndex next;
	const auto *id = ids.ptr();
	const auto *cell = cells.ptr();
	for (int64_t i = 0; i < ids.size(); ++i) {
		next.append({cell[i * 2], cell[i * 2 + 1]}, id[i]);
	}
	_index = std::move(next);
	_ready = true;
	return true;
}

godot::Dictionary CombatCandidateQuery::query(godot::Vector2 from, double radius) {
	godot::Dictionary result;
	result["ok"] = false;
	if (!_ready || !_index.query({from.x, from.y}, radius, _scratch)) {
		result["error"] = "invalid or unsupported candidate query";
		return result;
	}
	if (_output.resize(static_cast<int64_t>(_scratch.size())) != godot::OK) {
		result["error"] = "candidate output allocation failed";
		return result;
	}
	// 指针仅在本次写入中借用；引擎容器以 COW 保持前一次返回结果不变。
	if (!_scratch.empty()) {
		std::copy(_scratch.begin(), _scratch.end(), _output.ptrw());
	}
	result["ok"] = true;
	result["ids"] = _output;
	return result;
}
