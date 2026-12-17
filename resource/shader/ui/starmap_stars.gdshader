shader_type canvas_item;
render_mode unshaded;
uniform float twinkle = 1.0;
void fragment() {
	vec2 p = floor(FRAGCOORD.xy / 2.0);
	float h = fract(sin(dot(p, vec2(12.9898,78.233))) * 43758.5453);
	float a = step(0.9991, h) * (0.23 + twinkle * 0.09*sin(TIME + h*1234.0));
	COLOR = vec4(0.81,0.89,0.95,a);
}
