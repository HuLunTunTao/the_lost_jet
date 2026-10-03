#include "core/projectile_draw.h"

#include <cmath>
#include <cstdlib>
#include <iostream>
#include <vector>

static void check(bool condition) {
	if (!condition) {
		std::cerr << "projectile_draw_test: FAIL\n";
		std::exit(1);
	}
}

int main(int argc, char **) {
	if (argc > 1)
		check(false);
	const combat::DrawTransform identity{{1, 0}, {0, 1}, {0, 0}};
	const float color[]{0.2f, 0.4f, 0.6f, 0.8f};
	const auto stationary = combat::build_instance({100, 200}, {0, 0}, color, identity, {7, -0.5f});
	check(stationary.origin.x == 107 && stationary.origin.y == 199.5f);
	check(stationary.values[0] == 1 && stationary.values[5] == 1 && stationary.values[11] == 0.8f);
	const auto down = combat::build_instance({100, 200}, {0, 600}, color, identity, {7, -0.5f});
	check(std::abs(down.origin.x - 100.5f) < 0.00001f);
	check(std::abs(down.origin.y - 207.0f) < 0.00001f);
	// 扩容和循环边界通过 sanitizer 检查；核心无 Godot 宿主依赖。
	std::vector<combat::DrawInstance> instances;
	for (int i = 0; i < 32768; ++i) {
		// 该用例有意不 reserve，覆盖 push_back 的真实扩容路径，由 sanitizer 与边界检查验收。
		// NOLINTNEXTLINE(performance-inefficient-vector-operation)
		instances.push_back(
			combat::build_instance({static_cast<float>(i), -1000}, {600, 100}, color, identity, {7, -0.5f}));
	}
	check(instances.back().values[11] == 0.8f);
	std::cout << "projectile_draw_test: OK\n";
}
