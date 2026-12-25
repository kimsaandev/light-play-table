extends "res://scripts/activity.gd"
## 모양 맞추기: 가장자리의 조각을 끌어서 가운데 같은 색·모양 자리에 넣기.
## 여러 아이가 동시에 끌 수 있음(멀티터치). 틀려도 혼나지 않고 살짝 되돌아감.

const KINDS := [
	{kind = "circle", c = Color("#ff5a5f")},
	{kind = "square", c = Color("#2fa8ff")},
	{kind = "triangle", c = Color("#ffc400")},
]
const PIECE := 58.0
const HOLE := 72.0

var targets := []
var pieces := []
var drags := {}  # 터치 index -> piece


func _ready() -> void:
	for i in KINDS.size():
		var k: Dictionary = KINDS[i]
		targets.append({kind = k.kind, c = k.c, p = Vector2.from_angle(deg_to_rad(-90 + i * 120)) * 140.0, pulse = 0.0})
	for i in 6:  # 종류별 2개씩, 테이블 둘레에
		var k: Dictionary = KINDS[i % 3]
		var home := Vector2.from_angle(deg_to_rad(30 + i * 60)) * 370.0
		pieces.append({kind = k.kind, c = k.c, p = home, home = home, state = "idle", timer = 0.0, sc = 1.0, off = Vector2.ZERO, target = Vector2.ZERO})


const SNAP := 75.0  # 끌고 있는 조각이 맞는 자리에 이만큼 가까워지면 손을 안 떼도 쏙


func touch_down(id: int, p: Vector2) -> void:
	_try_grab(id, p)


func _try_grab(id: int, p: Vector2) -> void:
	var best = null
	var bd := INF
	for pc in pieces:
		if pc.state != "idle" and pc.state != "return":
			continue
		var dd: float = pc.p.distance_to(p)
		if dd < PIECE * 1.6 and dd < bd:
			best = pc
			bd = dd
	if best != null:
		best.state = "drag"
		best.off = best.p - p
		drags[id] = best
		Sfx.note(67, -16.0)


func touch_move(id: int, p: Vector2) -> void:
	if not drags.has(id):
		_try_grab(id, p)  # 웹캠처럼 '누름'이 없는 입력: 손이 조각 위에 오면 잡기
		return
	var pc = drags[id]
	pc.p = (p + pc.off).limit_length(450.0)
	for tg in targets:
		if tg.kind == pc.kind and pc.p.distance_to(tg.p) < SNAP:
			drags.erase(id)
			_success(pc, tg)
			return


func _success(pc, tg) -> void:
	pc.state = "done"
	pc.timer = 1.3
	pc.target = tg.p
	tg.pulse = 1.0
	fx.burst(tg.p, tg.c, 28)
	Sfx.chime()


func touch_up(id: int, _p: Vector2) -> void:
	if not drags.has(id):
		return
	var pc = drags[id]
	drags.erase(id)
	pc.state = "idle"
	for tg in targets:
		if pc.p.distance_to(tg.p) < 115.0:
			if tg.kind == pc.kind:
				_success(pc, tg)
			else:
				pc.state = "return"  # 다른 자리 → 집으로 살랑 돌아가기
				Sfx.boop()
			return


func tick(d: float) -> void:
	for tg in targets:
		tg.pulse = maxf(0.0, tg.pulse - d * 1.5)
	for pc in pieces:
		match pc.state:
			"drag":
				pc.sc = lerpf(pc.sc, 1.18, d * 12.0)
			"idle":
				pc.sc = lerpf(pc.sc, 1.0, d * 8.0)
			"return":
				pc.p = pc.p.lerp(pc.home, d * 3.0)
				if pc.p.distance_to(pc.home) < 2.0:
					pc.state = "idle"
			"done":
				pc.timer -= d
				pc.p = pc.p.lerp(pc.target, d * 10.0)
				pc.sc = clampf(pc.timer / 0.5, 0.0, 1.0) * (1.0 + 0.15 * sin(pc.timer * 12.0))
				if pc.timer <= 0.0:
					pc.p = pc.home
					pc.state = "spawn"
					pc.sc = 0.0
			"spawn":
				pc.sc = minf(1.0, pc.sc + d * 2.0)
				if pc.sc >= 1.0:
					pc.state = "idle"


func _shape(kind: String, size: float, fill: Color, line: Color, width: float) -> void:
	match kind:
		"circle":
			draw_circle(Vector2.ZERO, size, fill)
			draw_arc(Vector2.ZERO, size, 0.0, TAU, 48, line, width, true)
		"square":
			var s := size * 0.88
			var pts := PackedVector2Array([Vector2(-s, -s), Vector2(s, -s), Vector2(s, s), Vector2(-s, s)])
			draw_colored_polygon(pts, fill)
			pts.append(pts[0])
			draw_polyline(pts, line, width, true)
		"triangle":
			var pts := PackedVector2Array()
			for i in 3:
				pts.append(Vector2.from_angle(-PI / 2.0 + i * TAU / 3.0) * size * 1.2 + Vector2(0, size * 0.15))
			draw_colored_polygon(pts, fill)
			pts.append(pts[0])
			draw_polyline(pts, line, width, true)


func _draw() -> void:
	draw_circle(Vector2.ZERO, R, Color("#fff4d6"))
	draw_circle(Vector2.ZERO, 260.0, Color("#ffe6a3"))
	for i in 24:  # 둘레 점 장식
		draw_circle(Vector2.from_angle(i * TAU / 24.0 + t * 0.05) * 470.0, 6.0, Color("#ffd27a"))
	for tg in targets:
		var s: float = 1.0 + 0.25 * sin(tg.pulse * PI)
		draw_set_transform(tg.p, upright(tg.p), Vector2.ONE * s)
		var fill: Color = tg.c
		fill.a = 0.22
		_shape(tg.kind, HOLE, fill, tg.c, 7.0)
	# 끌고 있는 조각은 맨 위에 그림자와 함께
	var order := pieces.duplicate()
	order.sort_custom(func(a, b): return a.state != "drag" and b.state == "drag")
	for pc in order:
		if pc.sc <= 0.01:
			continue
		if pc.state == "drag":
			draw_set_transform(pc.p + Vector2(10, 12), upright(pc.p), Vector2.ONE * pc.sc)
			_shape(pc.kind, PIECE, Color(0, 0, 0, 0.15), Color(0, 0, 0, 0), 1.0)
		draw_set_transform(pc.p, upright(pc.p), Vector2.ONE * pc.sc)
		_shape(pc.kind, PIECE, pc.c, pc.c.darkened(0.3), 5.0)
		draw_circle(Vector2(-PIECE * 0.3, -PIECE * 0.3), PIECE * 0.15, Color(1, 1, 1, 0.45))
	reset_xf()
