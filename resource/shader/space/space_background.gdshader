shader_type canvas_item;

uniform vec4 bg_color: source_color;
uniform vec2 offset;
uniform float bigStarSlow = 2.0;
uniform float mediumStarSlow = 16.666667; // 视差 0.06
uniform float smallStarSlow = 40.0; // 视差 0.025

uniform float smallStarAmount = 0.002;
uniform float mediumStarAmount = 0.01;
uniform float bigStarAmount = 0.02;

uniform float bake_scale = 1.0;

// flytrap「2d Nebula Shader」云层改编，CC0 1.0，来源见 THIRDPARTY.md。
uniform sampler2D nebula_noise : repeat_enable, filter_linear, hint_default_black;
uniform vec4 nebula_tint : source_color = vec4(1.0);
uniform float nebula_strength : hint_range(0.0, 1.0) = 0.0;
uniform float nebula_scale : hint_range(0.5, 2.0) = 1.0;

vec4 nebula(vec2 frag) {
	// 星云位于中星与行星之间。共享无缝 fBm 纹理，错开方向和周期以隐藏平铺。
	vec2 p = (frag + offset * 0.10) / (3100.0 * nebula_scale);
	vec2 warp = vec2(texture(nebula_noise, p + 0.23).r, texture(nebula_noise, p.yx + 0.64).r);
	vec2 q = p + 0.16 * (warp - 0.5);
	float veil = texture(nebula_noise, q).r;
	float dust = texture(nebula_noise, mat2(vec2(1.6, 1.2), vec2(-1.2, 1.6)) * q + 0.37).r;
	float cloud = smoothstep(0.40, 0.79, veil * 0.72 + dust * 0.28);
	float ridge = smoothstep(0.55, 0.83, dust) * cloud;
	vec3 glow = mix(nebula_tint.rgb, vec3(1.0), 0.38 * ridge);
	// 用同一份密度计算发光和遮蔽，避免重复采样或让深色星云失去遮蔽效果。
	float density = nebula_strength * (0.58 * cloud + 0.42 * ridge);
	return vec4(glow * density, 0.4 * density);
}

// 对固定格子做整数混合，避免浮点正弦在远处产生重复条带。各层使用独立种子。
vec3 star_random(vec2 cell, uint seed) {
	uvec3 v = uvec3(uvec2(ivec2(cell)), seed);
	v = v * 1664525u + 1013904223u;
	v.x += v.y * v.z;
	v.y += v.z * v.x;
	v.z += v.x * v.y;
	v ^= v >> 16u;
	v.x += v.y * v.z;
	v.y += v.z * v.x;
	v.z += v.x * v.y;
	return vec3(v >> 8u) / 16777216.0;
}

float cross_layer(vec2 coord, float size, float amount, uint seed) {
	vec2 cell = floor(coord / size);
	vec3 sample_data = star_random(cell, seed);
	if (sample_data.z >= amount) {
		return 0.0;
	}
	vec2 local = coord - cell * size;
	vec2 center = size * (0.2 + 0.6 * sample_data.xy);
	vec2 d = abs(local - center);
	float radial = max(1.0 - length(d) / (0.5 * size), 0.0);
	// 偏心星芒在格子边缘前渐隐，避免移动时出现硬切口。
	vec2 edge = min(local, vec2(size) - local);
	radial *= smoothstep(0.0, size * 0.15, min(edge.x, edge.y));
	float t = 0.9 + 0.2 * sin(TIME * 8.0 + sample_data.z / amount * 45.0);
	// 平滑星芒中心，避免硬阈值使峰值在相邻像素之间跳变。
	vec2 profile = inversesqrt(d * d + 0.81);
	return radial * t * t * profile.x * profile.y;
}

// 三次 B 样条覆盖四个像素，保持总亮度和重心连续，减小缩放后峰值的跳动。
vec2 star_weight(vec2 d) {
	vec2 outer = max(vec2(2.0) - d, vec2(0.0));
	vec2 inner = 4.0 + d * d * (3.0 * d - 6.0);
	return mix(inner, outer * outer * outer, step(vec2(1.0), d)) / 6.0;
}

float small_layer(vec2 coord) {
	const float size = 10.0;
	vec2 cell = floor(coord / size);
	vec3 sample_data = star_random(cell, 3u);
	// smallStarAmount 表示每设计像素的星数，按格子面积折算。
	float chance = min(smallStarAmount * size * size, 1.0);
	if (sample_data.z >= chance) {
		return 0.0;
	}
	vec2 center = cell * size + 2.0 + (size - 4.0) * sample_data.xy;
	vec2 weight = star_weight(abs(coord - center));
	float r = sample_data.z / chance;
	float light = (0.2 + 0.8 * r) * (0.95 + 0.15 * sin(TIME * (1.0 + r) + 720.0 * r));
	return 1.2 * light * weight.x * weight.y;
}

void fragment() {
	vec2 frag = FRAGCOORD.xy * bake_scale;
	float distant = small_layer(frag + offset / smallStarSlow);
	distant += cross_layer(frag + offset / mediumStarSlow, 20.0, mediumStarAmount, 1u);
	vec3 sky = bg_color.rgb;
	if (nebula_strength > 0.0) {
		vec4 cloud = nebula(frag);
		distant *= 1.0 - cloud.a;
		sky += cloud.rgb;
	}
	float stars = distant + cross_layer(frag + offset / bigStarSlow, 100.0, bigStarAmount, 2u);
	COLOR = vec4(sky + stars, bg_color.a + stars);
}
