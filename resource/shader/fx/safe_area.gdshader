shader_type canvas_item;

// === 基础参数 ===
uniform vec4 border_color : source_color = vec4(0.2, 0.8, 1.0, 1.0); // 边框颜色
uniform float border_width : hint_range(1.0, 100.0, 0.1) = 8.0;      // 边框宽度
uniform float glow_softness : hint_range(0.0, 1.0, 0.01) = 0.3;      // 边缘柔化比例（0 = 硬边框）

// === 坐标参数 ===
// ColorRect 的全局参数（用于本地转换）
uniform vec2 colorrect_global_pos = vec2(0.0);
uniform vec2 colorrect_size = vec2(512.0, 512.0);

// 要绘制边框的目标矩形区域
uniform vec2 rect_global_pos = vec2(100.0, 100.0);
uniform vec2 rect_global_size = vec2(300.0, 200.0);


// ---- 主体 ----
void fragment() {
    vec2 frag_local = UV * colorrect_size;

    // 计算目标矩形相对 ColorRect 的本地坐标
    vec2 rect_pos_local = rect_global_pos - colorrect_global_pos;
    vec2 rect_end_local = rect_pos_local + rect_global_size;

    // 判断是否在矩形范围内
    bool inside_x = (frag_local.x >= rect_pos_local.x && frag_local.x <= rect_end_local.x);
    bool inside_y = (frag_local.y >= rect_pos_local.y && frag_local.y <= rect_end_local.y);
    bool inside_rect = inside_x && inside_y;

    // 计算离边缘的最小距离
    float dx = min(frag_local.x - rect_pos_local.x, rect_end_local.x - frag_local.x);
    float dy = min(frag_local.y - rect_pos_local.y, rect_end_local.y - frag_local.y);
    float border_dist = min(dx, dy);

    // 初始化为透明
    COLOR = vec4(0.0);

    if (inside_rect) {
        // ✅ 仅在距离边缘 border_width 范围内绘制
        if (border_dist <= border_width) {
            // glow_softness 控制边缘过渡范围（0 = 硬边）
            float fade_zone = border_width * glow_softness;
            float alpha = 1.0;

            if (fade_zone > 0.0) {
                alpha = smoothstep(border_width, border_width - fade_zone, border_dist);
            }

            COLOR = border_color * alpha;
        }
    }
}
