//修改自 https://godotshaders.com/shader/2dwater-reflection-and-distortion-simulation-shader/
//原作者：xcv145336 原名称：[2D]Water reflection and distortion simulation shader ver1.2

shader_type canvas_item;

uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_nearest;

uniform vec4 color: source_color = vec4(0.,0.5,1.0,1.0);
uniform float frequency : hint_range(0., 1000. , 1.) = 3.;
uniform float compress : hint_range(1., 2. , 0.01) = 1.;
uniform float add_light : hint_range(0., 2. , 0.01) = 0.;
uniform float scale : hint_range(0., 2. , 0.01) = 1.;
uniform float speed : hint_range(-1000., 1000. , 0.01) = 1.;
uniform float x_angle: hint_range(-1.57, 1.57, 0.01) = 1.57;
uniform float y_angle: hint_range(-1.57, 1.57, 0.01) = 1.57;
uniform float base_alpha : hint_range(-2., 2. , 0.01) = 0.8;
uniform float refraction_ratio: hint_range(-100, 100, 0.01) = 10.;
uniform float clear : hint_range(0., 1. , 0.01) = 0.;
uniform float surf_sinpowder : hint_range(0., 8. , 1.) = 8.;
uniform float surf_speed : hint_range(-10., 10. , 0.01) = 1.;
uniform float surf_angle : hint_range(-1.57, 1.57, 0.01) = 1.57;
uniform float surf_magnitude : hint_range(0., 10. , 0.01) = 0.;
uniform float s11: hint_range(-10, 10, 0.01) = 2.221;
uniform float sinpowder : hint_range(0., 8. , 1.) = 8.;

// === 屏蔽区域 ===
uniform vec2 colorrect_global_pos = vec2(0.0);
uniform vec2 colorrect_size = vec2(512.0,512.0);
uniform vec2 rect_global_pos = vec2(0.0);
uniform vec2 rect_global_size = vec2(200.0,150.0);
uniform float border_width = 12.0;

// === 电弧层参数 ===
uniform float lightning_density : hint_range(0.1, 10.0) = 2.0;
uniform float lightning_speed : hint_range(0.0, 5.0) = 1.0;
uniform float lightning_strength : hint_range(0.0, 3.0) = 1.2;
uniform float lightning_scale : hint_range(0.1, 10.0) = 2.0;

// === 图案缩放 ===
uniform float pattern_scale : hint_range(0.1, 10.0) = 1.0;


// ---- 工具函数 ----
float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 345.45));
	p += dot(p, p + 34.345);
	return fract(p.x * p.y);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	vec2 u = f*f*(3.0-2.0*f);
	return mix(a,b,u.x)+(c-a)*u.y*(1.0-u.x)+(d-b)*u.x*u.y;
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for(int i=0;i<4;i++){
		v += noise(p)*a;
		p *= 2.0;
		a *= 0.5;
	}
	return v;
}

float yget(float x,float fc1,float fc2,float fc3,float fc4,float tc1,float tc2,float tc3,float tc4,float amc1,float amc2,float amc3,float amc4,float way,float addt) {
	float t = speed*TIME*way + addt;
	float y = sin(x * frequency);
	y += pow(abs(sin(x*frequency*fc1 + t*tc1)),sinpowder)*amc1;
	y += pow(abs(sin(x*frequency*fc2 + t*tc2)),sinpowder)*amc2;
	y += pow(abs(sin(x*frequency*fc3 + t*tc3)),sinpowder)*amc3;
	y += pow(abs(sin(x*frequency*fc4 + t*tc4)),sinpowder)*amc4;
	y /= (amc1+amc2+amc3+amc4);
	return y;
}

vec2 UVtoSreenUV(vec2 uv, bool is_camera_center, vec2 texture_pixel_size, vec2 screen_pixel_size, vec4 fragcoord) {
	vec2 suv = (uv - 0.5)*2.;
	if (is_camera_center)
		return (fragcoord.xy + suv*0.01/texture_pixel_size)*screen_pixel_size*0.5;
	else
		return (fragcoord.xy + suv*0.01/texture_pixel_size)*screen_pixel_size;
}

vec2 shiftuv2(vec2 uv, float shiftratio) {
	vec2 suv = (uv - 0.5)*2.;
	return (suv + suv*-1.*shiftratio)*0.5 + 0.5;
}


// ---- 主体 ----
void fragment(){
	vec2 frag_local = UV * colorrect_size;

	// ✅ 连续纹理坐标 + 图案缩放
	vec2 st = (UV - 0.5) * 2.0 * scale / pattern_scale;
	float dl = distance(vec2(0.), vec2(dFdx(st.x), dFdy(st.y)));
	vec2 st2 = ((UV - 0.5) * 2.0 + dl) * scale / pattern_scale;

	float x = st.x;
	float y = st.y;
	float adda = pow(abs(sin(surf_speed*TIME*scale + x*sin(surf_angle) + y*cos(surf_angle))),surf_sinpowder)*surf_magnitude;
	st.x += adda*cos(surf_angle);
	st.y += adda*sin(surf_angle);

	COLOR = color;

	float a1 = yget(distance(vec2(0.),st),1.3,1.72,s11,3.11,1.,1.1,0.43,4.,4.5,4.,5.,2.5,1.,0.);
	float a2 = yget(distance(vec2(0.),st2),1.3,1.72,s11,3.11,1.,1.1,0.43,4.,4.5,4.,5.,2.5,1.,0.);
	float da = clamp((a2 - a1)*compress, 0., 1.);
	float ang = atan(da/dl);

	vec4 bC = textureLod(screen_texture, UVtoSreenUV(shiftuv2(UV, ang*refraction_ratio), false, TEXTURE_PIXEL_SIZE, SCREEN_PIXEL_SIZE, FRAGCOORD), 0.0);
	float a = ((sin(ang - PI*0.5 + y_angle) + cos(ang - PI*1.5 + x_angle)) + adda)/1.5;
	COLOR.a = clamp(base_alpha + a, 0., 1.);

	// ⚡ 电弧层（连续流动）
	vec2 uv = (frag_local / 300.0) / pattern_scale + TIME * 0.05;
	float lightning = 0.0;
	for (int i = 0; i < 3; i++) {
		vec2 p = uv * (1.0 + float(i)) + vec2(TIME * (0.5 + 0.3 * float(i)));
		lightning += abs(sin(fbm(p * lightning_scale) * 6.283 + TIME * lightning_speed));
	}
	lightning = pow(lightning / 3.0, 2.0) * lightning_strength;

	COLOR.rgb = clamp(COLOR.rgb + color.rgb * lightning + mix(vec3(COLOR.a), bC.rgb, clear) * vec3(1. + add_light), vec3(0.), vec3(1.));

	// === 屏蔽矩形 ===
	bool inside_x = (frag_local.x >= rect_global_pos.x - colorrect_global_pos.x) && (frag_local.x <= rect_global_pos.x - colorrect_global_pos.x + rect_global_size.x);
	bool inside_y = (frag_local.y >= rect_global_pos.y - colorrect_global_pos.y) && (frag_local.y <= rect_global_pos.y - colorrect_global_pos.y + rect_global_size.y);
	bool inside_rect = inside_x && inside_y;

	if (inside_rect) {
		float dx = min(frag_local.x - (rect_global_pos.x - colorrect_global_pos.x), (rect_global_pos.x - colorrect_global_pos.x + rect_global_size.x) - frag_local.x);
		float dy = min(frag_local.y - (rect_global_pos.y - colorrect_global_pos.y), (rect_global_pos.y - colorrect_global_pos.y + rect_global_size.y) - frag_local.y);
		float border_dist = min(dx, dy);
		if (border_dist < border_width) {
			float glow = 1.0 - border_dist / max(border_width, 1.0);
			COLOR.rgb = mix(COLOR.rgb, color.rgb * (1.2 + glow), glow);
			COLOR.a = max(COLOR.a, glow);
		} else {
			COLOR.a = 0.0;
		}
	}
}
