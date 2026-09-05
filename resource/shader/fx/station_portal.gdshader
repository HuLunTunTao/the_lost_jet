shader_type canvas_item;
render_mode blend_add;

// 出入口高亮：色相绕圈、径向呼吸，方便在灰船体上认出闸门。
uniform float time_scale : hint_range(0.1, 3.0) = 0.7;
uniform float pulse : hint_range(0.0, 1.0) = 0.4;
uniform float inner : hint_range(0.0, 0.8) = 0.18;
uniform float outer : hint_range(0.2, 1.0) = 0.92;

void fragment() {
	vec2 uv = UV * 2.0 - 1.0;
	float r = length(uv);
	float ring = smoothstep(inner, inner + 0.16, r) * (1.0 - smoothstep(outer - 0.12, outer, r));
	float t = TIME * time_scale;
	vec3 col = 0.5 + 0.5 * cos(vec3(t, t + 2.094395, t + 4.18879));
	float breath = 0.55 + pulse * sin(t * 2.4);
	COLOR = vec4(col, ring * breath);
}
