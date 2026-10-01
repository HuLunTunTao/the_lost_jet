#include "projectile_draw.h"

#include <cmath>

namespace combat {

DrawInstance build_instance(Vec2 position, Vec2 velocity, const float *color, const DrawTransform &xf, Vec2 offset) {
	const float length_sq = velocity.x * velocity.x + velocity.y * velocity.y;
	const float angle = static_cast<double>(length_sq) > 0.0001 ? std::atan2(velocity.y, velocity.x) : 0.0f;
	const float cosine = std::cos(angle);
	const float sine = std::sin(angle);
	const Vec2 basis{xf.x.x * cosine + xf.y.x * sine, xf.x.y * cosine + xf.y.y * sine};
	const Vec2 rotated_offset{offset.x * cosine - offset.y * sine, offset.x * sine + offset.y * cosine};
	const Vec2 shifted{position.x + rotated_offset.x, position.y + rotated_offset.y};
	const Vec2 origin{xf.x.x * shifted.x + xf.y.x * shifted.y + xf.origin.x,
					  xf.x.y * shifted.x + xf.y.y * shifted.y + xf.origin.y};
	DrawInstance result;
	result.origin = origin;
	result.values[0] = basis.x;
	result.values[1] = -basis.y;
	result.values[3] = origin.x;
	result.values[4] = basis.y;
	result.values[5] = basis.x;
	result.values[7] = origin.y;
	for (std::size_t i = 0; i < 4; ++i) {
		result.values[8 + i] = color[i];
	}
	return result;
}

} // namespace combat
