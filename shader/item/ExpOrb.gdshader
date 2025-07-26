shader_type canvas_item;

uniform float time;
uniform float saturation = 0.4;
uniform vec2 center = vec2(0.5, 0.5);

uniform float r_color = 0.16;
uniform float r_color_fade = 0.22;
uniform float r_gray_start = 0.22;
uniform float r_gray_ring = 0.4;

vec3 hsv2rgb(vec3 c) {
	vec4 K = vec4(1.0, 2.0/3.0, 1.0/3.0, 3.0);
	vec3 p = abs(fract(c.xxx + K.xyz) * 6.0 - K.www);
	return c.z * mix(vec3(1.0), clamp(p - 1.0, 0.0, 1.0), c.y);
}

void fragment() {
	vec2 uv = UV;
	float dist = distance(uv, center);

	// 计算最大半径，确保不会越界
	float max_radius = min(min(center.x, 1.0 - center.x), min(center.y, 1.0 - center.y));
	float r_gray_ring_clamped = min(r_gray_ring, max_radius);

	float hue = mod(time, 1.0);
	vec3 rainbow = hsv2rgb(vec3(hue, saturation, 1.0));
	vec3 gray = vec3(0.5);

	vec3 final_color = vec3(0.0);
	float alpha = 0.0;

	if (dist <= r_color) {
		final_color = rainbow;
		alpha = 1.0;
	}
	else if (dist <= r_color_fade) {
		float t = (dist - r_color) / (r_color_fade - r_color);
		final_color = rainbow;
		alpha = mix(1.0, 0.0, t);
	}
	else if (dist <= r_gray_start) {
		float t = (dist - r_color_fade) / (r_gray_start - r_color_fade);
		final_color = mix(rainbow, gray, t);
		alpha = 0.5;
	}
	else if (dist <= r_gray_ring_clamped) {
		float t = (dist - r_gray_start) / (r_gray_ring_clamped - r_gray_start);
		final_color = gray;
		alpha = mix(0.5, 0.0, t);
	}
	else {
		discard;
	}

	COLOR = vec4(final_color, alpha);
}
