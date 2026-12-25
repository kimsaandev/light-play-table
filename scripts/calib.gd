extends Node
## 프로젝션 맵핑 설정 저장/불러오기 (autoload: Calib)
##
## 5점 보정: 테이블의 [중심, 12시, 3시, 6시, 9시 테두리] 가 출력 화면 어디에 있는지 (창 픽셀)
## → 5쌍의 대응점으로 원근 변환(호모그래피)을 최소제곱으로 구함.
## 테두리만 맞추면 원은 맞아도 중심이 틀어질 수 있음(원 테두리를 보존하는 원근 변환이 무수히 많음).
## 중심점을 함께 맞추면 변환이 하나로 확정됨.

const PATH := "user://table_mapping.cfg"
## 놀이 화면(1024 정사각형)에서 테이블 원 반지름 = 500/1024
const RIM := 500.0 / 1024.0
## 각 보정점의 놀이 화면 uv: 중심, 12시, 3시, 6시, 9시
const UVS: Array[Vector2] = [Vector2(0.5, 0.5), Vector2(0.5, 0.5 - RIM), Vector2(0.5 + RIM, 0.5),
	Vector2(0.5, 0.5 + RIM), Vector2(0.5 - RIM, 0.5)]
const NAMES := ["중심", "12시", "3시", "6시", "9시"]

var points: Array[Vector2] = []
var rotation_deg := 0.0
var fullscreen := false
var screen := -1

## 놀이 화면 uv(0~1) -> 출력 화면 픽셀
var h := Basis.IDENTITY
## 출력 화면 픽셀 -> 놀이 화면 uv(0~1)
var h_inv := Basis.IDENTITY


func _ready() -> void:
	reset_defaults()
	var c := ConfigFile.new()
	if c.load(PATH) == OK:
		var saved: Array = c.get_value("mapping", "points", [])
		if saved.size() == 5:
			for i in 5:
				points[i] = saved[i]
		else:
			# 예전 4모서리 방식 보정값 이어받기
			var corners: Array = c.get_value("mapping", "corners", [])
			if corners.size() == 4:
				h = _square_to_quad(corners)
				for i in 5:
					points[i] = uv_to_screen(UVS[i])
		rotation_deg = c.get_value("mapping", "rotation", rotation_deg)
		fullscreen = c.get_value("window", "fullscreen", fullscreen)
		screen = c.get_value("window", "screen", screen)
	update_matrix()


func reset_defaults() -> void:
	var vs := Vector2(DisplayServer.window_get_size())
	var s := minf(vs.x, vs.y) * 0.94
	var o := (vs - Vector2(s, s)) / 2.0
	points = []
	for uv in UVS:
		points.append(o + uv * s)
	update_matrix()


func save() -> void:
	var c := ConfigFile.new()
	c.set_value("mapping", "points", points)
	c.set_value("mapping", "rotation", rotation_deg)
	c.set_value("window", "fullscreen", fullscreen)
	c.set_value("window", "screen", screen)
	c.save(PATH)


func update_matrix() -> void:
	var m := _fit(UVS, points)
	if absf(m.determinant()) > 1e-12:
		h = m
		h_inv = h.inverse()


func screen_to_uv(p: Vector2) -> Vector2:
	var q := h_inv * Vector3(p.x, p.y, 1.0)
	if absf(q.z) < 1e-9:
		return Vector2(-1, -1)
	return Vector2(q.x, q.y) / q.z


func uv_to_screen(uv: Vector2) -> Vector2:
	var q := h * Vector3(uv.x, uv.y, 1.0)
	return Vector2(q.x, q.y) / q.z


## 화면 위 테이블 반지름(픽셀, 대략): 중심~테두리 4점 평균
func rim_radius() -> float:
	var s := 0.0
	for i in range(1, 5):
		s += points[i].distance_to(points[0])
	return s / 4.0


func apply_window() -> void:
	if screen >= 0 and screen < DisplayServer.get_screen_count():
		DisplayServer.window_set_current_screen(screen)
	DisplayServer.window_set_mode(
		DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED)


# ------------------------------------------------------------------ 계산

## 행 우선 3x3 배열 -> Basis (Basis는 열 기준)
static func _basis(m: Array) -> Basis:
	return Basis(Vector3(m[0], m[3], m[6]), Vector3(m[1], m[4], m[7]), Vector3(m[2], m[5], m[8]))


## 대응점 n쌍(n >= 4)으로 호모그래피 최소제곱 (정규화 DLT, h33 = 1)
## 0번(중심)은 가중치를 크게: 중심은 정확히, 테두리는 약간만 타협
const CENTER_WEIGHT := 6.0

static func _fit(src: Array[Vector2], dst: Array[Vector2]) -> Basis:
	var n := src.size()
	# 화면 좌표 정규화 (수치 안정)
	var c := Vector2.ZERO
	for p in dst:
		c += p
	c /= n
	var md := 0.0
	for p in dst:
		md += p.distance_to(c)
	md /= n
	var k := sqrt(2.0) / maxf(md, 1e-6)
	var ata := []
	var atb := []
	for i in 8:
		var row := []
		row.resize(8)
		row.fill(0.0)
		ata.append(row)
		atb.append(0.0)
	for i in n:
		var x := (src[i].x - 0.5) * 2.0
		var y := (src[i].y - 0.5) * 2.0
		var X := (dst[i].x - c.x) * k
		var Y := (dst[i].y - c.y) * k
		var wt := CENTER_WEIGHT if i == 0 else 1.0
		for r in [[[x, y, 1.0, 0.0, 0.0, 0.0, -X * x, -X * y], X], [[0.0, 0.0, 0.0, x, y, 1.0, -Y * x, -Y * y], Y]]:
			var a: Array = r[0].map(func(v): return v * wt)
			var b: float = r[1] * wt
			for p in 8:
				atb[p] += a[p] * b
				for q in 8:
					ata[p][q] += a[p] * a[q]
	var hv := _solve(ata, atb)
	if hv.is_empty():
		return Basis.IDENTITY
	var hn := _basis([hv[0], hv[1], hv[2], hv[3], hv[4], hv[5], hv[6], hv[7], 1.0])
	var s := _basis([2.0, 0.0, -1.0, 0.0, 2.0, -1.0, 0.0, 0.0, 1.0])            # uv -> 정규화 uv
	var tinv := _basis([1.0 / k, 0.0, c.x, 0.0, 1.0 / k, c.y, 0.0, 0.0, 1.0])  # 정규화 화면 -> 화면
	return tinv * hn * s


## 가우스 소거 (부분 피벗)
static func _solve(a: Array, b: Array) -> Array:
	var n := b.size()
	var m := []
	for i in n:
		var row: Array = a[i].duplicate()
		row.append(b[i])
		m.append(row)
	for col in n:
		var piv := col
		for r in range(col + 1, n):
			if absf(m[r][col]) > absf(m[piv][col]):
				piv = r
		if absf(m[piv][col]) < 1e-12:
			return []
		var tmp = m[col]
		m[col] = m[piv]
		m[piv] = tmp
		for r in n:
			if r == col:
				continue
			var f: float = m[r][col] / m[col][col]
			for cc in range(col, n + 1):
				m[r][cc] -= f * m[col][cc]
	var out := []
	for i in n:
		out.append(m[i][n] / m[i][i])
	return out


## 예전 방식: 단위 정사각형 -> 사각형(4모서리) 호모그래피
static func _square_to_quad(cs: Array) -> Basis:
	var x0: float = cs[0].x
	var y0: float = cs[0].y
	var x1: float = cs[1].x
	var y1: float = cs[1].y
	var x2: float = cs[2].x
	var y2: float = cs[2].y
	var x3: float = cs[3].x
	var y3: float = cs[3].y
	var dx1 := x1 - x2
	var dx2 := x3 - x2
	var dx3 := x0 - x1 + x2 - x3
	var dy1 := y1 - y2
	var dy2 := y3 - y2
	var dy3 := y0 - y1 + y2 - y3
	var g := 0.0
	var hh := 0.0
	var det := dx1 * dy2 - dx2 * dy1
	if absf(det) > 1e-9:
		g = (dx3 * dy2 - dx2 * dy3) / det
		hh = (dx1 * dy3 - dx3 * dy1) / det
	return Basis(Vector3(x1 - x0 + g * x1, y1 - y0 + g * y1, g), Vector3(x3 - x0 + hh * x3, y3 - y0 + hh * y3, hh), Vector3(x0, y0, 1.0))
