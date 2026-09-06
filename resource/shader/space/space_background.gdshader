shader_type canvas_item;

uniform vec4 bg_color: source_color;
uniform vec2 offset;
uniform float bigStarSlow = 2.0;
uniform float mediumStarSlow = 6.0;
uniform float smallStarSlow = 8.0;

uniform float smallStarAmount = 0.002;
uniform float mediumStarAmount = 0.01;
uniform float bigStarAmount = 0.02;

uniform float bake_scale = 1.0;

float rand(vec2 st) {
	return fract(sin(dot(st.xy, vec2(12.9898, 78.233))) * 43758.5453123);
}

float star_cross(vec2 norm_coord, vec2 center, float size, float t) {
	vec2 d = abs(norm_coord - center);
	float radial = 1.0 - distance(norm_coord, center) / (0.5 * size);
	radial = max(radial, 0.0);
	// 原式在 d.x/d.y→0 时会拉出整屏横竖亮线；加下限保持十字星形但不爆亮。
	float cross = t / max(d.y, 0.75) * t / max(d.x, 0.75);
	return radial * cross;
}

void fragment() {
	vec2 frag = FRAGCOORD.xy * bake_scale;
	// 用连续 offset 做视差；floor(offset) 会在相机平移时让网格整列/整行跳变。
	vec2 norm_coord_big = frag + offset / bigStarSlow;
	vec2 norm_coord_medium = frag + offset / mediumStarSlow;
	vec2 norm_coord_small = frag + offset / smallStarSlow;

	float color = 0.0;

	float size = 20.0;
	float prob = 1.0 - mediumStarAmount;
	vec2 pos = floor(norm_coord_medium / size);
	float star_value = rand(pos);

	if (star_value > prob) {
		vec2 center = size * pos + vec2(size, size) * 0.5;
		float t = 0.9 + 0.2 * sin(TIME * 8.0 + (star_value - prob) / (1.0 - prob) * 45.0);
		color = star_cross(norm_coord_medium, center, size, t);
	}

	size = 100.0;
	prob = 1.0 - bigStarAmount;
	pos = floor(norm_coord_big / size);
	star_value = rand(pos);

	if (star_value > prob) {
		vec2 center = size * pos + vec2(size, size) * 0.5;
		float t = 0.9 + 0.2 * sin(TIME * 8.0 + (star_value - prob) / (1.0 - prob) * 45.0);
		color = star_cross(norm_coord_big, center, size, t);
	}

	if (rand(norm_coord_small / 20.0) > 1.0 - smallStarAmount) {
		float r = rand(norm_coord_small);
		color = r * (0.85 * sin(TIME * (r * 5.0) + 720.0 * r) + 0.95);
	}
	COLOR = vec4(vec3(color), color) + bg_color;
}
