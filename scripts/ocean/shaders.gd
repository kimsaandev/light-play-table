extends RefCounted
## 바닷속 놀이 셰이더 모음

## 모래 바닥: 잔물결 모래 + 일렁이는 빛무늬(커스틱)
const FLOOR := """
shader_type spatial;
render_mode diffuse_burley;
uniform vec3 sand_a : source_color = vec3(0.86, 0.78, 0.6);
uniform vec3 sand_b : source_color = vec3(0.62, 0.55, 0.42);
uniform float caustic_strength = 0.75;
uniform vec3 deep_col : source_color = vec3(0.1, 0.52, 0.88);
uniform vec3 shallow_col : source_color = vec3(0.3, 0.78, 0.95);
uniform float sand_r0 = 2.8;   // 이 반지름부터 모래가 시작
uniform float sand_r1 = 3.7;   // 이 반지름 바깥은 모두 모래
varying vec3 wpos;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y);
}
float dunes(vec2 p) {
	return noise(p * 0.6) * 0.35 + sin(p.x * 3.0 + noise(p * 0.7) * 5.0) * 0.025;
}
// 반복 가능한 물빛 무늬 (고전적인 tileable water caustic 근사)
float caustic(vec2 uv, float time) {
	vec2 p = mod(uv * 6.28318, 6.28318) - 250.0;
	vec2 i = p;
	float c = 1.0;
	float inten = 0.005;
	for (int n = 0; n < 5; n++) {
		float t = time * (1.0 - (3.5 / float(n + 1)));
		i = p + vec2(cos(t - i.x) + sin(t + i.y), sin(t - i.y) + cos(t + i.x));
		c += 1.0 / length(vec2(p.x / (sin(i.x + t) / inten), p.y / (cos(i.y + t) / inten)));
	}
	c /= 5.0;
	c = 1.17 - pow(c, 1.4);
	return clamp(pow(abs(c), 8.0), 0.0, 2.0);
}
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float h = dunes(wpos.xz);
	VERTEX.y += h;
	float e = 0.05;
	float hx = dunes(wpos.xz + vec2(e, 0.0)) - dunes(wpos.xz - vec2(e, 0.0));
	float hz = dunes(wpos.xz + vec2(0.0, e)) - dunes(wpos.xz - vec2(0.0, e));
	NORMAL = normalize(vec3(-hx / (2.0 * e), 1.0, -hz / (2.0 * e)));
}
void fragment() {
	vec2 p = wpos.xz;
	float n = noise(p * 3.0) * 0.5 + noise(p * 11.0) * 0.25;
	float rip = sin(p.x * 5.0 + p.y * 1.5 + noise(p * 0.8) * 6.0) * 0.5 + 0.5;
	vec3 sand = mix(sand_b, sand_a, clamp(n * 0.8 + rip * 0.25, 0.0, 1.0));
	// 가운데는 파란 물, 가장자리는 노란 모래 (울퉁불퉁한 경계)
	float r = length(p) + (noise(p * 0.9) - 0.5) * 0.9;
	float m = smoothstep(sand_r0, sand_r1, r);
	vec3 water = mix(deep_col, shallow_col, smoothstep(0.5, sand_r1, r) + (n - 0.4) * 0.25);
	ALBEDO = mix(water, sand, m);
	ROUGHNESS = 0.95;
	float c = caustic(p * 0.16, TIME * 0.55) + caustic(p * 0.23 + 0.37, TIME * 0.4) * 0.5;
	EMISSION = vec3(0.75, 0.97, 1.0) * c * caustic_strength * mix(0.9, 0.35, m);
}
"""

## 가오리: 평면을 실루엣으로 오려내고 날개를 파도처럼 퍼덕임
const MANTA := """
shader_type spatial;
render_mode cull_disabled;
uniform vec3 top_color : source_color = vec3(0.2, 0.34, 0.66);
uniform vec3 edge_color : source_color = vec3(0.42, 0.7, 0.95);
uniform vec3 belly_color : source_color = vec3(0.82, 0.86, 0.95);
uniform float flap_phase = 0.0;
uniform float flap_amp = 0.35;
uniform float half_size = 1.4;

float body_hw(float y) {
	float t = (y - 0.08) / 0.6;
	if (t <= 0.0 || t >= 1.0) return 0.0;
	return pow(sin(3.14159 * t), 0.6) * (1.0 - 0.35 * t);
}
float mask(vec2 q) {
	float b = step(abs(q.x), body_hw(q.y));
	float head = step(length((q - vec2(0.0, 0.2)) / vec2(0.24, 0.15)), 1.0);
	float lobe = step(length((vec2(abs(q.x), q.y) - vec2(0.15, 0.09)) / vec2(0.05, 0.07)), 1.0);
	float tail = step(abs(q.x), 0.022 * (1.0 - (q.y - 0.62) / 0.38)) * step(0.62, q.y) * step(q.y, 0.99);
	return max(max(b, head), max(lobe, tail));
}
float wing(float ax) { return sin(flap_phase - ax * 1.6) * pow(ax, 1.4) * flap_amp; }

void vertex() {
	float x = VERTEX.x / half_size;
	float ax = min(abs(x), 1.0);
	float v = UV.y;
	float dome = (1.0 - x * x) * 0.14 * (1.0 - v);
	VERTEX.y += wing(ax) * half_size + dome * half_size;
	// 법선: 날개 기울기 + 등 볼록 반영
	float e = 0.01;
	float dw = (wing(min(ax + e, 1.0)) - wing(max(ax - e, 0.0))) / (2.0 * e) * sign(x);
	float dd = -2.0 * x * 0.14 * (1.0 - v);
	float dz = -(1.0 - x * x) * 0.14 / 2.0;
	NORMAL = normalize(vec3(-(dw + dd), 1.0, -dz));
}
void fragment() {
	vec2 q = vec2((UV.x - 0.5) * 2.0, UV.y);
	if (mask(q) < 0.5) discard;
	vec3 col;
	if (FRONT_FACING) {
		float hw = max(body_hw(q.y), 0.2);
		col = mix(top_color, edge_color, smoothstep(0.3, 1.0, abs(q.x) / hw));
		// 등의 하얀 무늬
		float spots = smoothstep(0.85, 0.9, sin(q.x * 20.0) * sin(q.y * 26.0)) * step(abs(q.x), hw * 0.55) * step(0.25, q.y);
		col = mix(col, vec3(0.9, 0.95, 1.0), spots * 0.6);
		// 눈 (위에서 보이게 머리 위쪽에)
		vec2 eq = vec2(abs(q.x), q.y);
		float eye = 1.0 - step(0.055, length(eq - vec2(0.15, 0.19)));
		float pupil = 1.0 - step(0.032, length(eq - vec2(0.155, 0.175)));
		float shine = 1.0 - step(0.012, length(eq - vec2(0.145, 0.165)));
		float cheek = 1.0 - smoothstep(0.03, 0.05, length(eq - vec2(0.24, 0.25)));
		col = mix(col, vec3(1.0, 0.55, 0.65), cheek * 0.7);
		col = mix(col, vec3(1.0), eye);
		col = mix(col, vec3(0.03), pupil);
		col = mix(col, vec3(1.0), shine);
		EMISSION = vec3(1.0) * shine * 0.8;
	} else {
		col = belly_color;
	}
	ALBEDO = col;
	ROUGHNESS = 0.45;
	RIM = 0.4;
	RIM_TINT = 0.3;
}
"""

## 해초: 위로 갈수록 크게 흔들림
const WEED := """
shader_type spatial;
render_mode cull_disabled;
uniform vec3 base_col : source_color = vec3(0.08, 0.42, 0.24);
uniform vec3 tip_col : source_color = vec3(0.5, 0.9, 0.42);
void vertex() {
	float h = UV.y;
	float ph = MODEL_MATRIX[3].x * 1.7 + MODEL_MATRIX[3].z * 1.3;
	VERTEX.x += sin(TIME * 1.4 + ph + h * 3.0) * h * h * 0.45;
	VERTEX.z += cos(TIME * 1.1 + ph + h * 2.5) * h * h * 0.3;
}
void fragment() {
	ALBEDO = mix(base_col, tip_col, UV.y);
	ROUGHNESS = 0.6;
	BACKLIGHT = vec3(0.25, 0.45, 0.15);
}
"""

## 비눗방울 같은 거품: 가장자리가 밝고 가운데가 투명
const BUBBLE := """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_back;
void fragment() {
	float f = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float rim = pow(f, 2.2);
	float spec = pow(clamp(dot(NORMAL, normalize(vec3(-0.4, 0.6, 0.7))), 0.0, 1.0), 40.0);
	ALBEDO = vec3(0.5, 0.8, 1.0) * (rim * 0.9 + 0.02) + vec3(1.2) * spec;
}
"""

## 화면 후처리(2D): 물결 굴절 + 터치 파문 + 색수차 + 비네팅
const POST := """
shader_type canvas_item;
uniform vec4 ripples[8];   // xy = uv, z = 지난 시간(초), w = 세기 (0이면 없음)
uniform float time_s = 0.0;
varying vec4 vcol;
void vertex() { vcol = COLOR; }
void fragment() {
	vec2 uv = UV;
	vec2 off = vec2(0.0);
	float light = 0.0;
	for (int i = 0; i < 8; i++) {
		vec4 r = ripples[i];
		if (r.w <= 0.0) continue;
		vec2 dv = uv - r.xy;
		float d = length(dv);
		float radius = r.z * 0.2;
		float ring = exp(-pow((d - radius) * 30.0, 2.0)) * exp(-r.z * 1.5) * r.w;
		off += (d > 0.0001 ? dv / d : vec2(0.0)) * ring * 0.014;
		light += ring;
	}
	off += vec2(sin(uv.y * 26.0 + time_s * 1.7), cos(uv.x * 23.0 + time_s * 1.3)) * 0.0016;
	vec2 c = uv - 0.5;
	float dc = length(c);
	float ca = 0.006 * smoothstep(0.2, 0.5, dc);
	vec3 col;
	col.r = texture(TEXTURE, uv + off + c * ca).r;
	col.g = texture(TEXTURE, uv + off).g;
	col.b = texture(TEXTURE, uv + off - c * ca).b;
	col += vec3(0.6, 0.9, 1.0) * light * 0.22;
	col *= mix(1.0, 0.85, smoothstep(0.36, 0.5, dc));
	COLOR = vec4(col, 1.0) * vcol;
}
"""
