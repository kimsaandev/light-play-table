extends RefCounted
## 시냇물 놀이: 파문 시뮬레이션 셰이더 (화면 렌더링은 shaders3d.gd)

## 파문 시뮬레이션 (파동 방정식). R = 현재 높이+0.5, G = 이전 높이+0.5
## 두 개의 SubViewport가 번갈아 서로를 읽는 핑퐁 구조
const SIM := """
shader_type canvas_item;
render_mode blend_disabled;
uniform sampler2D prev : filter_nearest, repeat_disable;
uniform vec2 texel = vec2(0.001953125);
uniform bool init = false;
uniform vec4 drops[16];   // xy = uv, z = 반지름(uv), w = 세기
uniform vec4 walls[8];    // xy = uv, z = 반지름(uv)  돌: 파문이 부딪혀 반사
uniform float damping = 0.988;
uniform sampler2D mask_a : filter_linear, repeat_disable;   // 손·물체 영역 (번갈아 갱신되는 두 장)
uniform sampler2D mask_b : filter_linear, repeat_disable;
uniform float motion_gain = 0.035;
void fragment() {
	if (init) {
		COLOR = vec4(0.5, 0.5, 0.0, 1.0);
	} else {
		vec2 uv = UV;
		vec4 c = texture(prev, uv);
		float h = c.r - 0.5;
		float hp = c.g - 0.5;
		float n = texture(prev, uv + vec2(texel.x, 0.0)).r + texture(prev, uv - vec2(texel.x, 0.0)).r
			+ texture(prev, uv + vec2(0.0, texel.y)).r + texture(prev, uv - vec2(0.0, texel.y)).r - 2.0;
		float nh = (n * 0.5 - hp) * damping;
		for (int i = 0; i < 16; i++) {
			vec4 d = drops[i];
			if (d.w == 0.0) continue;
			float dist = distance(uv, d.xy);
			if (dist < d.z) nh += d.w * 0.5 * (1.0 + cos(3.14159 * dist / d.z)) * 0.06;
		}
		for (int i = 0; i < 8; i++) {
			vec4 w = walls[i];
			if (w.z <= 0.0) continue;
			if (distance(uv, w.xy) < w.z) nh = 0.0;
		}
		// 손이 움직인 곳(두 마스크의 차이)에서 물결이 일고, 손이 머문 곳은 물이 눌려 잔잔해짐
		float ma = texture(mask_a, uv).r;
		float mb = texture(mask_b, uv).r;
		nh += (ma - mb) * motion_gain;
		nh *= 1.0 - 0.55 * min(ma, mb);
		if (distance(uv, vec2(0.5)) > 0.49) nh *= 0.5;  // 테이블 밖은 흡수
		COLOR = vec4(nh + 0.5, h + 0.5, 0.0, 1.0);
	}
}
"""
