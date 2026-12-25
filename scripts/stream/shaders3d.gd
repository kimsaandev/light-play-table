extends RefCounted
## 시냇물(극사실) 3D 셰이더
## 참고 기법: 깊이 기반 흡수·산란, 화면 굴절, 프레넬 반사, 교차 거품 (UnionBytes Realistic Water 류)
## + 실시간 파문 시뮬레이션(높이맵)으로 수면 변형·법선·빛무늬 집속

## 공용 함수 (잡음, 빛무늬)
const COMMON := """
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float hash3(vec3 p) { return fract(sin(dot(p, vec3(127.1, 311.7, 74.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y);
}
float noise3(vec3 p) {
	vec3 i = floor(p); vec3 f = fract(p); vec3 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash3(i), hash3(i + vec3(1, 0, 0)), u.x), mix(hash3(i + vec3(0, 1, 0)), hash3(i + vec3(1, 1, 0)), u.x), u.y),
		mix(mix(hash3(i + vec3(0, 0, 1)), hash3(i + vec3(1, 0, 1)), u.x), mix(hash3(i + vec3(0, 1, 1)), hash3(i + vec3(1, 1, 1)), u.x), u.y), u.z);
}
float fbm(vec2 p) {
	float s = 0.0; float a = 0.5;
	mat2 m = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8));
	for (int i = 0; i < 4; i++) { s += a * noise(p); p = m * p * 2.03 + 17.0; a *= 0.5; }
	return s;
}
float fbm3(vec3 p) {
	float s = 0.0; float a = 0.5;
	for (int i = 0; i < 4; i++) { s += a * noise3(p); p = p * 2.07 + 11.0; a *= 0.5; }
	return s;
}
vec2 grad2(vec2 i) { float a = hash(i) * 6.2831; return vec2(cos(a), sin(a)); }
float gnoise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p);
	vec2 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
	float a = dot(grad2(i), f);
	float b = dot(grad2(i + vec2(1.0, 0.0)), f - vec2(1.0, 0.0));
	float c = dot(grad2(i + vec2(0.0, 1.0)), f - vec2(0.0, 1.0));
	float d = dot(grad2(i + vec2(1.0, 1.0)), f - vec2(1.0, 1.0));
	return 0.5 + 0.7 * mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}
float sfbm(vec2 p) {
	float s = 0.0; float a = 0.5;
	mat2 m = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8));
	for (int i = 0; i < 4; i++) { s += a * gnoise(p); p = m * p * 2.02 + 7.3; a *= 0.5; }
	return s;
}
float caustic(vec2 uv, float time) {
	vec2 p = mod(uv * 6.28318, 6.28318) - 250.0;
	vec2 i = p;
	float c = 1.0;
	float inten = 0.005;
	for (int n = 0; n < 4; n++) {
		float t = time * (1.0 - (3.5 / float(n + 1)));
		i = p + vec2(cos(t - i.x) + sin(t + i.y), sin(t - i.y) + cos(t + i.x));
		c += 1.0 / length(vec2(p.x / (sin(i.x + t) / inten), p.y / (cos(i.y + t) / inten)));
	}
	c /= 4.0;
	c = 1.17 - pow(c, 1.4);
	return clamp(pow(abs(c), 8.0), 0.0, 2.0);
}
"""

## 물속 빛무늬 (바닥·자갈·바위 공용). 파문이 지나가면 빛이 모였다 흩어짐
const CAUSTIC_LIGHT := """
uniform sampler2D wave : filter_linear, repeat_disable;
uniform float sim_size = 10.24;
uniform vec2 wave_texel = vec2(0.001953125);
uniform float water_level = 0.6;
uniform float time_s = 0.0;
vec3 underwater_light(vec3 wpos, vec3 albedo) {
	float depth = water_level - wpos.y;
	if (depth <= 0.0) return vec3(0.0);
	vec2 uv = wpos.xz / sim_size + 0.5;
	vec2 t = wave_texel;
	float h = texture(wave, uv).r;
	float hx = texture(wave, uv + vec2(t.x, 0.0)).r - texture(wave, uv - vec2(t.x, 0.0)).r;
	float hy = texture(wave, uv + vec2(0.0, t.y)).r - texture(wave, uv - vec2(0.0, t.y)).r;
	float lap = texture(wave, uv + vec2(t.x, 0.0)).r + texture(wave, uv - vec2(t.x, 0.0)).r
		+ texture(wave, uv + vec2(0.0, t.y)).r + texture(wave, uv - vec2(0.0, t.y)).r - 4.0 * h;
	float c = caustic(wpos.xz * 0.32 + vec2(hx, hy) * 3.0, time_s * 0.7)
		+ caustic(wpos.xz * 0.47 + vec2(0.31, 0.77), time_s * 0.55) * 0.5;
	float focus = clamp(-lap * 90.0, -0.6, 2.0);
	return albedo * vec3(0.85, 1.0, 0.95) * max(c * 0.16 + focus * 0.35, 0.0) * exp(-depth * 0.9);
}
"""

## 강바닥 + 자갈 (자갈은 MultiMesh 색 사용)
const BED := """
shader_type spatial;
render_mode diffuse_burley;
""" + COMMON + CAUSTIC_LIGHT + """
uniform bool use_vcol = false;
uniform bool dunes = false;
uniform vec3 base_a : source_color = vec3(0.36, 0.33, 0.26);
uniform vec3 base_b : source_color = vec3(0.2, 0.21, 0.16);
varying vec3 wpos;
varying vec3 vcol;
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	if (dunes) {
		float h = fbm(wpos.xz * 0.35) * 0.1 - 0.08;
		VERTEX.y += h;
		wpos.y += h;
	}
	vcol = COLOR.rgb;
}
void fragment() {
	vec3 col;
	if (use_vcol) {
		col = vcol * (0.82 + 0.3 * noise(wpos.xz * 30.0 + wpos.y * 7.0));
	} else {
		col = mix(base_b, base_a, fbm(wpos.xz * 0.9));
		col *= 0.7 + 0.6 * hash(floor(wpos.xz * 60.0));   // 모래·잔자갈 알갱이
		col = mix(col, vec3(0.2, 0.28, 0.15), smoothstep(0.55, 0.75, fbm(wpos.xz * 0.6 + 9.0)) * 0.5);  // 이끼 얼룩
	}
	ALBEDO = col;
	ROUGHNESS = use_vcol ? 0.7 : 0.9;
	SPECULAR = use_vcol ? 0.25 : 0.2;
	EMISSION = underwater_light(wpos, col);
}
"""

## 바위: 잡음으로 울퉁불퉁하게 부풀리고, 각진 법선 + 화강암 무늬 + 물에 젖은 띠
const ROCK := """
shader_type spatial;
""" + COMMON + CAUSTIC_LIGHT + """
uniform float seed = 1.0;
varying vec3 wpos;
varying vec3 lpos;
void vertex() {
	lpos = VERTEX;
	float n = fbm3(VERTEX * 2.2 + seed * 3.7);
	float big = noise3(VERTEX * 0.9 + seed);
	VERTEX += NORMAL * ((n - 0.5) * 0.28 + (big - 0.5) * 0.25);
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
void fragment() {
	vec3 facet = normalize(cross(dFdy(VERTEX), dFdx(VERTEX)));
	NORMAL = normalize(mix(NORMAL, facet, 0.55));
	float g = fbm3(lpos * 3.5 + seed);
	vec3 col = mix(vec3(0.26, 0.25, 0.23), vec3(0.5, 0.45, 0.37), g);
	col *= 0.75 + 0.5 * step(0.35, noise3(lpos * 38.0 + seed));        // 화강암 반점
	col = mix(col, vec3(0.16, 0.15, 0.14), step(0.88, noise3(lpos * 26.0 + 3.0)) * 0.8);
	float up = clamp(dot((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz, NORMAL), 0.0, 1.0);
	col = mix(col, vec3(0.27, 0.36, 0.18), smoothstep(0.6, 0.85, noise3(lpos * 4.0 + seed * 2.0)) * up * 0.6);  // 이끼
	float wet = 1.0 - smoothstep(water_level + 0.02, water_level + 0.14 + noise3(lpos * 10.0) * 0.06, wpos.y);
	col *= mix(1.0, 0.52, wet);
	ALBEDO = col;
	ROUGHNESS = mix(0.82, 0.18, wet);
	SPECULAR = mix(0.3, 0.6, wet);
	EMISSION = underwater_light(wpos, col);
}
"""

## 수면: 파문 높이로 메시 변형 + 흐름결 + 굴절·흡수·반사·햇빛·거품
const WATER := """
shader_type spatial;
render_mode unshaded, cull_back, shadows_disabled;
""" + COMMON + """
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform sampler2D depth_tex : hint_depth_texture, filter_linear;
uniform sampler2D wave : filter_linear, repeat_disable;
uniform float sim_size = 10.24;
uniform vec2 wave_texel = vec2(0.001953125);
uniform float wave_height = 0.35;
uniform float time_s = 0.0;
uniform vec2 flow = vec2(0.55, 0.13);     // 물살 (월드 단위/초)
uniform vec4 obst[12];                    // xz, 반지름, 종류(1 = 바위, 0.5 = 손)
uniform vec3 sun_dir = vec3(0.4, 0.8, 0.45);
uniform vec3 absorb = vec3(0.75, 0.3, 0.28);       // 깊이당 흡수 (빨강이 가장 빨리 사라짐)
uniform vec3 scatter_col : source_color = vec3(0.04, 0.16, 0.17);
uniform float refract_k = 0.06;
uniform sampler2D mask : filter_linear, repeat_disable;   // 손·물체 영역 (파문 격자 좌표)
varying vec3 wpos;
varying vec2 suv;

vec2 cmul(vec2 a, vec2 b) { return vec2(a.x * b.x - a.y * b.y, a.x * b.y + a.y * b.x); }
vec2 cdiv(vec2 a, vec2 b) { return vec2(a.x * b.x + a.y * b.y, a.y * b.x - a.x * b.y) / dot(b, b); }

vec2 velocity(vec2 p) {
	vec2 v = flow;
	vec2 uc = vec2(flow.x, -flow.y);
	for (int i = 0; i < 12; i++) {
		vec4 o = obst[i];
		if (o.z <= 0.0) continue;
		vec2 z = p - o.xy;
		float a = o.z;
		vec2 zc = vec2(z.x, -z.y);
		vec2 zz = cmul(zc, zc);
		if (dot(zz, zz) < 0.0001) continue;
		vec2 term = cmul(uc, cdiv(vec2(a * a, 0.0), zz));
		v -= term * smoothstep(a * 0.85, a * 1.1, length(z));
	}
	return v;
}
float streak(vec2 q, vec2 dirn) {
	vec2 r = vec2(dot(q, dirn), dot(q, vec2(-dirn.y, dirn.x)));
	return sfbm(vec2(r.x * 0.9, r.y * 3.2));
}
float lin_depth(vec2 uv, mat4 inv_proj) {
	float d = texture(depth_tex, uv).r;
	vec4 v = inv_proj * vec4(uv * 2.0 - 1.0, d, 1.0);
	return -v.z / v.w;
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	suv = wpos.xz / sim_size + 0.5;
	float h = textureLod(wave, suv, 0.0).r - 0.5;
	VERTEX.y += h * wave_height;
	wpos.y += h * wave_height;
}

void fragment() {
	vec2 p = wpos.xz;
	float U = max(length(flow), 0.0001);
	vec2 dirn = flow / U;
	vec2 v = velocity(p);

	// 1) 파문 기울기 (실제 경사)
	vec2 t = wave_texel;
	float hx = texture(wave, suv + vec2(t.x, 0.0)).r - texture(wave, suv - vec2(t.x, 0.0)).r;
	float hy = texture(wave, suv + vec2(0.0, t.y)).r - texture(wave, suv - vec2(0.0, t.y)).r;
	vec2 g = vec2(hx, hy) / (2.0 * t.x * sim_size) * wave_height;

	// 2) 흐름결 (flow map 두 위상) — 돌 주변으로 휘어 흐름
	float T = time_s * 0.4;
	float ph0 = fract(T);
	float ph1 = fract(T + 0.5);
	float w = abs(0.5 - ph0) * 2.0;
	vec2 o0 = -v * ph0 * 2.5;
	vec2 o1 = -v * ph1 * 2.5 + vec2(3.7, 1.1);
	float e = 0.06;
	float d = mix(streak(p + o0, dirn), streak(p + o1, dirn), w);
	float dx = mix(streak(p + vec2(e, 0.0) + o0, dirn), streak(p + vec2(e, 0.0) + o1, dirn), w);
	float dy = mix(streak(p + vec2(0.0, e) + o0, dirn), streak(p + vec2(0.0, e) + o1, dirn), w);
	float speed = length(v) / U;
	g += vec2(dx - d, dy - d) / e * 0.045 * (0.7 + 0.5 * speed);

	// 3) 잔물결 (반짝임용 고주파)
	vec2 q = p * 7.0 - v * time_s * 2.0;
	float f0 = gnoise(q);
	g += (vec2(gnoise(q + vec2(0.05, 0.0)), gnoise(q + vec2(0.0, 0.05))) - f0) / 0.05 * 0.012;

	vec3 nW = normalize(vec3(-g.x, 1.0, -g.y));
	vec3 viewW = normalize(CAMERA_POSITION_WORLD - wpos);

	// 굴절 + 깊이 (앞에 있는 물체는 번지지 않게)
	float surf = -VERTEX.z;
	vec3 nV = (VIEW_MATRIX * vec4(nW, 0.0)).xyz;
	vec2 ruv = SCREEN_UV + nV.xy * refract_k;
	float scene = lin_depth(ruv, INV_PROJECTION_MATRIX);
	if (scene < surf) {
		ruv = SCREEN_UV;
		scene = lin_depth(ruv, INV_PROJECTION_MATRIX);
	}
	float thick = max(scene - surf, 0.0);
	vec3 refr = textureLod(screen_tex, ruv, 0.0).rgb;

	// 흡수·산란
	vec3 tr = exp(-absorb * thick);
	vec3 col = refr * tr + scatter_col * (1.0 - tr);

	// 프레넬 반사 (하늘·천장 빛)
	float cosv = max(dot(nW, viewW), 0.0);
	float F = 0.02 + 0.98 * pow(1.0 - cosv, 5.0);
	vec3 r = reflect(-viewW, nW);
	vec3 sky = mix(vec3(0.9, 0.93, 0.95), vec3(0.45, 0.62, 0.85), clamp(r.y, 0.0, 1.0));
	float tilt = length(nW.xz);
	col = mix(col, sky, clamp(F + smoothstep(0.1, 0.55, tilt) * 0.25, 0.0, 1.0));

	// 햇빛 반짝임
	vec3 hv = normalize(normalize(sun_dir) + viewW);
	float nh = max(dot(nW, hv), 0.0);
	col += vec3(1.0, 0.97, 0.9) * (pow(nh, 900.0) * 6.0 + pow(nh, 120.0) * 0.35);

	// 거품: 바위 둘레(얕은 곳) + 물살이 빨라지는 곳 + 바위 뒤 물살 꼬리
	vec2 fq = p * 5.0 - v * time_s * 1.5;
	float fn = sfbm(fq);
	float shore = 1.0 - smoothstep(0.0, 0.07, thick);
	float foam = shore * smoothstep(0.35, 0.62, fn + shore * 0.25);
	foam += smoothstep(1.3, 1.9, speed) * smoothstep(0.5, 0.72, fn) * 0.6;
	for (int i = 0; i < 12; i++) {
		vec4 o = obst[i];
		if (o.z <= 0.0) continue;
		vec2 z = p - o.xy;
		float along = dot(z, dirn);
		float lat = abs(dot(z, vec2(-dirn.y, dirn.x)));
		if (along > 0.0)
			foam += exp(-lat / (o.z * 0.5)) * exp(-along / (o.z * 3.0)) * smoothstep(0.5, 0.7, fn) * (o.w > 0.75 ? 0.75 : 0.45);
	}
	// 손 둘레: 물이 손에 부딪혀 생기는 하얀 거품 띠
	float m0 = texture(mask, suv).r;
	vec2 mt = t * 6.0;
	float mb = (texture(mask, suv + vec2(mt.x, 0.0)).r + texture(mask, suv - vec2(mt.x, 0.0)).r
		+ texture(mask, suv + vec2(0.0, mt.y)).r + texture(mask, suv - vec2(0.0, mt.y)).r) * 0.25;
	foam += clamp(mb - m0, 0.0, 1.0) * 2.5 * (0.5 + fn);
	col = mix(col, vec3(0.93, 0.96, 0.97), clamp(foam, 0.0, 0.85));
	ALBEDO = col;
}
"""
