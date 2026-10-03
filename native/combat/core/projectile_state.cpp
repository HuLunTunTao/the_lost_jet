#include "projectile_state.h"
#include <algorithm>
#include <limits>

namespace combat {
bool ProjectileStorage::append(const ProjectileState &state) {
	if (_items.size() == _items.max_size()) {
		return false;
	}
	if (_items.size() == _items.capacity()) {
		const auto cap = _items.capacity();
		const auto next = cap == 0 ? std::min(std::size_t(64), _items.max_size())
								   : (cap > _items.max_size() / 2 ? _items.max_size() : cap * 2);
		_items.reserve(next);
	}
	_items.push_back(state);
	return true;
}
void ProjectileStorage::retire(std::size_t index) {
	if (index < _items.size()) {
		_items[index] = _items.back();
		_items.pop_back();
	}
}
void ProjectileStorage::clear() {
	std::vector<ProjectileState>().swap(_items);
}
std::size_t ProjectileStorage::size() const {
	return _items.size();
}
std::size_t ProjectileStorage::capacity() const {
	return _items.capacity();
}
ProjectileState &ProjectileStorage::at(std::size_t index) {
	return _items[index];
}
const ProjectileState &ProjectileStorage::at(std::size_t index) const {
	return _items[index];
}
} // namespace combat
