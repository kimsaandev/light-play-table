extends "res://scripts/activity.gd"
## 빛 물감 놀이: 손가락이 지나간 자리에 무지개빛 물감 선이 빛나며 그려지고 천천히 사라진다.
## 톡 치면 반짝 별 도장. 손 전체(blob)는 커다란 빛 붓. 그리는 위치(테이블 둘레 방향)에 따라 음이 바뀐다.

const LIFE := 7.0         # 선이 사라지기까지 (초)
const STEP := 7.0         # 점 간격
const SCALE := [60, 62, 64, 67, 69, 72, 74, 76, 79, 81]
const MAX_PTS := 260

var strokes := []         # {pts, times, hue0, w}
var cur := {}             # 터치 id -> stroke
var stamps := []          # 별 도장
var sky := []             # 배경 별
var dist_acc := {}        # 터치 id -> 지난 음 이후 이동 거리
var down_at := {}         # 터치 id -> {p, t}
var hand_stroke := {}     # 손 영역 순번 -> stroke


func _ready() -> void:
	for i in 90:
		sky.append({p = Vector2.from_angle(randf() * TAU) * sqrt(randf()) * (R - 10.0),
			s = randf_range(1.0, 3.0), ph = randf() * TAU})


func _new_stroke(p: Vector2, w := 22.0) -> Dictionary:
	var s := {pts = PackedVector2Array([p]), times = PackedFloat32Array([t]), hue0 = fmod(t * 0.07, 1.0), w = w}
	strokes.append(s)
	return s


func _add(s: Dictionary, p: Vector2) -> bool:
	var last: Vector2 = s.pts[s.pts.size() - 1]
	if last.distance_to(p) < STEP:
		return false
	# 빠르게 움직여도 선이 끊기지 않게 사이를 채움
	var n := int(last.distance_to(p) / STEP)
	for k in range(1, n + 1):
		s.pts.append(last.lerp(p, float(k) / n))
		s.times.append(t)
	if s.pts.size() > MAX_PTS:  # 너무 긴 선은 새 선으로 이어서
		return true
	return false


func _tone(p: Vector2) -> void:
	var a := fposmod(p.angle(), TAU) / TAU
	Sfx.note(SCALE[int(a * SCALE.size()) % SCALE.size()], -14.0)


func touch_down(id: int, p: Vector2) -> void:
	cur[id] = _new_stroke(p)
	dist_acc[id] = 0.0
	down_at[id] = {p = p, t = t}
	_tone(p)


func touch_move(id: int, p: Vector2) -> void:
	if not cur.has(id):
		touch_down(id, p)
		return
	var s: Dictionary = cur[id]
	var last: Vector2 = s.pts[s.pts.size() - 1]
	dist_acc[id] += last.distance_to(p)
	if _add(s, p):
		cur[id] = _new_stroke(p)
		cur[id].hue0 = s.hue0 + s.pts.size() * 0.004
	if dist_acc[id] > 70.0:
		dist_acc[id] = 0.0
		_tone(p)


func touch_up(id: int, p: Vector2) -> void:
	# 거의 안 움직이고 뗐으면 = 톡 → 별 도장
	if down_at.has(id) and down_at[id].p.distance_to(p) < 25.0 and t - down_at[id].t < 0.6:
		_stamp(p)
	cur.erase(id)
	dist_acc.erase(id)
	down_at.erase(id)


func _stamp(p: Vector2) -> void:
	var col := Color.from_hsv(randf(), 0.7, 1.0)
	stamps.append({p = p, col = col, t0 = t, rot = randf() * TAU})
	fx.burst(p, col, 16)
	Sfx.sparkle()


func tick(_d: float) -> void:
	# 손 영역: 손마다 하나의 굵은 빛 붓
	var hands := hand_polys()
	for i in hands.size():
		var c := poly_center(hands[i])
		if not hand_stroke.has(i):
			hand_stroke[i] = _new_stroke(c, 46.0)
		elif _add(hand_stroke[i], c):
			hand_stroke[i] = _new_stroke(c, 46.0)
	for i in hand_stroke.keys():
		if i >= hands.size():
			hand_stroke.erase(i)
	# 다 사라진 선 / 도장 정리
	strokes = strokes.filter(func(s): return t - s.times[s.times.size() - 1] < LIFE or cur.values().has(s))
	stamps = stamps.filter(func(s): return t - s.t0 < LIFE * 0.6)


func _draw() -> void:
	# 밤하늘
	var edge := Color("#0b1033")
	var mid := Color("#1d2a6b")
	for i in 16:
		var k := i / 16.0
		draw_circle(Vector2.ZERO, R * (1.0 - k), edge.lerp(mid, k))
	for s in sky:
		var a: float = 0.35 + 0.35 * sin(t * 1.5 + s.ph)
		draw_circle(s.p, s.s, Color(1, 1, 1, a))
	# 빛 물감 선: 넓고 옅은 빛 → 진한 색 → 하얀 심
	for pass_i in 3:
		for s in strokes:
			var n: int = s.pts.size()
			if n < 2:
				if pass_i == 1:
					var a0: float = _alpha(s.times[0])
					draw_circle(s.pts[0], s.w * 0.5, Color.from_hsv(s.hue0, 0.75, 1.0, a0))
				continue
			var cols := PackedColorArray()
			cols.resize(n)
			for k in n:
				var a: float = _alpha(s.times[k])
				var hue: float = fmod(s.hue0 + k * 0.004, 1.0)
				match pass_i:
					0: cols[k] = Color.from_hsv(hue, 0.8, 1.0, a * 0.18)
					1: cols[k] = Color.from_hsv(hue, 0.72, 1.0, a)
					2: cols[k] = Color(1, 1, 1, a * 0.75)
			var w: float = s.w * [2.6, 1.0, 0.3][pass_i]
			draw_polyline_colors(s.pts, cols, w, true)
			# 둥근 끝
			draw_circle(s.pts[0], w * 0.5, cols[0])
			draw_circle(s.pts[n - 1], w * 0.5, cols[n - 1])
	# 별 도장
	for st in stamps:
		var age: float = t - st.t0
		var g: float = minf(1.0, age * 5.0)
		var a := clampf(1.0 - age / (LIFE * 0.6), 0.0, 1.0)
		var sz: float = 40.0 * ease(g, -2.5) * (1.0 + 0.08 * sin(t * 6.0))
		var pts := PackedVector2Array()
		for i in 10:
			pts.append(st.p + Vector2.from_angle(st.rot + i * TAU / 10.0 - PI / 2.0) * (sz if i % 2 == 0 else sz * 0.45))
		var glow: Color = st.col
		glow.a = a * 0.25
		draw_circle(st.p, sz * 1.5, glow)
		var c: Color = st.col
		c.a = a
		draw_colored_polygon(pts, c)
		draw_circle(st.p, sz * 0.18, Color(1, 1, 1, a * 0.9))


func _alpha(born: float) -> float:
	var age := t - born
	if age < LIFE * 0.6:
		return 1.0
	return clampf(1.0 - (age - LIFE * 0.6) / (LIFE * 0.4), 0.0, 1.0)
