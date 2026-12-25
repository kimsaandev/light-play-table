extends "res://scripts/activity.gd"
## 둥둥 악기 놀이: 테두리의 악기 8개. 손을 올리면 소리와 빛이 나고 음표가 가운데로 날아간다.
## 실로폰·피아노는 누를 때마다 '반짝반짝 작은 별'(18세기 프랑스 민요 선율, 퍼블릭 도메인) 다음 음을 낸다.
## 여러 악기를 잇달아 치면 가운데 별이 커지고, 가득 차면 '짝짝짝' 축하.

const INST := [
	{id = "drum", name = "북", say = "둥둥", c = Color("#ff6e5a")},
	{id = "xylo", name = "실로폰", say = "딩동", c = Color("#ffaa3c")},
	{id = "bell", name = "종", say = "땡땡", c = Color("#ffd23f")},
	{id = "maracas", name = "마라카스", say = "차차", c = Color("#6fcf78")},
	{id = "tambourine", name = "탬버린", say = "찰랑", c = Color("#46bec8")},
	{id = "piano", name = "피아노", say = "도레미", c = Color("#5a96ff")},
	{id = "triangle", name = "트라이앵글", say = "띵", c = Color("#aa78ff")},
	{id = "horn", name = "나팔", say = "뿌우", c = Color("#ff78be")},
]
const RING := 318.0
const PAD := 92.0
const COOLDOWN := 0.28
## 반짝반짝 작은 별 (C장조, midi)
const TWINKLE := [60, 60, 67, 67, 69, 69, 67, 65, 65, 64, 64, 62, 62, 60,
	67, 67, 65, 65, 64, 64, 62, 67, 67, 65, 65, 64, 64, 62]
const PENTA := [72, 74, 76, 79, 81, 84]

var pads := []
var over := {}     # 터치 id -> 지금 손이 올라간 패드
var notes := []    # 날아가는 음표
var melody_i := 0
var energy := 0.0  # 잇달아 칠수록 차오름 → 1.0 이면 축하
var party := 0.0


func _ready() -> void:
	for i in INST.size():
		var p := Vector2.from_angle(-PI / 2.0 + i * TAU / INST.size()) * RING
		pads.append({a = INST[i], p = p, hit = 0.0, cool = 0.0, label = 0.0, ph = randf() * TAU})


func _pad_at(p: Vector2):
	for pd in pads:
		if pd.p.distance_to(p) < PAD * 1.2:
			return pd
	return null


func _hit(pd) -> void:
	if pd.cool > 0.0:
		return
	pd.cool = COOLDOWN
	pd.hit = 1.0
	for o in pads:  # 이름은 마지막에 친 악기 하나만 (여럿이 겹치지 않게)
		o.label = 0.0
	pd.label = 1.8
	var id: String = pd.a.id
	var midi := 60
	if id == "xylo" or id == "piano":
		midi = TWINKLE[melody_i] + (12 if id == "xylo" else 0)
		melody_i = (melody_i + 1) % TWINKLE.size()
	elif id == "triangle":
		midi = 93
	elif id == "bell":
		midi = PENTA[randi() % PENTA.size()]
	elif id == "horn":
		midi = [55, 60, 62, 64, 67][randi() % 5]
	Sfx.instrument(id, midi)
	fx.burst(pd.p, pd.a.c, 12)
	for k in 2 + randi() % 2:
		notes.append({p = pd.p + Vector2(randf_range(-30, 30), randf_range(-30, 30)),
			v = (-pd.p.normalized() * randf_range(90.0, 150.0)).rotated(randf_range(-0.5, 0.5)),
			c = pd.a.c, life = 1.0, rot = randf_range(-0.4, 0.4), s = randf_range(0.8, 1.15), two = randf() < 0.35})
	if party <= 0.0:
		energy = minf(1.0, energy + 0.07)
		if energy >= 1.0:
			_celebrate()


func _celebrate() -> void:
	party = 3.0
	energy = 0.0
	Sfx.chime()
	for i in 8:
		var pd = pads[i]
		get_tree().create_timer(i * 0.08).timeout.connect(func():
			fx.burst(pd.p * 0.45, pd.a.c, 14))
	fx.burst(Vector2.ZERO, Color("#ffd23f"), 36)


func touch_down(id: int, p: Vector2) -> void:
	var pd = _pad_at(p)
	over[id] = pd
	if pd != null:
		_hit(pd)


## 웹캠 손: 다른 악기 위로 들어오면 소리
func touch_move(id: int, p: Vector2) -> void:
	var pd = _pad_at(p)
	if pd != null and over.get(id) != pd:
		_hit(pd)
	over[id] = pd


func touch_up(id: int, _p: Vector2) -> void:
	over.erase(id)


func tick(d: float) -> void:
	for pd in pads:
		pd.hit = maxf(0.0, pd.hit - d * 2.2)
		pd.cool = maxf(0.0, pd.cool - d)
		pd.label = maxf(0.0, pd.label - d)
	for n in notes:
		n.p += n.v * d
		n.v *= pow(0.55, d)
		n.p += Vector2(sin(t * 3.0 + n.rot * 10.0), 0).rotated(n.p.angle()) * 20.0 * d
		n.life -= d / 1.6
	notes = notes.filter(func(n): return n.life > 0.0)
	energy = maxf(0.0, energy - d * 0.025)
	party = maxf(0.0, party - d)


func _draw() -> void:
	# 배경: 따뜻한 무대
	draw_circle(Vector2.ZERO, R, Color("#ffe3c2"))
	draw_circle(Vector2.ZERO, 430.0, Color("#ffecd2"))
	draw_circle(Vector2.ZERO, 200.0, Color("#fff4e2"))
	for i in 32:
		var a := i * TAU / 32.0 + t * 0.04
		draw_circle(Vector2.from_angle(a) * 470.0, 5.0, Color("#ffcf99"))
	_draw_center()
	for n in notes:
		_note_glyph(n)
	for pd in pads:
		_draw_pad(pd)
	reset_xf()


func _draw_center() -> void:
	var glow := 0.4 + energy * 0.6
	var pulse := 1.0 + 0.06 * sin(t * 4.0) + (0.3 * sin(party * 10.0) if party > 0.0 else 0.0)
	for k in 4:
		var c := Color(1.0, 0.82, 0.35, 0.10 * glow)
		draw_circle(Vector2.ZERO, (70.0 + k * 26.0 + energy * 40.0) * pulse, c)
	# 가운데 별: 차오르는 만큼 커지고 진해짐
	var r := (46.0 + energy * 40.0) * pulse
	var col := Color("#ffd23f").lerp(Color("#ffb000"), energy)
	draw_colored_polygon(fx.star_pts(Vector2.ZERO, r, -PI / 2.0 + sin(t) * 0.1), Color.WHITE)
	draw_colored_polygon(fx.star_pts(Vector2.ZERO, r * 0.82, -PI / 2.0 + sin(t) * 0.1), col)
	# 별 얼굴
	var eye_y := -r * 0.05
	draw_circle(Vector2(-r * 0.2, eye_y), r * 0.07, Color("#5a3a1a"))
	draw_circle(Vector2(r * 0.2, eye_y), r * 0.07, Color("#5a3a1a"))
	draw_arc(Vector2(0, r * 0.08), r * 0.16, 0.3, PI - 0.3, 12, Color("#5a3a1a"), maxf(2.0, r * 0.05), true)
	if party > 0.0:  # 축하: 별 둘레로 음표 고리
		for i in 8:
			var a := i * TAU / 8.0 + t * 1.5
			var c: Color = pads[i].a.c
			c.a = clampf(party, 0.0, 1.0)
			var np := Vector2.from_angle(a) * (r + 60.0)
			_note_at(np, c, 0.9, upright(np), i % 2 == 0)


func _note_glyph(n) -> void:
	var c: Color = n.c
	c.a = clampf(n.life * 2.0, 0.0, 1.0)
	_note_at(n.p, c, n.s * (0.7 + 0.3 * n.life), upright(n.p) + n.rot, n.two)


## 음표: 위 = 로컬 -y. 테이블 가장자리 아이에게 똑바로 보이게 rot 사용
func _note_at(p: Vector2, c: Color, s: float, rot: float, two: bool) -> void:
	draw_set_transform(p, rot, Vector2.ONE * s)
	if two:  # 이어진 8분음표 두 개
		ell(Vector2(-16, 14), 13, 10, c, -0.4, 16)
		ell(Vector2(16, 8), 13, 10, c, -0.4, 16)
		draw_line(Vector2(-5, 12), Vector2(-5, -30), c, 5.0)
		draw_line(Vector2(27, 6), Vector2(27, -36), c, 5.0)
		draw_colored_polygon(PackedVector2Array([Vector2(-7, -30), Vector2(29, -36), Vector2(29, -27), Vector2(-7, -21)]), c)
	else:
		ell(Vector2(0, 14), 14, 11, c, -0.4, 16)
		draw_line(Vector2(11, 10), Vector2(11, -34), c, 5.0)
		draw_colored_polygon(PackedVector2Array([Vector2(9, -34), Vector2(28, -18), Vector2(26, -10), Vector2(9, -22)]), c)
	reset_xf()


func _draw_pad(pd) -> void:
	var h: float = pd.hit
	var c: Color = pd.a.c
	var ang: float = upright(pd.p)
	# 빛 고리 (치는 순간 퍼져나감)
	if h > 0.0:
		for k in 3:
			var rr := PAD + 14.0 + (1.0 - h) * (40.0 + k * 22.0)
			var rc := c
			rc.a = h * (0.7 - k * 0.2)
			draw_arc(pd.p, rr, 0.0, TAU, 48, rc, 8.0 - k * 2.0, true)
		var g := c
		g.a = 0.25 * h
		draw_circle(pd.p, PAD + 40.0 * h, g)
	var s := 1.0 + 0.18 * sin(h * PI) + 0.02 * sin(t * 2.0 + pd.ph)
	draw_set_transform(pd.p, ang, Vector2.ONE * s)
	draw_circle(Vector2(0, 7), PAD + 8.0, Color(0, 0, 0, 0.10))
	draw_circle(Vector2.ZERO, PAD + 8.0, Color.WHITE)
	draw_circle(Vector2.ZERO, PAD, c.lerp(Color.WHITE, 0.22 * (1.0 - h)))
	# 악기 그림: 칠 때 살짝 흔들림
	var wob := sin(h * 18.0) * 0.18 * h
	draw_set_transform(pd.p, ang + wob, Vector2.ONE * s)
	call("_icon_" + pd.a.id, c)
	if pd.label > 0.0:  # 이름: 패드 바깥(아이 쪽 = 로컬 +y), 테이블 테두리 안
		draw_set_transform(pd.p, ang, Vector2.ONE)
		var col := Color("#3a2a1a")
		col.a = clampf(pd.label, 0.0, 1.0)
		text_c(Vector2(0, PAD + 46), "%s %s!" % [pd.a.name, pd.a.say], 30, col)
	reset_xf()


# ---------- 악기 아이콘 (로컬 좌표, 위 = -y, 패드 반지름 92 안) ----------
const W := Color.WHITE


func _icon_drum(c: Color) -> void:
	draw_line(Vector2(-58, -58), Vector2(-10, -14), W, 8.0)
	draw_line(Vector2(58, -58), Vector2(10, -14), W, 8.0)
	draw_circle(Vector2(-60, -60), 8.0, W)
	draw_circle(Vector2(60, -60), 8.0, W)
	ell(Vector2(0, 30), 44, 15, W)
	draw_rect(Rect2(-44, -2, 88, 32), W)
	ell(Vector2(0, -2), 44, 15, W)
	ell(Vector2(0, -2), 38, 11, c)
	for k in 4:  # 북 줄
		var x := -30.0 + k * 20.0
		draw_line(Vector2(x, 10), Vector2(x + 10, 34), c.darkened(0.15), 3.0)


func _icon_xylo(c: Color) -> void:
	var hs := [76.0, 66.0, 56.0, 46.0, 36.0]
	var cols := [Color("#ff6e5a"), Color("#ffd23f"), Color("#6fcf78"), Color("#46bec8"), Color("#aa78ff")]
	draw_line(Vector2(-60, -20), Vector2(60, -14), c.darkened(0.3), 5.0)
	draw_line(Vector2(-60, 22), Vector2(60, 12), c.darkened(0.3), 5.0)
	for j in 5:
		var x := -50.0 + j * 25.0
		var hh: float = hs[j]
		draw_rect(Rect2(x - 10, -hh / 2.0, 20, hh), W)
		draw_rect(Rect2(x - 6, -hh / 2.0 + 4, 12, hh - 8), cols[j].lerp(W, 0.35))
	draw_line(Vector2(30, -52), Vector2(62, -78), W, 5.0)
	draw_circle(Vector2(28, -50), 9.0, W)


func _icon_bell(c: Color) -> void:
	var pts := PackedVector2Array([Vector2(-48, 34), Vector2(-38, 20), Vector2(-38, -12)])
	for k in range(12, -1, -1):
		var a := k * PI / 12.0
		pts.append(Vector2(cos(a) * 38.0, -12.0 - sin(a) * 38.0))
	pts.append_array([Vector2(38, 20), Vector2(48, 34)])
	draw_colored_polygon(pts, W)
	draw_circle(Vector2(0, -54), 9.0, W)
	draw_circle(Vector2(0, 44), 12.0, W)
	draw_line(Vector2(-22, -20), Vector2(-20, 14), c.lerp(W, 0.4), 6.0)


func _icon_maracas(c: Color) -> void:
	for sx in [-1, 1]:
		var top := Vector2(sx * 22, -26)
		draw_line(top + Vector2(0, 30), Vector2(sx * 32, 62), W, 10.0)
		ell(top, 28, 34, W, sx * 0.25)
		for k in 3:
			draw_circle(top + Vector2(sx * (k - 1) * 10, -6 + k * 8), 4.0, c)


func _icon_tambourine(c: Color) -> void:
	draw_arc(Vector2.ZERO, 48.0, 0.0, TAU, 48, W, 13.0, true)
	draw_circle(Vector2.ZERO, 40.0, c.lerp(W, 0.55))
	for j in 6:
		var p := Vector2.from_angle(j * TAU / 6.0) * 48.0
		draw_circle(p, 12.0, W)
		draw_circle(p, 6.0, Color("#ffd23f"))


func _icon_piano(c: Color) -> void:
	draw_rect(Rect2(-62, -40, 124, 80), W)
	for j in range(1, 6):
		var x := -62.0 + j * 124.0 / 6.0
		draw_line(Vector2(x, -40), Vector2(x, 40), c, 3.0)
	for j: int in [1, 2, 4, 5]:
		var x := -62.0 + j * 124.0 / 6.0
		draw_rect(Rect2(x - 6, -40, 12, 44), Color("#3c3c50"))
	draw_rect(Rect2(-62, -40, 124, 80), c.darkened(0.2), false, 3.0)


func _icon_triangle(c: Color) -> void:
	var pts := PackedVector2Array([Vector2(-8, -52), Vector2(-56, 42), Vector2(44, 42), Vector2(4, -50)])
	draw_polyline(pts, W, 10.0, true)
	draw_line(Vector2(28, -58), Vector2(72, -6), W, 6.0)
	draw_circle(Vector2(-2, -54), 6.0, c.lerp(W, 0.5))


func _icon_horn(_c: Color) -> void:
	var pts := PackedVector2Array([Vector2(-48, -9), Vector2(14, -9), Vector2(56, -44), Vector2(56, 44),
		Vector2(14, 9), Vector2(-48, 9)])
	draw_colored_polygon(pts, W)
	ell(Vector2(-54, 0), 10, 18, W)
	draw_circle(Vector2(-12, -18), 7.0, W)
	draw_circle(Vector2(4, -18), 7.0, W)
	draw_line(Vector2(-12, -18), Vector2(-12, -9), W, 4.0)
	draw_line(Vector2(4, -18), Vector2(4, -9), W, 4.0)
