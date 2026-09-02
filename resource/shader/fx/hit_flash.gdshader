shader_type canvas_item;

uniform vec4  flash_color : source_color = vec4(1.0, 0.0, 0.0, 1.0);
uniform float intensity   : hint_range(0.0, 1.0) = 0.0;  // 闪烁强度
uniform float edge_power  : hint_range(0.1, 4.0) = 2.0;  // 边缘加深
uniform float inner_ratio : hint_range(0.0, 1.0) = 0.3;  // 中心区域大小
uniform float feather     : hint_range(0.01, 1.0) = 0.3; // 过渡羽化

void fragment() {
    // UV范围为[0,1]，中心为0.5
    vec2 uv = UV * 2.0 - 1.0;

    // 方形渐变：取x/y中的较大绝对值
    float dist = max(abs(uv.x), abs(uv.y));

    // 透明度从中心到边缘增加
    float a = smoothstep(inner_ratio, inner_ratio + feather, dist);
    a = pow(a, edge_power);
    a *= intensity;

    COLOR = vec4(flash_color.rgb, a * flash_color.a);
}
