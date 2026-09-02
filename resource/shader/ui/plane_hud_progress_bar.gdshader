shader_type canvas_item;

uniform vec4 bg_color : source_color = vec4(0.2, 0.2, 0.25, 1.0);
uniform vec4 progress_color_right : source_color = vec4(0.9, 0.7, 0.2, 1.0);
uniform vec4 progress_color_left  : source_color = vec4(0.3, 0.8, 0.9, 1.0);

uniform float A : hint_range(0.0, 1.0) = 0.48; // 背景外半径比例
uniform float B : hint_range(0.0, 1.0) = 0.42; // 进度外半径比例
uniform float C : hint_range(0.0, 1.0) = 0.38; // 进度内半径比例
uniform float D : hint_range(0.0, 1.0) = 0.30; // 背景内半径比例

uniform float right_ratio : hint_range(0.0, 1.0) = 1.0;
uniform float left_ratio  : hint_range(0.0, 1.0) = 1.0;

uniform float edge_softness : hint_range(0.0, 0.02) = 0.002;
uniform vec2 rect_size = vec2(256.0, 256.0); // 外部同步节点尺寸
uniform float pixel_size : hint_range(1.0, 64.0) = 4.0; // 像素块大小（越大越颗粒）

void fragment() {
    // === Step 1: 生成对称像素化坐标 ===
    // 以UV中心为原点 [-1,1]
    vec2 uv = UV * 2.0 - 1.0;

    // 保持正圆比例
    float aspect = rect_size.x / rect_size.y;
    if (aspect > 1.0) {
        uv.x /= aspect;
    } else {
        uv.y *= aspect;
    }

    // === Step 2: 像素化 ===
    // 计算像素数量（正方形像素网格）
    float pixels = pixel_size;
    uv = floor(uv * pixels) / pixels;

    // === Step 3: 半径与角度 ===
    float r = length(uv);
    float angle = atan(uv.y, uv.x); // [-PI, PI]
    float theta = mod(angle + 1.5 * PI, 2.0 * PI); // 顶部0°，顺时针增大

    float s = edge_softness;

    // === Step 4: 环定义 ===
    float bg_mask = smoothstep(D - s, D + s, r) - smoothstep(A - s, A + s, r);
    float progress_mask = smoothstep(C - s, C + s, r) - smoothstep(B - s, B + s, r);

    // === Step 5: 背景始终绘制 ===
    vec4 col = bg_color * bg_mask;

    // === Step 6: 左右半环分别上色 ===
    bool in_right = false;
    bool in_left = false;

    if (theta < PI) {
        if (theta < left_ratio * PI) in_right = true;
    } else {
        if (theta > 2.0 * PI - right_ratio * PI) in_left = true;
    }

    if (in_right) {
        col = mix(col, progress_color_right, progress_mask);
    }
    if (in_left) {
        col = mix(col, progress_color_left, progress_mask);
    }

    // === Step 7: 外部与内部透明 ===
    if (r < D - s || r > A + s) {
        col.a = 0.0;
    }

    COLOR = col;
}
