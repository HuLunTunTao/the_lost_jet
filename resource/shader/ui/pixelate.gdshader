shader_type canvas_item;

uniform float pixel_size = 4.0;

void fragment() {
	vec2 uv = UV;
	uv = floor(uv * pixel_size) / pixel_size;
	COLOR = texture(TEXTURE, uv);
}
