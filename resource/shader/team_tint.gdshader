shader_type canvas_item;

// 把贴图（可能包含彩色）先去饱和为亮度，再乘队伍颜色；
// 保留接近纯白的高光不被染色，避免飞机反光变灰。
uniform vec4 team_color : source_color = vec4(1.0);
uniform float tint_strength : hint_range(0.0, 1.0) = 1.0;
uniform float preserve_white : hint_range(0.0, 1.0) = 0.15;

void fragment() {
	vec4 src = texture(TEXTURE, UV);
	float luma = dot(src.rgb, vec3(0.2126, 0.7152, 0.0722));
	float keep = smoothstep(1.0 - preserve_white, 1.0, luma);
	vec3 tinted = vec3(luma) * team_color.rgb;
	vec3 final_rgb = mix(tinted, src.rgb, keep);
	final_rgb = mix(src.rgb, final_rgb, tint_strength);
	COLOR = vec4(final_rgb, src.a * team_color.a);
}
