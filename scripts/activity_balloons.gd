extends "res://scripts/activity.gd"
## 풍선 터뜨리기: 반짝이는 고무풍선·하트·금박 별 풍선이 하늘을 떠다닌다.
## 손가락으로 톡 → 펑! (고무 조각 + 색종이 + 색마다 다른 음)
## 손 전체(blob)는 풍선을 살살 밀어낸다. 12개 터뜨릴 때마다 풍선 잔치.

const COLORS := [Color("#ff4757"), Color("#ffa502"), Color("#2ed573"), Color("#1e90ff"),
	Color("#a55eea"), Color("#ff6fb5"), Color("#00d2d3"), Color("#ffd32a")]
const GOLD := Color("#ffc93c")
const NOTES := [60, 62, 64, 67, 69, 72, 74, 76]  # 5음계: 어떤 순서로 쳐도 듣기 좋음
const COUNT := 10
const PARTY_EVERY := 12

## 광택 풍선 셰이더. 쿼드 로컬 좌표 p: x -1.1..1.1, y -1.2..1.25 (풍선 반지름 = 1, 아래쪽 = +y)
const SHADER := """
shader_type canvas_item;
uniform float shape = 0.0;   // 0 둥근 풍선, 1 하트, 2 금박 별
uniform float knot_y = 1.0;
uniform float shine = 1.0;

float dot2(vec2 v) { return dot(v, v); }

float sd_heart(vec2 p) {
	p.x = abs(p.x);
	if (p.y + p.x > 1.0) return sqrt(dot2(p - vec2(0.25, 0.75))) - sqrt(2.0) / 4.0;
	return sqrt(min(dot2(p - vec2(0.0, 1.0)), dot2(p - 0.5 * max(p.x + p.y, 0.0)))) * sign(p.x - p.y);
}

float sd_star(vec2 p, float r, float rf) {
	const vec2 k1 = vec2(0.809016994375, -0.587785252292);
	const vec2 k2 = vec2(-0.809016994375, -0.587785252292);
	p.x = abs(p.x);
	p -= 2.0 * max(dot(k1, p), 0.0) * k1;
	p -= 2.0 * max(dot(k2, p), 0.0) * k2;
	p.x = abs(p.x);
	p.y -= r;
	vec2 ba = rf * vec2(-k1.y, k1.x) - vec2(0.0, 1.0);
	float h = clamp(dot(p, ba) / dot(ba, ba), 0.0, r);
	return length(p - ba * h) * sign(p.y * ba.x - p.x * ba.y);
}

float body(vec2 p) {
	if (shape < 0.5) {
		float rx = 0.86 * (1.0 - 0.13 * clamp(p.y, 0.0, 1.0));
		return (length(vec2(p.x / rx, p.y)) - 1.0) * 0.8;
	} else if (shape < 1.5) {
		return sd_heart(vec2(p.x, 1.0 - p.y) * 0.6) / 0.6;
	}
	return sd_star(vec2(p.x, -(p.y + 0.08)), 1.0, 0.52) - 0.1;
}

float hgt(vec2 p) {
	float th = shape > 1.5 ? 0.35 : 0.7;
	float s = clamp(-body(p) / th, 0.0, 1.0);
	return sqrt(1.0 - (1.0 - s) * (1.0 - s)) * th;
}

vec2 rot(vec2 v, float a) { return vec2(cos(a) * v.x - sin(a) * v.y, sin(a) * v.x + cos(a) * v.y); }

void fragment() {
	vec2 p = vec2((UV.x - 0.5) * 2.2, -1.2 + UV.y * 2.45);
	vec3 base = COLOR.rgb;
	float d = body(p);
	float aa = fwidth(d) + 0.003;
	float a = 1.0 - smoothstep(-aa, aa, d);

	// 매듭
	vec2 kp = p - vec2(0.0, knot_y - 0.02);
	float knot = max(abs(kp.x) - (0.035 + kp.y * 0.45), abs(kp.y - 0.08) - 0.08);
	float ka = 1.0 - smoothstep(-aa, aa, knot);

	float e = 0.008;
	vec3 n = normalize(vec3(-(hgt(p + vec2(e, 0.0)) - hgt(p - vec2(e, 0.0))) / (2.0 * e),
		-(hgt(p + vec2(0.0, e)) - hgt(p - vec2(0.0, e))) / (2.0 * e), 1.0));
	vec3 L = normalize(vec3(-0.5, -0.7, 0.62));
	float diff = max(dot(n, L), 0.0);
	float rim = pow(1.0 - n.z, 1.8);
	vec3 R = reflect(-L, n);
	float spec = pow(max(R.z, 0.0), 50.0);
	vec3 col;
	if (shape > 1.5) {
		// 금박: 어두운 골과 강한 반사
		float bands = 0.5 + 0.5 * sin((p.x * 2.0 - p.y * 3.0) * 3.0 + n.x * 6.0);
		col = base * (0.3 + 1.1 * pow(diff, 1.4)) + vec3(1.0, 0.95, 0.8) * (spec * 1.2 + bands * 0.12 * diff);
		col = mix(col, base * 0.45, rim * 0.6);
	} else {
		col = base * (0.5 + 0.62 * diff);
		col = mix(col, base * base * 0.75, rim * 0.55);              // 가장자리는 진하게
		float glow = smoothstep(1.0, 0.0, length(p - vec2(0.18, 0.4)));
		col += base * glow * 0.28 * (1.0 - rim);                      // 빛이 고무를 통과해 아래쪽이 은은히 밝음
		col += vec3(1.0) * spec * 0.5;
	}
	// 창문 모양 하이라이트 + 작은 점 + 아래쪽 반사
	float win = smoothstep(1.0, 0.55, length(rot(p - vec2(-0.36, -0.46), -0.6) / vec2(0.11, 0.24)));
	float dotl = smoothstep(1.0, 0.4, length((p - vec2(-0.12, -0.76)) / 0.055));
	float low = smoothstep(1.0, 0.2, length(rot(p - vec2(0.42, 0.42), 0.7) / vec2(0.06, 0.26)));
	col += vec3(1.0) * (win * 0.85 + dotl * 0.7) * shine + vec3(1.0) * low * 0.18;

	vec3 kc = base * 0.62;
	float oa = max(a, ka);
	vec3 rgb = mix(kc, col, a / max(oa, 1e-4));
	COLOR = vec4(rgb, oa * (shape > 1.5 ? 1.0 : 0.96));
}
"""

var balloons := []
var shards := []   # 터진 고무 조각
var rings := []    # 터질 때 퍼지는 빛 고리
var clouds := []
var pops := 0
var layer: Node2D  # 풍선 스프라이트들
var top: Node2D    # 조각·고리 (풍선 위)
var tex: ImageTexture
var shader: Shader


func _ready() -> void:
	var img := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	img.fill(Color.WHITE)
	tex = ImageTexture.create_from_image(img)
	shader = Shader.new()
	shader.code = SHADER
	layer = Node2D.new()
	add_child(layer)
	top = Node2D.new()
	add_child(top)
	top.draw.connect(_draw_top)
	for i in 7:
		clouds.append({a = randf() * TAU, d = randf_range(120, 400), s = randf_range(0.7, 1.4),
			sp = randf_range(0.015, 0.035) * (1 if randf() < 0.5 else -1)})
	for i in COUNT:
		var b := _make_balloon()
		_spawn(b, true)
		balloons.append(b)


func _make_balloon() -> Dictionary:
	var spr := Sprite2D.new()
	spr.texture = tex
	var m := ShaderMaterial.new()
	m.shader = shader
	spr.material = m
	layer.add_child(spr)
	return {spr = spr, mat = m}


func _spawn(b: Dictionary, initial := false, extra := false) -> void:
	var roll := randf()
	var shape := 2 if roll < 0.08 else (1 if roll < 0.28 else 0)
	var ci := randi() % COLORS.size()
	var dir := Vector2.from_angle(randf() * TAU)
	b.merge({
		p = dir * sqrt(randf()) * 330.0 if initial else dir * 560.0,
		v = Vector2.from_angle(randf() * TAU) * 25.0 if initial else -dir * randf_range(70, 110) + dir.orthogonal() * randf_range(-30, 30),
		r = randf_range(56.0, 70.0) * (1.15 if shape == 2 else 1.0),
		ci = ci, col = GOLD if shape == 2 else COLORS[ci], shape = shape,
		grow = 1.0, ph = randf() * TAU, alive = true, wait = 0.0,
		entering = not initial, wob = 0.0, extra = extra,
	}, true)
	b.mat.set_shader_parameter("shape", float(shape))
	b.mat.set_shader_parameter("knot_y", 0.42 if shape == 2 else 1.0)
	b.spr.self_modulate = b.col
	b.spr.visible = true


func tick(d: float) -> void:
	for c in clouds:
		c.a += c.sp * d
	var hands := hand_polys()
	var live := balloons.filter(func(b): return b.alive)
	# 풍선끼리 살짝 밀어내기
	for i in live.size():
		for j in range(i + 1, live.size()):
			var a: Dictionary = live[i]
			var b: Dictionary = live[j]
			var dv: Vector2 = b.p - a.p
			var dist := dv.length()
			var need: float = (a.r + b.r) * 0.92
			if dist < need and dist > 0.01:
				var push := dv / dist * (need - dist) * 2.5
				a.v -= push
				b.v += push
	for b in balloons:
		if not b.alive:
			b.wait -= d
			if b.wait <= 0.0:
				if b.extra:
					b.spr.queue_free()
					b.dead = true
				else:
					_spawn(b)
			continue
		# 둥실둥실: 느린 바람 + 위아래 출렁
		b.v += Vector2.from_angle(t * 0.35 + b.ph * 3.0) * 14.0 * d
		for poly in hands:
			var c := poly_center(poly)
			if Geometry2D.is_point_in_polygon(b.p, poly) or b.p.distance_to(c) < b.r + 60.0:
				b.v += (b.p - c).normalized() * 900.0 * d
				b.wob = maxf(b.wob, 0.5)
		b.v *= 1.0 - 0.6 * d
		if b.v.length() < 18.0:
			b.v = b.v.normalized() * 18.0 if b.v.length() > 0.1 else Vector2.RIGHT.rotated(b.ph) * 18.0
		b.p += b.v * d
		var lim: float = 455.0 - b.r
		if b.entering:
			if b.p.length() < lim:
				b.entering = false
		elif b.p.length() > lim:
			var n: Vector2 = b.p.normalized()
			b.p = n * lim
			b.v = b.v.bounce(n) * 0.8
			b.wob = 0.35
		b.wob = maxf(0.0, b.wob - d * 1.5)
		_place(b)
	balloons = balloons.filter(func(b): return not b.get("dead", false))
	for s in shards:
		s.life -= d
		s.p += s.v * d
		s.v *= 1.0 - 3.0 * d
		s.rot += s.av * d
	shards = shards.filter(func(s): return s.life > 0.0)
	for r in rings:
		r.life -= d
	rings = rings.filter(func(r): return r.life > 0.0)
	top.queue_redraw()


func _ang(b: Dictionary) -> float:
	return upright(b.p) + sin(t * 1.4 + b.ph) * 0.1


func _place(b: Dictionary) -> void:
	var r: float = b.r
	var bob := sin(t * 2.2 + b.ph)
	var w: float = sin(t * 18.0) * b.wob * 0.12
	var sx: float = r * 2.2 / 8.0 * (1.0 + 0.02 * bob + w)
	var sy: float = r * 2.45 / 8.0 * (1.0 - 0.02 * bob - w)
	var ang := _ang(b)
	b.spr.position = b.p + Vector2(0, 0.025 * r).rotated(ang)
	b.spr.rotation = ang
	b.spr.scale = Vector2(sx, sy)


## 손가락이 스치기만 해도 터지게 (웹캠은 '닿음'을 모르므로)
func touch_move(id: int, p: Vector2) -> void:
	touch_down(id, p)


func touch_down(_id: int, p: Vector2) -> void:
	var best = null
	var bd := INF
	for b in balloons:
		if not b.alive or b.entering:
			continue
		var dd: float = b.p.distance_to(p)
		if dd < b.r * 1.3 and dd < bd:  # 아기 손가락을 위해 판정은 넉넉하게
			best = b
			bd = dd
	if best != null:
		_pop(best)


func _pop(b: Dictionary) -> void:
	b.alive = false
	b.spr.visible = false
	b.wait = randf_range(0.8, 1.8)
	var col: Color = b.col
	for k in 9:
		var pts := PackedVector2Array()
		var n := 5
		var sz := randf_range(7.0, 15.0)
		for i in n:
			pts.append(Vector2.from_angle(i * TAU / n + randf_range(-0.4, 0.4)) * sz * randf_range(0.5, 1.2))
		var dir := Vector2.from_angle(randf() * TAU)
		shards.append({p = b.p + dir * b.r * 0.6, v = dir * randf_range(250, 520), rot = randf() * TAU,
			av = randf_range(-12, 12), pts = pts, col = col.darkened(randf_range(0.0, 0.2)), life = 0.7})
	rings.append({p = b.p, r = b.r, life = 0.35, col = col})
	fx.burst(b.p, col, 26)
	fx.burst(b.p, Color.WHITE, 8)
	Sfx.pop()
	Sfx.note(NOTES[b.ci], -8.0)
	if b.shape == 2:
		Sfx.chime()
		for c in COLORS:
			fx.burst(b.p, c, 10)
	pops += 1
	if pops % PARTY_EVERY == 0:
		_party()


## 풍선 잔치: 사방에서 풍선이 몰려옴
func _party() -> void:
	Sfx.chime()
	for i in 6:
		var b := _make_balloon()
		_spawn(b, false, true)
		b.p = Vector2.from_angle(i * TAU / 6.0 + randf() * 0.3) * 560.0
		b.v = -b.p.normalized() * randf_range(90, 130)
		b.wait = 0.0
		balloons.append(b)
		get_tree().create_timer(i * 0.12).timeout.connect(Sfx.squeak)


func _draw() -> void:
	# 하늘: 가장자리는 진하고 가운데는 환한 둥근 그라데이션
	var edge := Color("#69bdf0")
	var mid := Color("#dff4ff")
	var steps := 28
	for i in steps:
		var k := float(i) / steps
		draw_circle(Vector2.ZERO, R * (1.0 - k), edge.lerp(mid, pow(k, 0.7)))
	# 구름 (아래쪽 그림자 + 흰 몽글몽글)
	for c in clouds:
		var cp: Vector2 = Vector2.from_angle(c.a) * c.d
		draw_set_transform(cp, upright(cp), Vector2.ONE * c.s)
		for k in [Vector2(-38, 8), Vector2(-12, -8), Vector2(18, -12), Vector2(42, 6), Vector2(4, 12)]:
			draw_circle(k + Vector2(0, 7), 27, Color(0.78, 0.88, 0.98, 0.7))
		for k in [Vector2(-38, 8), Vector2(-12, -8), Vector2(18, -12), Vector2(42, 6), Vector2(4, 12)]:
			draw_circle(k, 26, Color(1, 1, 1, 0.92))
	reset_xf()
	# 그림자 (테이블 위로 떠 있는 느낌)
	for b in balloons:
		if not b.alive:
			continue
		var sp: Vector2 = b.p * 1.03 + Vector2(12, 20)
		ell(sp, b.r * 0.82, b.r * 0.9, Color(0.05, 0.2, 0.4, 0.08), _ang(b))
		ell(sp, b.r * 0.66, b.r * 0.74, Color(0.05, 0.2, 0.4, 0.08), _ang(b))
	# 끈
	for b in balloons:
		if not b.alive:
			continue
		var r: float = b.r
		var ky: float = (0.42 if b.shape == 2 else 1.0) * r + 0.14 * r
		draw_set_transform(b.p, _ang(b), Vector2.ONE)
		var pts := PackedVector2Array()
		for k in 14:
			var u := k / 13.0
			pts.append(Vector2(sin(u * 5.0 + t * 2.5 + b.ph) * 7.0 * u + 4.0 * sin(t + b.ph) * u, ky + u * 110.0))
		draw_polyline(pts, Color(0.3, 0.4, 0.55, 0.35), 4.0, true)
		draw_polyline(pts, Color(1, 1, 1, 0.95), 2.0, true)
	reset_xf()


func _draw_top() -> void:
	for r in rings:
		var k: float = 1.0 - r.life / 0.35
		var col: Color = Color.WHITE
		col.a = (1.0 - k) * 0.8
		top.draw_arc(r.p, r.r * (0.8 + k * 1.2), 0.0, TAU, 48, col, 10.0 * (1.0 - k) + 1.0, true)
		# 펑! 별 모양 섬광
		var star := PackedVector2Array()
		for i in 16:
			var rr: float = r.r * (0.4 + k * 0.9) * (1.0 if i % 2 == 0 else 0.45)
			star.append(r.p + Vector2.from_angle(i * TAU / 16.0 + 0.2) * rr)
		var sc := Color(1, 1, 0.85, (1.0 - k) * 0.7)
		top.draw_colored_polygon(star, sc)
	for s in shards:
		var a: float = clampf(s.life / 0.3, 0.0, 1.0)
		top.draw_set_transform(s.p, s.rot, Vector2.ONE)
		var c: Color = s.col
		c.a = a
		top.draw_colored_polygon(s.pts, c)
	top.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
