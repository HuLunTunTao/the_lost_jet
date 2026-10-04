#pragma once
#include <cstdint>

namespace combat {

enum class CircleSweepStatus : uint8_t { MISS, HIT, OVERLAP, INVALID };
struct CircleSweepResult {
	CircleSweepStatus status = CircleSweepStatus::MISS;
	double fraction = 1.0;
};

// 扫掠点对膨胀圆；radius已包含弹半径/接触余量。OVERLAP由宿主原运动检测恢复。
CircleSweepResult circle_sweep(double ax, double ay, double bx, double by, double cx, double cy, double radius);

} // namespace combat
