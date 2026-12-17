shader_type canvas_item;
render_mode unshaded;

uniform vec4 sunlight : source_color = vec4(1.0, 0.72, 0.32, 1.0);
uniform vec4 haze : source_color = vec4(0.17, 0.36, 0.77, 1.0);
uniform float visible_sun = 1.0;
uniform vec4 ambient : source_color = vec4(0.014, 0.026, 0.063, 1.0);
uniform float sector = 0.0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7)) + sector) * 43758.5453);
}

void fragment() {
	vec2 p = floor(UV * vec2(280.0, 128.0)) / 128.0;
	vec2 ray = p - vec2(0.33 + 0.11 * sin(sector), 0.27 + 0.09 * cos(sector));
	float r = length(ray);
	vec3 sky = ambient.rgb;
	sky += haze.rgb * 0.28 * exp(-2.4 * length(p - vec2(1.69, 0.56)));
	float dust = abs(p.y - 0.85 + p.x * 0.42 + sin(6.0 * p.x + sector) * 0.08);
	sky += haze.rgb * exp(-dust * 5.0) * (0.09 + 0.08 * hash(p));
	float star = hash(floor(p * 128.0));
	sky += vec3(0.78, 0.87, 1.0) * smoothstep(0.988, 1.0, star);
	sky += visible_sun * sunlight.rgb * (0.33 * exp(-r * 4.7) + 1.5 * exp(-r * 29.0));
	sky += visible_sun * sunlight.rgb * exp(-abs(ray.y) * 150.0 - abs(ray.x) * 7.0);
	sky += visible_sun * vec3(1.0, 0.98, 0.87) * (1.0 - smoothstep(0.027, 0.033, r));
	COLOR = vec4(sky, 1.0);
}
