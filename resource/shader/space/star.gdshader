// 修改自 https://godotshaders.com/shader/lava-shader-animated/
// 原作者：miwls  原名称：LAVA shader animated（CC0）
// 本文件改为圆形恒星内部对流 + 像素化 + 日冕光。

shader_type canvas_item;
render_mode unshaded;

uniform sampler2D noise_texture : hint_default_white, repeat_enable, filter_nearest;

uniform float scroll_x             : hint_range(-2.0, 2.0)  = 0.30;
uniform float scroll_y             : hint_range(-2.0, 2.0)  = 0.15;

uniform float noise_scale          : hint_range(0.0, 10.0)  = 1.0;

uniform float wave_amplitude       : hint_range(0.0, 0.12)  = 0.018;
uniform float wave_frequency       : hint_range(1.0, 20.0)  = 6.0;
uniform float wave_speed           : hint_range(0.0, 5.0)   = 1.20;
uniform float wave_secondary       : hint_range(0.0, 1.0)   = 0.40;

uniform float noise_wave_amplitude : hint_range(0.0, 0.3)   = 0.060;
uniform float noise_wave_frequency : hint_range(1.0, 20.0)  = 4.0;
uniform float noise_wave_speed     : hint_range(0.0, 5.0)   = 0.80;
uniform float noise_wave_secondary : hint_range(0.0, 1.0)   = 0.50;

uniform float core_radius          : hint_range(0.35, 0.92) = 0.72;
uniform float corona_width         : hint_range(0.04, 0.45) = 0.28;

uniform vec4  noise_color_1        : source_color = vec4(1.000, 0.133, 0.000, 1.0);
uniform vec4  noise_color_2        : source_color = vec4(1.000, 0.467, 0.000, 1.0);
uniform vec4  noise_color_3        : source_color = vec4(1.000, 0.933, 0.000, 1.0);

uniform float oscillation_speed    : hint_range(0.0, 5.0)   = 1.00;
uniform float oscillation_strength : hint_range(0.0, 1.0)   = 0.25;

uniform float noise_glow_strength  : hint_range(0.0, 3.0)   = 1.20;

uniform float outer_glow_level     : hint_range(0.0, 10.0)  = 5.50;
uniform float outer_glow_power     : hint_range(1.0, 8.0)   = 2.4;
uniform vec4  outer_glow_primary   : source_color = vec4(1.000, 0.55, 0.12, 1.0);
uniform vec4  outer_glow_secondary : source_color = vec4(1.000, 0.18, 0.02, 1.0);

uniform float pixel_cells          : hint_range(8.0, 128.0) = 56.0;
uniform float color_bands          : hint_range(2.0, 16.0)  = 6.0;


vec2 pixelate(vec2 uv, float cells) {
	return (floor(uv * cells) + 0.5) / cells;
}


void fragment() {
	float cells = max(pixel_cells, 8.0);
	vec2  uv = pixelate(UV, cells);
	float t  = TIME;
	float r  = length(uv - vec2(0.5)) * 2.0;
	float rim = core_radius + corona_width;
	vec4 final_col = vec4(0.0);
	if (r <= rim) {
		// --- wave principal：只扰动内部对流，不把圆边挤成矩形 ---
		float t1 = t * wave_speed;
		float wx = sin(uv.y * wave_frequency       + t1)              * wave_amplitude
				 + sin(uv.y * wave_frequency * 1.7 + t1 * 0.7 + 1.5) * wave_amplitude * wave_secondary;
		float wy = sin(uv.x * wave_frequency * 0.8 + t1 * 1.3)       * wave_amplitude
				 + sin(uv.x * wave_frequency * 1.3 + t1 * 1.1 + 3.1) * wave_amplitude * wave_secondary;
		vec2 wuv = pixelate(uv + vec2(wx, wy), cells);

		float lava_mask = step(r, core_radius);

		float t2  = t * noise_wave_speed;
		float nwx = sin(wuv.y * noise_wave_frequency       + t2)               * noise_wave_amplitude
				  + sin(wuv.y * noise_wave_frequency * 2.1 + t2 * 0.6 + 2.3)  * noise_wave_amplitude * noise_wave_secondary;
		float nwy = sin(wuv.x * noise_wave_frequency * 0.9 + t2 * 1.4)        * noise_wave_amplitude
				  + sin(wuv.x * noise_wave_frequency * 1.5 + t2 * 1.2 + 0.8)  * noise_wave_amplitude * noise_wave_secondary;

		vec2  noise_uv   = (wuv + vec2(nwx, nwy)) * noise_scale + vec2(scroll_x, scroll_y) * t;
		float noise_val  = texture(noise_texture, noise_uv).r;
		float noise_edge = texture(noise_texture, wuv * noise_scale + vec2(scroll_x, scroll_y) * t).r;

		float osc           = sin(t * oscillation_speed) * oscillation_strength * 0.5;
		float noise_shifted = clamp(noise_val + osc, 0.0, 1.0);
		float bands = max(color_bands, 2.0);
		noise_shifted = floor(noise_shifted * bands + 0.001) / bands;

		vec4 lava_col;
		if (noise_shifted < 0.4) {
			lava_col = mix(noise_color_1, noise_color_2, noise_shifted / 0.4);
		} else {
			lava_col = mix(noise_color_2, noise_color_3, (noise_shifted - 0.4) / 0.6);
		}
		lava_col.rgb += lava_col.rgb * pow(noise_val, 2.5) * noise_glow_strength;

		float glow_span = max(corona_width, 0.001);
		float glow_t    = clamp((rim - r) / glow_span, 0.0, 1.0);
		glow_t = floor(glow_t * 8.0 + 0.001) / 8.0;
		float falloff    = pow(glow_t, outer_glow_power);
		vec4  glow_col   = mix(outer_glow_secondary, outer_glow_primary, falloff);
		glow_col.rgb    *= 1.0 + noise_edge * 0.55;
		float glow_alpha = clamp(falloff * outer_glow_level * 0.18, 0.0, 1.0);

		float rim_glow = 1.0 - clamp(abs(r - core_radius) / 0.08, 0.0, 1.0);
		rim_glow = floor(rim_glow * 6.0 + 0.001) / 6.0;
		vec3 rim_col = mix(outer_glow_secondary.rgb, noise_color_3.rgb, 0.55) * (1.6 + noise_edge);
		lava_col.rgb += rim_col * rim_glow * lava_mask * 0.65;
		glow_col.rgb += rim_col * rim_glow * (1.0 - lava_mask);

		final_col.rgb = mix(glow_col.rgb, lava_col.rgb, lava_mask);
		final_col.a   = mix(glow_alpha, 1.0, lava_mask);
	}
	COLOR = final_col;
}
