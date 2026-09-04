shader_type canvas_item;
render_mode blend_add;

uniform vec4  flash_color : source_color = vec4(0.2, 1.0, 0.35, 1.0);
uniform float intensity   : hint_range(0.0, 1.0) = 1.0;
uniform float edge_power  : hint_range(0.1, 4.0) = 2.5;
uniform float inner_ratio : hint_range(0.0, 1.0) = 0.28;
uniform float feather     : hint_range(0.01, 1.0) = 0.4;
uniform float flicker_hz  : hint_range(0.0, 40.0) = 22.0;
uniform float flicker_min : hint_range(0.0, 1.0) = 0.12;

void fragment() {
	vec2 uv = UV * 2.0 - 1.0;
	float dist = length(uv);
	float a = smoothstep(inner_ratio, inner_ratio + feather, dist);
	a *= 1.0 - smoothstep(0.92, 1.0, dist);
	a = pow(max(a, 0.0), edge_power);
	float flicker = 1.0;
	if (flicker_hz > 0.001) {
		flicker = mix(flicker_min, 1.0, abs(sin(TIME * flicker_hz * 6.2831853)));
	}
	a *= intensity * flicker;
	COLOR = vec4(flash_color.rgb, a * flash_color.a);
}
