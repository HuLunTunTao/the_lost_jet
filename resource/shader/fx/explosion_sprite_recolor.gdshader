shader_type canvas_item;
render_mode blend_mix;

// 0=舰毁，1=导弹青蓝（只把暖色/高饱和火光替换为青蓝，烟雾保持灰）。
uniform float blue_amount : hint_range(0.0, 1.0) = 0.0;

vec3 recolor_missile_fire(vec3 rgb) {
	float max_c = max(max(rgb.r, rgb.g), rgb.b);
	if (max_c < 0.04) {
		return rgb;
	}
	// 橙/黄火：R 明显高于 B；烟雾/暗部 R≈G≈B，权重接近 0。
	float warmth = rgb.r - rgb.b;
	float min_c = min(min(rgb.r, rgb.g), rgb.b);
	float sat = (max_c - min_c) / max(max_c, 0.001);
	float fire_w = smoothstep(0.03, 0.22, warmth);
	fire_w *= smoothstep(0.10, 0.55, sat);
	fire_w *= smoothstep(0.06, 0.35, max_c);
	fire_w = clamp(fire_w, 0.0, 1.0);

	vec3 hot = vec3(0.35, 0.82, 1.45) * max_c + vec3(0.12, 0.18, 0.28);
	vec3 core = vec3(0.55, 0.95, 1.55) * pow(max_c, 0.9);
	vec3 blue_fire = mix(hot, core, clamp(max_c * 1.6 - 0.15, 0.0, 1.0));

	vec3 out_rgb = mix(rgb, blue_fire, fire_w);
	// 残余暖色再压红、提蓝，避免边缘发橙。
	out_rgb.r = mix(out_rgb.r, out_rgb.r * 0.28, fire_w);
	out_rgb.g = mix(out_rgb.g, out_rgb.g * 0.92 + 0.06 * max_c, fire_w * 0.65);
	out_rgb.b = mix(out_rgb.b, out_rgb.b + 0.35 * max_c * fire_w, fire_w);
	return out_rgb;
}

void fragment() {
	vec4 tex = texture(TEXTURE, UV);
	vec3 rgb = tex.rgb;
	if (blue_amount > 0.001) {
		rgb = recolor_missile_fire(rgb);
	}
	COLOR = vec4(rgb, tex.a) * COLOR;
}
