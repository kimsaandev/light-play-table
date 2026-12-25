extends "res://scripts/activity_animals.gd"
## 까꿍 숨바꼭질: 수북한 낙엽 밑에 동물 친구 3마리가 숨어 있다.
## 손으로 낙엽을 쓸어내면 "까꿍!" 하고 나와서 울음소리를 낸다. 다 찾으면 바람이 불어 다시 숨바꼭질.
## (동물 얼굴 그림·이름은 동물 친구들 놀이 것을 그대로 씀)

const LEAF_COLS := [Color("#e76f51"), Color("#f4a261"), Color("#e9c46a"), Color("#d62828"),
	Color("#bc6c25"), Color("#8ab17d"), Color("#f77f00")]
const HIDE := 3
const LEAVES := 170
const PUSH_R := 85.0

var leaves := []
var spots := []           # {a, p, found, pop, label, show}
var pushers := {}         # 터치 id -> 위치
var rustle_cd := 0.0
var next_round := -1.0    # 다 찾은 뒤 다음 판까지 남은 시간
var leaf_shape := PackedVector2Array()


func _ready() -> void:
	for i in 24:
		var a := i * TAU / 24.0
		var s := sin(a)
		leaf_shape.append(Vector2(cos(a), s * pow(absf(s), 0.8)))
	for i in LEAVES:
		leaves.append({p = Vector2.ZERO, v = Vector2.ZERO, rot = randf() * TAU, av = 0.0,
			L = randf_range(26, 40), col = LEAF_COLS[randi() % LEAF_COLS.size()].darkened(randf() * 0.15),
			tgt = Vector2.ZERO, fly = 0.0})
	_new_round(true)


func _new_round(initial := false) -> void:
	var pool := ANIMALS.duplicate()
	pool.shuffle()
	spots.clear()
	var a0 := randf() * TAU
	for i in HIDE:
		var p := Vector2.from_angle(a0 + i * TAU / HIDE + randf_range(-0.4, 0.4)) * randf_range(170, 320)
		spots.append({a = pool[i], p = p, found = false, pop = 0.0, label = 0.0,
			show = 0.0 if not initial else 1.0})
	# 낙엽 절반은 숨은 곳 위에 수북이, 나머지는 여기저기
	for i in leaves.size():
		var l: Dictionary = leaves[i]
		var tgt: Vector2
		if i < leaves.size() * 0.55:
			tgt = spots[i % HIDE].p + Vector2.from_angle(randf() * TAU) * sqrt(randf()) * 95.0
		else:
			tgt = Vector2.from_angle(randf() * TAU) * sqrt(randf()) * (R - 40.0)
		l.tgt = tgt
		if initial:
			l.p = tgt
			l.fly = 0.0
		else:
			l.fly = randf_range(0.0, 0.6)  # 출발 지연 (바람에 차례로 날아옴)
			l.from = l.p
			l.ft = 0.0
	next_round = -1.0
	if not initial:
		Sfx.whoosh()


func touch_down(id: int, p: Vector2) -> void:
	pushers[id] = p
	for s in spots:  # 찾은 친구를 다시 누르면 또 울음
		if s.found and s.p.distance_to(p) < 80.0 and s.pop < 0.5:
			s.pop = 1.0
			s.label = 2.5
			Sfx.animal(s.a.id)


func touch_move(id: int, p: Vector2) -> void:
	pushers[id] = p


func touch_up(id: int, _p: Vector2) -> void:
	pushers.erase(id)


func tick(d: float) -> void:
	rustle_cd -= d
	var moving := 0.0
	var hands := hand_polys()
	for l in leaves:
		if l.has("from"):  # 바람 타고 날아오는 중
			if l.fly > 0.0:
				l.fly -= d
				continue
			l.ft += d / 1.1
			var k: float = clampf(l.ft, 0.0, 1.0)
			var e := ease(k, -2.0)
			var arc: Vector2 = (l.tgt - l.from).orthogonal().normalized() * sin(k * PI) * 60.0
			l.p = l.from.lerp(l.tgt, e) + arc
			l.rot += d * 6.0 * (1.0 - k)
			if k >= 1.0:
				l.erase("from")
				l.v = Vector2.ZERO
			continue
		for id in pushers:
			var dv: Vector2 = l.p - pushers[id]
			var dist := dv.length()
			if dist < PUSH_R:
				l.v += dv / maxf(dist, 1.0) * (PUSH_R - dist) * 40.0 * d
		for poly in hands:
			var c := poly_center(poly)
			if Geometry2D.is_point_in_polygon(l.p, poly) or l.p.distance_to(c) < 70.0:
				l.v += (l.p - c).normalized() * 2200.0 * d
		l.v *= maxf(0.0, 1.0 - 4.0 * d)
		l.p += l.v * d
		l.rot += l.v.length() * 0.004 * d * (1.0 if int(l.L) % 2 == 0 else -1.0) * 10.0
		if l.p.length() > R - 22.0:
			var n: Vector2 = l.p.normalized()
			l.p = n * (R - 22.0)
			l.v = l.v.bounce(n) * 0.4
		moving += l.v.length()
	if moving > 2500.0 and rustle_cd <= 0.0:
		rustle_cd = 0.3
		Sfx.rustle()
	# 숨은 친구 찾았나? (근처 낙엽이 거의 없으면 까꿍)
	var all_found := true
	for s in spots:
		s.show = minf(1.0, s.show + d * 0.5)
		s.pop = maxf(0.0, s.pop - d * 1.4)
		s.label = maxf(0.0, s.label - d)
		if not s.found and s.show >= 1.0:
			var cover := 0
			for l in leaves:
				if not l.has("from") and l.p.distance_to(s.p) < 58.0:
					cover += 1
			if cover <= 1:
				s.found = true
				s.pop = 1.0
				s.label = 3.0
				Sfx.animal(s.a.id)
				Sfx.chime()
				fx.burst(s.p, s.a.bg.darkened(0.2), 30)
		all_found = all_found and s.found
	if all_found and next_round < 0.0:
		next_round = 4.0
	if next_round >= 0.0:
		next_round -= d
		if next_round < 0.0:
			for l in leaves:
				l.from = l.p
			_new_round()


func _draw() -> void:
	# 숲 바닥
	var edge := Color("#6b8f3a")
	var mid := Color("#b5c97a")
	for i in 18:
		var k := i / 18.0
		draw_circle(Vector2.ZERO, R * (1.0 - k), edge.lerp(mid, pow(k, 0.8)))
	# 아직 못 찾은 친구들은 낙엽 아래
	for s in spots:
		if not s.found and s.show >= 1.0:
			_animal(s)
	reset_xf()
	# 낙엽 (그림자 → 잎)
	for l in leaves:
		var lift := 4.0 + minf(l.v.length() * 0.03, 14.0)
		draw_set_transform(l.p + Vector2(lift * 0.6, lift), l.rot, Vector2(l.L, l.L * 0.55))
		draw_colored_polygon(leaf_shape, Color(0.1, 0.12, 0, 0.18))
	for l in leaves:
		draw_set_transform(l.p, l.rot, Vector2(l.L, l.L * 0.55))
		draw_colored_polygon(leaf_shape, l.col)
		draw_set_transform(l.p, l.rot, Vector2.ONE)
		var c: Color = l.col.darkened(0.3)
		draw_line(Vector2(-l.L * 1.15, 0), Vector2(l.L * 0.85, 0), c, 2.0, true)
		for k in [-0.4, 0.1, 0.5]:
			var x: float = l.L * k
			draw_line(Vector2(x, 0), Vector2(x + l.L * 0.25, -l.L * 0.25), c, 1.5, true)
			draw_line(Vector2(x, 0), Vector2(x + l.L * 0.25, l.L * 0.25), c, 1.5, true)
	# 찾은 친구는 낙엽 위로 쏙
	for s in spots:
		if s.found:
			_animal(s)
	reset_xf()
	# 이름표 (낙엽 위)
	for s in spots:
		if s.label > 0.0:
			draw_set_transform(s.p, upright(s.p), Vector2.ONE)
			var col := Color("#333333")
			col.a = clampf(s.label, 0.0, 1.0)
			text_c(Vector2(0, 112), "까꿍! %s  %s!" % [s.a.name, s.a.say], 32, col)
	reset_xf()


func _animal(s: Dictionary) -> void:
	var k: float = 1.0 - s.pop
	var hop: float = sin(k * PI * 2.0) * s.pop * 0.35 if s.pop > 0.0 else 0.0
	var sc: float = 0.72 * (1.0 + hop + 0.03 * sin(t * 2.0 + s.p.x))
	var ang: float = upright(s.p) + (sin(t * 3.0) * 0.08 if s.found else 0.0)
	draw_set_transform(s.p, ang, Vector2.ONE * sc)
	draw_circle(Vector2(0, 10), 92, Color(0, 0, 0, 0.12))
	draw_circle(Vector2.ZERO, 92, s.a.bg)
	draw_arc(Vector2.ZERO, 92, 0.0, TAU, 48, Color.WHITE, 7.0, true)
	call("_face_" + s.a.id)
