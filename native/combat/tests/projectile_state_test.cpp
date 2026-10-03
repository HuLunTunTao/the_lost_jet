#include "core/projectile_state.h"
#include <cstdio>
#include <cstring>

int main(int argc, char **argv) {
	if (argc > 1 && std::strcmp(argv[1], "--force-fail") == 0) {
		std::puts("projectile_state_test: FAIL");
		return 1;
	}
	combat::ProjectileStorage storage;
	for (int i = 0; i < 4097; ++i) {
		combat::ProjectileState p;
		p.damage = i;
		if (!storage.append(p)) {
			return 1;
		}
	}
	storage.retire(0);
	if (storage.size() != 4096 || storage.at(0).damage != 4096 || storage.at(1).damage != 1) {
		return 1;
	}
	while (storage.size()) {
		storage.retire(storage.size() - 1);
	}
	if (storage.capacity() < 4097) {
		return 1;
	}
	storage.clear();
	if (storage.size() || storage.capacity()) {
		return 1;
	}
	std::puts("projectile_state_test: OK");
	return 0;
}
