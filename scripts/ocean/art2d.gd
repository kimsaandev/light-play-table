extends RefCounted
## 바다 친구들 2D 스티커 그림 (오리지널 디자인, 흰 테두리 스티커 스타일)
## 모든 함수는 ci(CanvasItem)의 현재 변환 기준 로컬 좌표에 그림.
## 옆모습 캐릭터(상어·복어)는 +x 쪽을 바라보게, 정면 캐릭터는 위(-y)가 머리.

const OUT := Color(1, 1, 1)          # 스티커 테두리
const LINE := Color(0.12, 0.1, 0.18) # 눈동자·입
const CHEEK := Color(1.0, 0.45, 0.6, 0.6)
const W := 7.0                       # 테두리 두께


static func ell(c: Vector2, rx: float, ry: float, rot := 0.0, n := 40) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in n:
		var a := i * TAU / n
		pts.append(c + Vector2(cos(a) * rx, sin(a) * ry).rotated(rot))
	return pts


static func grow(pts: PackedVector2Array, w: float) -> PackedVector2Array:
	var g := Geometry2D.offset_polygon(pts, w, Geometry2D.JOIN_ROUND)
	return g[0] if g.size() > 0 else pts


## 테두리 있는 도형 (흰 테두리 → 색)
static func blob(ci: CanvasItem, pts: PackedVector2Array, col: Color, outline := true, w := W) -> void:
	if outline:
		ci.draw_colored_polygon(grow(pts, w), OUT)
	ci.draw_colored_polygon(pts, col)


static func eye(ci: CanvasItem, p: Vector2, r: float, look := Vector2(0.25, 0.0)) -> void:
	ci.draw_circle(p, r, Color.WHITE)
	ci.draw_circle(p + look * r, r * 0.62, LINE)
	ci.draw_circle(p + look * r + Vector2(-r * 0.22, -r * 0.25), r * 0.22, Color.WHITE)


static func smile(ci: CanvasItem, p: Vector2, r: float, w := 3.5) -> void:
	ci.draw_arc(p, r, 0.25, PI - 0.25, 12, LINE, w, true)


# ---------------------------------------------------------------- 아기 상어 (옆모습, +x 방향)
## tail: 꼬리 흔들림(라디안)
static func shark(ci: CanvasItem, col: Color, tail: float, mouth_open := 0.0) -> void:
	var dark := col.darkened(0.18)
	var belly := col.lerp(Color(1, 0.98, 0.92), 0.75)
	# 꼬리 (몸 뒤 -x, 흔들림)
	var tp := Vector2(-62, 0)
	var t1 := PackedVector2Array([tp + Vector2(0, -12), tp + Vector2(-48, -46), tp + Vector2(-34, 0), tp + Vector2(-44, 38), tp + Vector2(0, 12)])
	var tx := Transform2D(tail, Vector2.ZERO)
	var tail_pts := PackedVector2Array()
	for p in t1:
		tail_pts.append(tp + tx * (p - tp))
	blob(ci, tail_pts, col)
	# 등지느러미, 가슴지느러미
	blob(ci, PackedVector2Array([Vector2(-18, -38), Vector2(6, -84), Vector2(28, -40)]), col)
	# 몸통
	var body := ell(Vector2.ZERO, 78, 50)
	blob(ci, body, col)
	ci.draw_colored_polygon(ell(Vector2(14, 16), 58, 27), belly)
	blob(ci, PackedVector2Array([Vector2(-4, 28), Vector2(-30, 58), Vector2(16, 34)]), dark)
	# 아가미 줄
	for i in 3:
		ci.draw_arc(Vector2(-14 - i * 9, 0), 14, -0.9, 0.9, 8, dark, 3.0, true)
	# 얼굴
	eye(ci, Vector2(40, -12), 15)
	ci.draw_circle(Vector2(52, 12), 8, CHEEK)
	if mouth_open > 0.0:
		ci.draw_colored_polygon(ell(Vector2(60, 20), 9, 4 + mouth_open * 6), LINE)
	else:
		smile(ci, Vector2(60, 14), 8)


# ---------------------------------------------------------------- 돌고래 (옆모습, +x 방향)
## 상어 대신 기본으로 등장하는 친구. tail: 꼬리 흔들림(라디안), mouth_open: 0~1
static func dolphin(ci: CanvasItem, col: Color, tail: float, mouth_open := 0.0) -> void:
	var dark := col.darkened(0.2)
	var belly := col.lerp(Color(1, 0.98, 0.95), 0.8)
	# 꼬리 (가로로 넓은 꼬리지느러미, 흔들림)
	var tp := Vector2(-70, -4)
	var tx := Transform2D(tail * 0.8, Vector2.ZERO)
	var stalk := PackedVector2Array([Vector2(-40, -18), Vector2(-74, -10), Vector2(-74, 2), Vector2(-40, 14)])
	var fluke := PackedVector2Array([Vector2(-66, -4), Vector2(-96, -30), Vector2(-104, -22), Vector2(-88, -4),
		Vector2(-104, 14), Vector2(-96, 22), Vector2(-66, 0)])
	var tail_pts := PackedVector2Array()
	for p in fluke:
		tail_pts.append(tp + tx * (p - tp))
	blob(ci, tail_pts, col)
	var stalk_pts := PackedVector2Array()
	for p in stalk:
		stalk_pts.append(tp + tx * (p - tp))
	blob(ci, stalk_pts, col)
	# 등지느러미 (뒤로 휜 낫 모양)
	blob(ci, PackedVector2Array([Vector2(-22, -30), Vector2(-10, -52), Vector2(-26, -76), Vector2(-4, -60),
		Vector2(14, -32)]), col)
	# 몸통 (유선형) + 주둥이
	var body := PackedVector2Array()
	for i in 40:
		var a := i * TAU / 40.0
		var x := cos(a) * 66.0
		var y := sin(a) * (34.0 if sin(a) < 0.0 else 28.0) * (1.0 - maxf(0.0, -cos(a)) * 0.35)
		body.append(Vector2(x, y))
	blob(ci, body, col)
	blob(ci, ell(Vector2(68, 6), 22, 11), col)
	ci.draw_colored_polygon(ell(Vector2(16, 14), 50, 15), belly)
	ci.draw_colored_polygon(ell(Vector2(70, 10), 17, 6), belly)
	# 가슴지느러미
	blob(ci, PackedVector2Array([Vector2(8, 18), Vector2(-16, 46), Vector2(-4, 48), Vector2(26, 22)]), dark)
	# 숨구멍
	ci.draw_circle(Vector2(14, -30), 3.5, dark)
	# 얼굴
	eye(ci, Vector2(40, -8), 13)
	ci.draw_circle(Vector2(52, 10), 7, CHEEK)
	if mouth_open > 0.0:
		ci.draw_colored_polygon(ell(Vector2(78, 10), 9, 3 + mouth_open * 5), LINE)
	else:
		ci.draw_arc(Vector2(70, 2), 14, 0.5, 1.6, 10, LINE, 3.0, true)


# ---------------------------------------------------------------- 가오리 (위에서 본 모습, +x 방향)
## span: 날갯짓으로 줄어드는 날개폭(0.7~1)
static func manta(ci: CanvasItem, top: Color, span: float) -> void:
	var edge := top.lightened(0.3)
	ci.draw_line(Vector2(-40, 0), Vector2(-150, 0), OUT, 9.0, true)
	ci.draw_line(Vector2(-40, 0), Vector2(-150, 0), top.darkened(0.2), 4.0, true)
	var wing := 115.0 * span
	var pts := PackedVector2Array([
		Vector2(58, -10), Vector2(46, -32), Vector2(20, -40), Vector2(-8, -wing), Vector2(-28, -wing * 0.85),
		Vector2(-34, -40), Vector2(-52, -14), Vector2(-52, 14), Vector2(-34, 40), Vector2(-28, wing * 0.85),
		Vector2(-8, wing), Vector2(20, 40), Vector2(46, 32), Vector2(58, 10)])
	blob(ci, pts, top)
	# 날개 끝 밝은색
	for sy: float in [-1.0, 1.0]:
		ci.draw_colored_polygon(PackedVector2Array([Vector2(-6, sy * wing * 0.92), Vector2(-22, sy * wing * 0.8), Vector2(0, sy * wing * 0.5)]), edge)
	# 머리 지느러미 두 개
	for sy: float in [-1.0, 1.0]:
		blob(ci, ell(Vector2(64, sy * 16), 12, 7), top)
	# 등 무늬
	for p in [Vector2(-10, -16), Vector2(-20, 10), Vector2(4, 4), Vector2(-30, -2), Vector2(10, -26), Vector2(8, 24)]:
		ci.draw_circle(p, 4.5, Color(1, 1, 1, 0.75))
	eye(ci, Vector2(36, -18), 9, Vector2(0.3, 0))
	eye(ci, Vector2(36, 18), 9, Vector2(0.3, 0))
	ci.draw_circle(Vector2(26, -30), 6, CHEEK)
	ci.draw_circle(Vector2(26, 30), 6, CHEEK)


# ---------------------------------------------------------------- 문어 (정면, 위 = 머리)
static func octopus(ci: CanvasItem, col: Color, t: float, wiggle: float) -> void:
	var dark := col.darkened(0.15)
	# 다리 6개 (아래로 꼬불꼬불)
	for pass_i in 2:
		for i in 6:
			var x0 := -45.0 + i * 18.0
			var pts := PackedVector2Array()
			for k in 8:
				var y := 10.0 + k * 11.0
				var sway := sin(t * 3.0 + i * 1.1 + k * 0.6) * (3.0 + k * 1.6) * (1.0 + wiggle * 1.5)
				pts.append(Vector2(x0 + (x0 * 0.35) * (k / 7.0) + sway, y))
			if pass_i == 0:
				ci.draw_polyline(pts, OUT, 22.0, true)
			else:
				ci.draw_polyline(pts, col, 14.0, true)
				ci.draw_circle(pts[pts.size() - 1], 7.0, col)
				for k in [3, 5]:
					ci.draw_circle(pts[k], 2.5, dark.lightened(0.4))
	# 머리
	blob(ci, ell(Vector2(0, -30), 56, 52), col)
	ci.draw_colored_polygon(ell(Vector2(-18, -58), 14, 9, -0.5), Color(1, 1, 1, 0.35))
	eye(ci, Vector2(-20, -24), 13, Vector2(0, 0.2))
	eye(ci, Vector2(20, -24), 13, Vector2(0, 0.2))
	ci.draw_circle(Vector2(-36, -4), 8, CHEEK)
	ci.draw_circle(Vector2(36, -4), 8, CHEEK)
	ci.draw_colored_polygon(ell(Vector2(0, 2), 6, 5), LINE)


# ---------------------------------------------------------------- 꽃게 (정면, 위 = 눈)
## open: 집게 벌림(0~1), walk: 다리 움직임 위상
static func crab(ci: CanvasItem, col: Color, open: float, walk: float) -> void:
	var dark := col.darkened(0.2)
	# 다리
	for sx: float in [-1.0, 1.0]:
		for i in 3:
			var a := Vector2(sx * 40, 4 + i * 10)
			var b := a + Vector2(sx * 30, 14 + sin(walk + i * 1.7) * 6)
			var c := b + Vector2(sx * 8, 18)
			ci.draw_polyline(PackedVector2Array([a, b, c]), OUT, 13.0, true)
			ci.draw_polyline(PackedVector2Array([a, b, c]), col, 7.0, true)
	# 집게팔 + 집게 (팩맨처럼 벌어짐)
	for sx: float in [-1.0, 1.0]:
		ci.draw_line(Vector2(sx * 40, -8), Vector2(sx * 62, -38), OUT, 18.0, true)
		ci.draw_line(Vector2(sx * 40, -8), Vector2(sx * 62, -38), col, 11.0, true)
		var c := Vector2(sx * 66, -52)
		var gap := 0.15 + open * 0.55
		var pts := PackedVector2Array([c])
		var base := -PI / 2.0 + sx * 0.3
		for k in 21:
			var a := base + gap + (TAU - gap * 2.0) * k / 20.0
			pts.append(c + Vector2(cos(a), sin(a)) * 24.0)
		blob(ci, pts, col)
	# 눈자루 + 눈
	for sx: float in [-1.0, 1.0]:
		ci.draw_line(Vector2(sx * 14, -26), Vector2(sx * 16, -48), OUT, 12.0, true)
		ci.draw_line(Vector2(sx * 14, -26), Vector2(sx * 16, -48), col, 6.0, true)
	# 몸통
	blob(ci, ell(Vector2(0, -6), 52, 34), col)
	ci.draw_colored_polygon(ell(Vector2(0, 4), 40, 18), dark.lightened(0.15))
	for sx: float in [-1.0, 1.0]:
		ci.draw_circle(Vector2(sx * 16, -52), 13, OUT)
		eye(ci, Vector2(sx * 16, -52), 11, Vector2(0, 0.2))
		ci.draw_circle(Vector2(sx * 28, -4), 7, CHEEK)
	smile(ci, Vector2(0, -10), 9)


# ---------------------------------------------------------------- 거북이 (위에서 본 모습, +x 방향)
static func turtle(ci: CanvasItem, paddle: float) -> void:
	var skin := Color(0.6, 0.86, 0.45)
	var shell := Color(0.3, 0.68, 0.36)
	var plate := Color(0.2, 0.52, 0.28)
	# 지느러미
	for sy: float in [-1.0, 1.0]:
		var fa := sin(paddle) * 0.5 * sy
		blob(ci, ell(Vector2(22, sy * 50), 34, 13, sy * 0.6 + fa), skin)
		blob(ci, ell(Vector2(-38, sy * 40), 20, 10, -sy * 0.7 - fa * 0.6), skin)
	blob(ci, ell(Vector2(-60, 0), 12, 7), skin)
	# 머리
	blob(ci, ell(Vector2(72, 0), 26, 22), skin)
	eye(ci, Vector2(82, -10), 7, Vector2(0.3, 0))
	eye(ci, Vector2(82, 10), 7, Vector2(0.3, 0))
	ci.draw_circle(Vector2(76, -18), 5, CHEEK)
	ci.draw_circle(Vector2(76, 18), 5, CHEEK)
	# 등딱지
	blob(ci, ell(Vector2.ZERO, 62, 52), Color(0.82, 0.68, 0.38))
	ci.draw_colored_polygon(ell(Vector2.ZERO, 54, 45), shell)
	ci.draw_colored_polygon(ell(Vector2.ZERO, 18, 16, 0, 6), plate)
	for k in 6:
		var a := k * TAU / 6.0
		ci.draw_colored_polygon(ell(Vector2(cos(a) * 33, sin(a) * 28), 13, 11, a, 6), plate)
	ci.draw_colored_polygon(ell(Vector2(-12, -18), 16, 9, -0.4), Color(1, 1, 1, 0.25))


# ---------------------------------------------------------------- 해파리 (정면, 위 = 머리)
static func jelly(ci: CanvasItem, col: Color, t: float, pulse: float, glow: float) -> void:
	ci.draw_circle(Vector2(0, -10), 70 + glow * 20, Color(col.r, col.g, col.b, 0.12 + glow * 0.25))
	# 촉수
	for i in 5:
		var x0 := -28.0 + i * 14.0
		var pts := PackedVector2Array()
		for k in 9:
			pts.append(Vector2(x0 + sin(t * 2.5 + i + k * 0.7) * (2.0 + k * 1.2), 6.0 + k * 10.0))
		ci.draw_polyline(pts, Color(col.r, col.g, col.b, 0.85), 4.0, true)
	# 우산
	var w := 48.0 * (1.0 + pulse * 0.1)
	var h := 42.0 * (1.0 - pulse * 0.1)
	var bell := PackedVector2Array()
	for k in 21:
		var a := PI + PI * k / 20.0
		bell.append(Vector2(cos(a) * w, sin(a) * h))
	for k in range(1, 6):  # 물결 모양 아랫단 (양 끝 꼭짓점은 우산과 공유하므로 제외)
		var x := w - k * (w * 2.0 / 6.0)
		bell.append(Vector2(x, 6.0 if k % 2 == 1 else 0.0))
	blob(ci, bell, col.lightened(glow * 0.4))
	ci.draw_colored_polygon(ell(Vector2(-14, -26), 12, 7, -0.4), Color(1, 1, 1, 0.45))
	eye(ci, Vector2(-14, -14), 8, Vector2(0, 0.2))
	eye(ci, Vector2(14, -14), 8, Vector2(0, 0.2))
	ci.draw_circle(Vector2(-25, -4), 5, CHEEK)
	ci.draw_circle(Vector2(25, -4), 5, CHEEK)
	smile(ci, Vector2(0, -6), 5, 2.5)


# ---------------------------------------------------------------- 복어 (옆모습, +x 방향)
## puff: 0(보통)~1(빵빵), tail: 꼬리 흔들림
static func puffer(ci: CanvasItem, puff: float, tail: float) -> void:
	var col := Color(1.0, 0.8, 0.32)
	var r := 34.0 * (1.0 + puff * 0.8)
	# 가시
	if puff > 0.05:
		for k in 18:
			var a := k * TAU / 18.0
			var d := Vector2(cos(a), sin(a))
			var s := d.orthogonal() * 6.0
			var tip := d * (r + 16.0 * puff)
			blob(ci, PackedVector2Array([d * (r - 4) + s, tip, d * (r - 4) - s]), Color(1.0, 0.92, 0.7))
	# 꼬리
	var tp := Vector2(-r + 4, 0)
	var tx := Transform2D(tail, tp)
	blob(ci, PackedVector2Array([tx * Vector2(0, -6), tx * Vector2(-26, -20), tx * Vector2(-20, 0), tx * Vector2(-26, 20), tx * Vector2(0, 6)]), col.darkened(0.1))
	# 몸
	blob(ci, ell(Vector2.ZERO, r, r * 0.92), col)
	ci.draw_colored_polygon(ell(Vector2(4, r * 0.35), r * 0.75, r * 0.45), Color(1.0, 0.96, 0.82))
	for p in [Vector2(-0.3, -0.45), Vector2(0.05, -0.6), Vector2(-0.55, -0.1)]:
		ci.draw_circle(p * r, r * 0.09, col.darkened(0.25))
	blob(ci, ell(Vector2(-r * 0.1, r * 0.2), 9, 5, 0.6), col.darkened(0.1))
	eye(ci, Vector2(r * 0.42, -r * 0.2), 9 + puff * 3)
	ci.draw_circle(Vector2(r * 0.55, r * 0.15), 6, CHEEK)
	ci.draw_colored_polygon(ell(Vector2(r * 0.92, r * 0.08), 4 + puff * 2, 4 + puff * 3), LINE)


# ---------------------------------------------------------------- 작은 물고기 (옆모습, +x 방향)
static func fish(ci: CanvasItem, col: Color, tail: float) -> void:
	var tp := Vector2(-14, 0)
	var tx := Transform2D(tail, tp)
	blob(ci, PackedVector2Array([tx * Vector2(0, -3), tx * Vector2(-13, -11), tx * Vector2(-9, 0),
		tx * Vector2(-13, 11), tx * Vector2(0, 3)]), col.darkened(0.12), true, 3.5)
	blob(ci, PackedVector2Array([Vector2(-6, -8), Vector2(2, -16), Vector2(6, -8)]), col.darkened(0.12), true, 3.5)
	blob(ci, ell(Vector2.ZERO, 17, 10, 0.0, 20), col, true, 3.5)
	ci.draw_colored_polygon(ell(Vector2(3, 4), 11, 4, 0.0, 14), col.lerp(Color.WHITE, 0.6))
	ci.draw_line(Vector2(-4, -7), Vector2(-4, 7), col.darkened(0.25), 2.0, true)
	ci.draw_circle(Vector2(8, -2), 3.8, Color.WHITE)
	ci.draw_circle(Vector2(9, -1.6), 2.3, LINE)
