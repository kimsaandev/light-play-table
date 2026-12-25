extends "res://scripts/activity.gd"
## 꽃밭과 나비: 풀밭을 톡 치면 그 자리에 꽃이 활짝 피고(색마다 다른 음),
## 나비들은 꽃에 내려앉았다가 손이 다가오면 팔랑팔랑 도망간다. 나비를 직접 치면 한 바퀴 빙글.

const PETAL_COLS := [Color("#ff5e7e"), Color("#ffb627"), Color("#ffffff"), Color("#c77dff"),
	Color("#4cc9f0"), Color("#ff8fab"), Color("#f9f871")]
const NOTES := [64, 67, 69, 72, 74, 76, 79]
const MAX_FLOWERS := 36
const WING_COLS := [[Color("#ffb703"), Color("#fb8500")], [Color("#8ecae6"), Color("#219ebc")],
	[Color("#ff99c8"), Color("#e05780")], [Color("#cdb4db"), Color("#7b2cbf")], [Color("#b5e48c"), Color("#52b69a")]]

var blades := []     # 풀잎 (고정 위치, 바람에 흔들림)
var flowers := []
var flies := []      # 나비
var last_plant := {} # 터치 id -> 마지막으로 꽃 심은 위치
var chirp_t := 3.0


func _ready() -> void:
	for i in 700:
		var p := Vector2.from_angle(randf() * TAU) * sqrt(randf()) * (R - 8.0)
		blades.append({p = p, l = randf_range(10, 22), a = randf() * TAU,
			c = Color("#3fa34d").lerp(Color("#a7d676"), randf()).darkened(randf() * 0.15)})
	for i in 8:  # 처음부터 몇 송이
		_plant(Vector2.from_angle(randf() * TAU) * randf_range(80, 400), true)
	for i in 5:
		flies.append({p = Vector2.from_angle(randf() * TAU) * randf_range(50, 380), v = Vector2.ZERO,
			h = randf() * TAU, cols = WING_COLS[i % WING_COLS.size()], flap = randf() * TAU,
			target = null, rest = 0.0, flee = 0.0, spin = 0.0, s = randf_range(0.85, 1.15), seed = randf() * 100.0})


func _plant(p: Vector2, quiet := false) -> void:
	if p.length() > R - 30.0:
		return
	var ci := randi() % PETAL_COLS.size()
	flowers.append({p = p, ci = ci, n = [5, 6, 8][randi() % 3], grow = 0.0 if not quiet else 1.0,
		size = randf_range(30, 44), rot = randf() * TAU, dying = false, wilt = 1.0, wig = 0.0})
	if flowers.size() > MAX_FLOWERS:  # 오래된 꽃부터 시들어 사라짐
		for f in flowers:
			if not f.dying:
				f.dying = true
				break
	if not quiet:
		Sfx.note(NOTES[ci], -9.0)
		fx.burst(p, PETAL_COLS[ci], 10)


func touch_down(id: int, p: Vector2) -> void:
	for b in flies:
		if b.p.distance_to(p) < 70.0 * b.s and b.spin <= 0.0:
			b.spin = 1.0
			Sfx.sparkle()
			fx.burst(b.p, b.cols[0], 18)
			last_plant[id] = p
			return
	_plant(p)
	last_plant[id] = p


## 손가락을 끌면 길을 따라 꽃길
func touch_move(id: int, p: Vector2) -> void:
	if not last_plant.has(id) or last_plant[id].distance_to(p) > 75.0:
		touch_down(id, p)


func touch_up(id: int, _p: Vector2) -> void:
	last_plant.erase(id)


func _scare_points() -> Array:
	var pts := []
	for poly in hand_polys():
		pts.append(poly_center(poly))
	for id in last_plant:
		pts.append(last_plant[id])
	return pts


func tick(d: float) -> void:
	chirp_t -= d
	if chirp_t <= 0.0:
		chirp_t = randf_range(5.0, 11.0)
		Sfx.chirp()
	for f in flowers:
		f.grow = minf(1.0, f.grow + d * 1.6)
		f.wig = maxf(0.0, f.wig - d)
		if f.dying:
			f.wilt -= d * 0.8
	flowers = flowers.filter(func(f): return f.wilt > 0.0)
	# 손 영역이 덮은 꽃은 살랑
	for poly in hand_polys():
		for f in flowers:
			if Geometry2D.is_point_in_polygon(f.p, poly):
				f.wig = 1.0
	var scare := _scare_points()
	for b in flies:
		b.flap += d * (8.0 if b.rest <= 0.0 else 2.0)
		b.spin = maxf(0.0, b.spin - d * 0.9)
		b.flee = maxf(0.0, b.flee - d)
		var steer := Vector2.ZERO
		for s in scare:
			var dv: Vector2 = b.p - s
			if dv.length() < 140.0:
				steer += dv.normalized() * 900.0
				if b.rest > 0.0 or b.flee <= 0.0:
					b.flee = 1.2
				b.rest = 0.0
				b.target = null
		if b.rest > 0.0:
			b.rest -= d
			if b.target != null and is_instance_valid_flower(b.target):
				b.p = b.p.lerp(b.target.p + Vector2(0, -6), d * 4.0)
			b.v = Vector2.ZERO
			continue
		# 꽃 찾아가기
		if b.target == null and b.flee <= 0.0 and randf() < d * 0.25 and not flowers.is_empty():
			b.target = flowers[randi() % flowers.size()]
		if b.target != null:
			if not is_instance_valid_flower(b.target):
				b.target = null
			else:
				var to: Vector2 = b.target.p - b.p
				steer += to.normalized() * 160.0
				if to.length() < 14.0:
					b.rest = randf_range(2.5, 5.0)
		# 팔랑팔랑 갈지자 비행
		var wander := Vector2(sin(t * 1.3 + b.seed) + sin(t * 2.9 + b.seed * 2.0) * 0.5,
			cos(t * 1.1 + b.seed * 1.7) + cos(t * 3.3 + b.seed) * 0.5)
		steer += wander * 120.0
		if b.p.length() > R - 60.0:
			steer -= b.p.normalized() * 400.0
		b.v += steer * d
		var maxv := 260.0 if b.flee > 0.0 else 110.0
		if b.v.length() > maxv:
			b.v = b.v.normalized() * maxv
		b.v *= 1.0 - 0.8 * d
		b.p += b.v * d + Vector2(0, sin(b.flap * 0.5) * 0.6)
		if b.v.length() > 5.0:
			b.h = lerp_angle(b.h, b.v.angle() + PI / 2.0, d * 4.0)


func is_instance_valid_flower(f) -> bool:
	return flowers.has(f) and not f.dying


func _draw() -> void:
	# 풀밭: 둥근 그라데이션 + 풀잎
	var edge := Color("#4c9a2a")
	var mid := Color("#9bd56a")
	for i in 20:
		var k := i / 20.0
		draw_circle(Vector2.ZERO, R * (1.0 - k), edge.lerp(mid, pow(k, 0.8)))
	var wind := t * 1.6
	var lines := PackedVector2Array()
	var cols := PackedColorArray()
	for g in blades:
		var sway: float = sin(wind + g.p.x * 0.01 + g.p.y * 0.007) * 0.35
		var dir: Vector2 = Vector2.from_angle(g.a + sway)
		lines.append(g.p)
		lines.append(g.p + dir * g.l)
		cols.append(g.c)
	draw_multiline_colors(lines, cols, 3.0)
	# 꽃 그림자 → 꽃
	for f in flowers:
		_flower(f, true)
	for f in flowers:
		_flower(f, false)
	# 나비 그림자 → 나비
	for b in flies:
		_fly(b, true)
	for b in flies:
		_fly(b, false)
	reset_xf()


func _flower(f: Dictionary, shadow: bool) -> void:
	var g: float = ease(f.grow, -2.6) if f.grow < 1.0 else 1.0
	if f.dying:
		g *= clampf(f.wilt, 0.0, 1.0)
	if g <= 0.01:
		return
	var sz: float = f.size * g
	var rot: float = f.rot + t * 0.1 + sin(t * 9.0) * 0.15 * f.wig
	var open: float = clampf(f.grow * 1.4 - 0.2, 0.0, 1.0)
	var col: Color = PETAL_COLS[f.ci]
	if shadow:
		draw_set_transform(f.p + Vector2(6, 9), rot, Vector2.ONE)
		for i in f.n:
			ellm(Vector2.from_angle(i * TAU / f.n) * sz * 0.55, sz * 0.5, sz * 0.32, Color(0, 0.15, 0, 0.18), i * TAU / f.n)
		return
	draw_set_transform(f.p, rot, Vector2.ONE)
	# 잎 두 장
	ellm(Vector2(sz * 0.9, 0), sz * 0.45, sz * 0.18, Color("#2d8a3e"), 0.0)
	ellm(Vector2(-sz * 0.8, sz * 0.3), sz * 0.4, sz * 0.16, Color("#3a9d4a"), 2.6)
	for i in f.n:
		var a: float = i * TAU / f.n
		var c := Vector2.from_angle(a) * sz * 0.55 * (0.5 + 0.5 * open)
		ellm(c, sz * 0.5, sz * 0.32 * (0.6 + 0.4 * open), col.darkened(0.12), a)
		ellm(c * 0.92, sz * 0.4, sz * 0.24 * (0.6 + 0.4 * open), col, a)
		ellm(c * 0.7, sz * 0.18, sz * 0.08, col.lightened(0.35), a)
	draw_circle(Vector2.ZERO, sz * 0.3, Color("#ffcf33"))
	draw_circle(Vector2(-sz * 0.06, -sz * 0.06), sz * 0.16, Color("#ffe680"))
	for k in 6:
		draw_circle(Vector2.from_angle(k * TAU / 6.0) * sz * 0.18, sz * 0.04, Color("#d48a00"))


func _fly(b: Dictionary, shadow: bool) -> void:
	var s: float = b.s * (1.0 + 0.3 * sin(b.spin * PI))
	var ang: float = b.h + b.spin * TAU * 2.0
	var flap: float = absf(sin(b.flap))
	var wx := 0.25 + 0.75 * flap  # 위에서 보면 날개를 접을 때 가로로 좁아짐
	if shadow:
		var lift := 22.0 if b.rest <= 0.0 else 6.0
		draw_set_transform(b.p + Vector2(lift * 0.6, lift), ang, Vector2(wx * s, s))
		for sx in [-1.0, 1.0]:
			ellm(Vector2(sx * 22, -8), 22, 17, Color(0, 0.15, 0, 0.16), sx * 0.4)
			ellm(Vector2(sx * 17, 14), 14, 12, Color(0, 0.15, 0, 0.16), -sx * 0.3)
		return
	var c1: Color = b.cols[0]
	var c2: Color = b.cols[1]
	draw_set_transform(b.p, ang, Vector2(wx * s, s))
	for sx in [-1.0, 1.0]:
		ellm(Vector2(sx * 22, -8), 24, 18, c2, sx * 0.4)
		ellm(Vector2(sx * 22, -8), 19, 14, c1, sx * 0.4)
		draw_circle(Vector2(sx * 27, -12), 5.0, Color(1, 1, 1, 0.85))
		ellm(Vector2(sx * 17, 14), 15, 13, c2, -sx * 0.3)
		ellm(Vector2(sx * 17, 14), 11, 9, c1.lightened(0.15), -sx * 0.3)
	draw_set_transform(b.p, ang, Vector2(s, s))
	ellm(Vector2(0, 2), 5, 20, Color("#3d2b1f"), 0.0)
	draw_circle(Vector2(0, -18), 6.0, Color("#3d2b1f"))
	for sx in [-1.0, 1.0]:
		draw_line(Vector2(sx * 2, -22), Vector2(sx * 10, -36), Color("#3d2b1f"), 2.0, true)
		draw_circle(Vector2(sx * 10, -36), 3.0, Color("#3d2b1f"))
