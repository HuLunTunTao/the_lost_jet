#include "combat_candidate_query.h"

#include <godot_cpp/core/class_db.hpp>

#include <algorithm>
#include <unordered_set>
#include <utility>

void CombatCandidateQuery::_bind_methods() {
	godot::ClassDB::bind_method(godot::D_METHOD("get_last_error"), &CombatCandidateQuery::get_last_error);
	godot::ClassDB::bind_method(godot::D_METHOD("replace_snapshot", "ids", "cells"),
								&CombatCandidateQuery::replace_snapshot);
	godot::ClassDB::bind_method(godot::D_METHOD("query", "from", "radius"), &CombatCandidateQuery::query);
	godot::ClassDB::bind_method(godot::D_METHOD("apply_updates", "ids", "cells", "operations"),
								&CombatCandidateQuery::apply_updates);
}

bool CombatCandidateQuery::apply_updates(const godot::PackedInt64Array &ids, const godot::PackedInt32Array &cells,
										 const godot::PackedInt32Array &operations) {
	_last_error = _ready ? ErrorCode::INVALID_INPUT : ErrorCode::NOT_READY;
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
	if (!_index.apply_updates(_updates)) {
		_last_error = ErrorCode::INDEX_ERROR;
		return false;
	}
	_last_error = ErrorCode::OK;
	return true;
}

bool CombatCandidateQuery::replace_snapshot(const godot::PackedInt64Array &ids, const godot::PackedInt32Array &cells) {
	_last_error = ErrorCode::INVALID_INPUT;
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
		if (!next.append({cell[i * 2], cell[i * 2 + 1]}, id[i]))
			return false;
	}
	_index = std::move(next);
	_ready = true;
	_last_error = ErrorCode::OK;
	return true;
}

godot::Dictionary CombatCandidateQuery::query(godot::Vector2 from, double radius) {
	godot::Dictionary result;
	result["ok"] = false;
	result["status"] = "not_ready";
	if (!_ready) {
		result["error"] = "candidate index not ready";
		return result;
	}
	const auto status = _index.query_status({from.x, from.y}, radius, _scratch);
	if (status != combat::CandidateQueryStatus::OK) {
		result["status"] =
			status == combat::CandidateQueryStatus::INVALID_INPUT ? "invalid_input" : "unsupported_range";
		result["error"] = "invalid or unsupported candidate query";
		return result;
	}
	if (_output.resize(static_cast<int64_t>(_scratch.size())) != godot::OK) {
		result["status"] = "output_failure";
		result["error"] = "candidate output allocation failed";
		return result;
	}
	// 指针仅在本次写入中借用；引擎容器以 COW 保持前一次返回结果不变。
	if (!_scratch.empty()) {
		std::copy(_scratch.begin(), _scratch.end(), _output.ptrw());
	}
	result["ok"] = true;
	result["status"] = "ok";
	result["ids"] = _output;
	return result;
}

godot::String CombatCandidateQuery::get_last_error() const {
	switch (_last_error) {
	case ErrorCode::INVALID_INPUT:
		return "invalid_input";
	case ErrorCode::NOT_READY:
		return "not_ready";
	case ErrorCode::INDEX_ERROR:
		return "index_error";
	default:
		return godot::String();
	}
}
