extends "res://scripts/activity.gd"
## 동물 친구들: 동물 카드를 누르면 폴짝 뛰며 울음소리와 이름이 나온다.

const ANIMALS := [
	{id = "cat", name = "고양이", say = "야옹", bg = Color("#ffe0b3")},
	{id = "dog", name = "강아지", say = "멍멍", bg = Color("#e8f6c6")},
	{id = "cow", name = "소", say = "음메", bg = Color("#d6ecff")},
	{id = "pig", name = "돼지", say = "꿀꿀", bg = Color("#fff0b8")},
	{id = "sheep", name = "양", say = "메에", bg = Color("#bfe3ff")},
	{id = "duck", name = "오리", say = "꽥꽥", bg = Color("#d9f2e6")},
]
const CARD := 105.0

var cards := []
var over := {}  # 터치 id -> 지금 손이 올라가 있는 카드 (같은 카드 위에서 계속 울리지 않게)


func _ready() -> void:
	for i in ANIMALS.size():
		cards.append({a = ANIMALS[i], p = Vector2.from_angle(i * TAU / ANIMALS.size()) * 285.0,
			bounce = 0.0, label = 0.0, ph = randf() * TAU})


func _card_at(p: Vector2):
	for c in cards:
		if c.p.distance_to(p) < CARD * 1.25:
			return c
	return null


func _hit(c) -> void:
	if c.bounce < 0.5:  # 연타해도 소리가 겹겹이 쌓이지 않게
		Sfx.animal(c.a.id)
		fx.burst(c.p, c.a.bg.darkened(0.25), 16)
	c.bounce = 1.0
	c.label = 2.5


func touch_down(id: int, p: Vector2) -> void:
	var c = _card_at(p)
	over[id] = c
	if c != null:
		_hit(c)


## 손이 다른 카드 위로 들어오면 반응
func touch_move(id: int, p: Vector2) -> void:
	var c = _card_at(p)
	if c != null and over.get(id) != c:
		_hit(c)
	over[id] = c


func touch_up(id: int, _p: Vector2) -> void:
	over.erase(id)


func tick(d: float) -> void:
	for c in cards:
		c.bounce = maxf(0.0, c.bounce - d * 1.6)
		c.label = maxf(0.0, c.label - d)


func _draw() -> void:
	draw_circle(Vector2.ZERO, R, Color("#bfe8a0"))
	draw_circle(Vector2.ZERO, 150.0, Color("#a9dc86"))
	# 가운데 꽃
	for i in 6:
		draw_circle(Vector2.from_angle(i * TAU / 6.0 + t * 0.3) * 38.0, 26.0, Color("#ffffff"))
	draw_circle(Vector2.ZERO, 26.0, Color("#ffd23f"))
	for c in cards:
		var k: float = 1.0 - c.bounce
		var hop: float = sin(k * PI * 2.0) * c.bounce * 0.3 if c.bounce > 0.0 else 0.0
		var s: float = 1.0 + hop + 0.03 * sin(t * 2.0 + c.ph)
		var ang: float = upright(c.p) + sin(t * 1.3 + c.ph) * 0.05
		draw_set_transform(c.p, ang, Vector2.ONE * s)
		draw_circle(Vector2(0, 8), CARD, Color(0, 0, 0, 0.12))
		draw_circle(Vector2.ZERO, CARD, c.a.bg)
		draw_arc(Vector2.ZERO, CARD, 0.0, TAU, 48, Color.WHITE, 8.0, true)
		call("_face_" + c.a.id)
		if c.label > 0.0:  # 이름은 튀는 크기와 상관없이 카드 바로 바깥(테이블 안쪽)에
			draw_set_transform(c.p, upright(c.p), Vector2.ONE)
			var col := Color("#333333")
			col.a = clampf(c.label, 0.0, 1.0)
			text_c(Vector2(0, CARD + 42), "%s  %s!" % [c.a.name, c.a.say], 34, col)
	reset_xf()


# ---------- 동물 얼굴 (로컬 좌표, 위 = -y) ----------

func _eyes(y: float, dx: float, r := 9.0) -> void:
	for sx in [-1, 1]:
		draw_circle(Vector2(sx * dx, y), r, Color("#222222"))
		draw_circle(Vector2(sx * dx + 3, y - 3), r * 0.35, Color.WHITE)


func _cheeks(y: float, dx: float) -> void:
	for sx in [-1, 1]:
		draw_circle(Vector2(sx * dx, y), 10.0, Color(1, 0.45, 0.5, 0.35))


func _smile(c: Vector2, r: float) -> void:
	draw_arc(c + Vector2(-r, 0), r, 0.2, PI - 0.2, 12, Color("#222222"), 3.0, true)
	draw_arc(c + Vector2(r, 0), r, 0.2, PI - 0.2, 12, Color("#222222"), 3.0, true)


func _face_cat() -> void:
	var o := Color("#f6a04d")
	for sx in [-1, 1]:
		tri(Vector2(sx * 58, -25), Vector2(sx * 48, -88), Vector2(sx * 10, -55), o)
		tri(Vector2(sx * 48, -36), Vector2(sx * 44, -72), Vector2(sx * 24, -52), Color("#ffb6c1"))
	ell(Vector2.ZERO, 68, 60, o)
	_eyes(-10, 24)
	tri(Vector2(-8, 10), Vector2(8, 10), Vector2(0, 19), Color("#ff7b9c"))
	_smile(Vector2(0, 19), 8)
	for sx in [-1, 1]:
		for k in [-1, 1]:
			draw_line(Vector2(sx * 30, 18), Vector2(sx * 70, 14 + k * 9), Color("#7a4a2a"), 2.0, true)
	_cheeks(22, 42)


func _face_dog() -> void:
	ell(Vector2(-58, 2), 20, 42, Color("#7a4a2a"), 0.3)
	ell(Vector2(58, 2), 20, 42, Color("#7a4a2a"), -0.3)
	ell(Vector2.ZERO, 62, 62, Color("#c68642"))
	ell(Vector2(0, 26), 34, 26, Color("#f1d3a8"))
	ell(Vector2(0, 52), 9, 11, Color("#ff7b9c"))
	ell(Vector2(0, 12), 13, 10, Color("#222222"))
	_eyes(-14, 24)
	_smile(Vector2(0, 26), 9)


func _face_cow() -> void:
	for sx in [-1, 1]:
		tri(Vector2(sx * 28, -50), Vector2(sx * 52, -82), Vector2(sx * 44, -46), Color("#f4e3b5"))
		ell(Vector2(sx * 70, -22), 24, 12, Color("#f2f2f2"), sx * -0.4)
	ell(Vector2(0, -5), 58, 66, Color("#fafafa"))
	ell(Vector2(26, -36), 22, 18, Color("#333333"), 0.3)
	ell(Vector2(0, 36), 46, 28, Color("#f7b6c2"))
	ell(Vector2(-15, 36), 6, 9, Color("#c97a8a"))
	ell(Vector2(15, 36), 6, 9, Color("#c97a8a"))
	_eyes(-10, 24)


func _face_pig() -> void:
	for sx in [-1, 1]:
		tri(Vector2(sx * 60, -20), Vector2(sx * 58, -78), Vector2(sx * 18, -55), Color("#ff9ab5"))
	ell(Vector2.ZERO, 68, 60, Color("#ffb3c7"))
	ell(Vector2(0, 20), 28, 20, Color("#ff8fab"))
	ell(Vector2(-10, 20), 5, 9, Color("#c2577a"))
	ell(Vector2(10, 20), 5, 9, Color("#c2577a"))
	_eyes(-14, 26)
	_cheeks(14, 48)


func _face_sheep() -> void:
	for k in 12:
		var p := Vector2.from_angle(k * TAU / 12.0) * 58.0
		draw_circle(p, 26.0, Color("#e6e6e6"))
		draw_circle(p, 22.0, Color.WHITE)
	draw_circle(Vector2.ZERO, 50.0, Color.WHITE)
	ell(Vector2(-46, 2), 20, 9, Color("#4a4a4a"), 0.35)
	ell(Vector2(46, 2), 20, 9, Color("#4a4a4a"), -0.35)
	ell(Vector2(0, 10), 34, 44, Color("#4a4a4a"))
	for sx in [-1, 1]:
		draw_circle(Vector2(sx * 14, 0), 9.0, Color.WHITE)
		draw_circle(Vector2(sx * 14, 2), 5.0, Color("#222222"))
	_smile(Vector2(0, 30), 7)


func _face_duck() -> void:
	ell(Vector2(-8, -62), 8, 16, Color("#ffd93b"), -0.4)
	ell(Vector2(8, -64), 8, 16, Color("#ffd93b"), 0.4)
	ell(Vector2(0, -5), 62, 60, Color("#ffd93b"))
	ell(Vector2(0, 26), 40, 16, Color("#ff9a1f"))
	draw_line(Vector2(-32, 26), Vector2(32, 26), Color("#d97a00"), 3.0, true)
	_eyes(-18, 24)
	_cheeks(6, 44)
