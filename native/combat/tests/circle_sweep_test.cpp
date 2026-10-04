#include "../core/circle_sweep.h"
#include <cmath>
#include <cstdio>
#include <cstring>

int main(int argc, char **argv) {
	if (argc > 1 && std::strcmp(argv[1], "--force-fail") == 0) {
		std::puts("circle_sweep_test: FAIL");
		return 1;
	}
	using combat::CircleSweepStatus;
	const auto forward = combat::circle_sweep(0, 0, 1000, 0, 500, 0, 52);
	if (forward.status != CircleSweepStatus::HIT || std::abs(forward.fraction - 0.448) > 1e-12) {
		return 1;
	}
	if (combat::circle_sweep(0, 0, 1000, 0, 500, 53, 52).status != CircleSweepStatus::MISS ||
		combat::circle_sweep(0, 0, -1000, 0, 500, 0, 52).status != CircleSweepStatus::MISS ||
		combat::circle_sweep(0, 0, 0, 0, 500, 0, 52).status != CircleSweepStatus::MISS ||
		combat::circle_sweep(500, 0, 1000, 0, 500, 0, 52).status != CircleSweepStatus::OVERLAP ||
		combat::circle_sweep(NAN, 0, 1000, 0, 500, 0, 52).status != CircleSweepStatus::INVALID) {
		return 1;
	}
	const auto tangent = combat::circle_sweep(0, 0, 1000, 0, 500, 52, 52);
	if (tangent.status != CircleSweepStatus::HIT || tangent.fraction != 0.5) {
		return 1;
	}
	for (int i = 1; i <= 10000; ++i) {
		const double center = double(i) * 37.0, radius = 0.01 + double(i % 100);
		const auto hit = combat::circle_sweep(0, 0, center * 2, 0, center, 0, radius);
		if (hit.status != CircleSweepStatus::HIT || std::abs(hit.fraction * center * 2 - (center - radius)) > 1e-6) {
			return 1;
		}
	}
	std::puts("circle_sweep_test: OK");
	return 0;
}
