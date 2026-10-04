#include "circle_sweep.h"
#include <algorithm>
#include <cmath>

namespace combat {
CircleSweepResult circle_sweep(double ax, double ay, double bx, double by, double cx, double cy, double radius) {
	if (!std::isfinite(ax) || !std::isfinite(ay) || !std::isfinite(bx) || !std::isfinite(by) || !std::isfinite(cx) ||
		!std::isfinite(cy) || !std::isfinite(radius) || radius < 0.0 || radius > 1e6) {
		return {CircleSweepStatus::INVALID, 1.0};
	}
	const double dx = bx - ax, dy = by - ay, mx = ax - cx, my = ay - cy;
	const double c = mx * mx + my * my - radius * radius;
	const double length = dx * dx + dy * dy, dot = mx * dx + my * dy;
	if (!std::isfinite(c) || !std::isfinite(length) || !std::isfinite(dot)) {
		return {CircleSweepStatus::INVALID, 1.0};
	}
	if (c <= 0.0) {
		return {CircleSweepStatus::OVERLAP, 0.0};
	}
	if (length == 0.0 || dot >= 0.0) {
		return {};
	}
	const double cross = mx * dy - my * dx;
	// 等价几何判别式，避免长扫掠、小圆时dot²-length*c的大数相消。
	const double discriminant = radius * radius * length - cross * cross;
	if (!std::isfinite(discriminant)) {
		return {CircleSweepStatus::INVALID, 1.0};
	}
	if (discriminant < 0.0) {
		return {};
	}
	// 取进入根的等价形式，避免远距离小圆场景中相近大数相减。
	const double fraction = c / (-dot + std::sqrt(discriminant));
	return fraction <= 1.0 ? CircleSweepResult{CircleSweepStatus::HIT, std::clamp(fraction, 0.0, 1.0)}
						   : CircleSweepResult{};
}
} // namespace combat
