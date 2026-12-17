shader_type canvas_item;

// 一个屏幕像素若跨在两条纹素中间，就按盖住的面积混合，避免整格弹出。
// 线条宽度要一致，还得让一个纹素正好占整数个屏幕像素；否则相邻线条会轮流变粗变细，移动时拉出条纹。
// 节点过滤保持最近邻。这个着色器没挂上时，画面退回原来的采样。

varying vec4 vertex_color;

void vertex() {
	// fragment 的 COLOR 进来时已经乘过默认贴图。再乘一次采样，整张图会变暗。
	vertex_color = COLOR;
}

void fragment() {
	vec2 tex_size_f = vec2(1.0) / TEXTURE_PIXEL_SIZE;
	ivec2 tex_max = ivec2(max(round(tex_size_f) - vec2(1.0), vec2(0.0)));
	vec2 uv_tex = UV * tex_size_f;
	vec2 fw = max(fwidth(uv_tex), vec2(0.0001));
	vec4 sampled = vec4(0.0);
	// 缩得比大约两个纹素还小的时候，3x3 盖不住一个像素。退回硬件采样，避免远景采错色。
	if (max(fw.x, fw.y) > 2.0) {
		sampled = texture(TEXTURE, UV);
	} else {
		vec2 box_lo = uv_tex - fw * 0.5;
		vec2 box_hi = uv_tex + fw * 0.5;
		ivec2 lo_cell = ivec2(floor(box_lo));
		ivec2 hi_cell = ivec2(floor(box_hi - vec2(0.0001)));
		if (lo_cell.x == hi_cell.x && lo_cell.y == hi_cell.y) {
			sampled = texelFetch(TEXTURE, clamp(lo_cell, ivec2(0), tex_max), 0);
		} else {
			ivec2 start = lo_cell;
			vec3 premul = vec3(0.0);
			float alpha = 0.0;
			float wsum = 0.0;
			for (int j = 0; j < 3; j++) {
				for (int i = 0; i < 3; i++) {
					ivec2 id = start + ivec2(i, j);
					vec2 cell_lo = vec2(id);
					vec2 overlap = max(min(box_hi, cell_lo + vec2(1.0)) - max(box_lo, cell_lo), vec2(0.0));
					float w = overlap.x * overlap.y;
					vec4 texel = texelFetch(TEXTURE, clamp(id, ivec2(0), tex_max), 0);
					premul += texel.rgb * texel.a * w;
					alpha += texel.a * w;
					wsum += w;
				}
			}
			float inv = 1.0 / max(wsum, 0.00001);
			sampled.a = alpha * inv;
			sampled.rgb = alpha > 0.00001 ? premul / alpha : vec3(0.0);
		}
	}
	// 用顶点色保留 modulate / 受击闪白，不再乘已经含贴图的 COLOR。
	COLOR = sampled * vertex_color;
}
