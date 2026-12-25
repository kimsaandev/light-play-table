extends Node2D
## 모든 놀이의 기반. 좌표계: 테이블 중심이 (0,0), 테이블 반지름 R=500.

const R := 500.0

var fx: Node2D
var font: Font
var vision  # vision_input.gd: hands(손 영역 다각형) 등을 읽을 수 있음
var t := 0.0


func touch_down(_id: int, _p: Vector2) -> void:
	pass


func touch_move(_id: int, _p: Vector2) -> void:
	pass


func touch_up(_id: int, _p: Vector2) -> void:
	pass


## 테이블 가장자리에 앉은 아이에게 똑바로 보이는 회전값 (로컬 +y = 바깥쪽)
static func upright(p: Vector2) -> float:
	if p.length() < 1.0:
		return 0.0
	return p.angle() - PI / 2.0


static func ellipse_pts(c: Vector2, rx: float, ry: float, rot := 0.0, n := 36) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in n:
		var a := i * TAU / n
		pts.append(c + Vector2(cos(a) * rx, sin(a) * ry).rotated(rot))
	return pts


## 웹캠/키넥트가 보낸 손 영역 다각형들 (테이블 좌표). 없으면 빈 배열
func hand_polys() -> Array:
	if vision == null:
		return []
	return vision.hands


## 다각형 무게중심(대략: 꼭짓점 평균)
static func poly_center(poly: PackedVector2Array) -> Vector2:
	var c := Vector2.ZERO
	for p in poly:
		c += p
	return c / maxf(1.0, poly.size())


func ell(c: Vector2, rx: float, ry: float, col: Color, rot := 0.0, n := 36) -> void:
	draw_colored_polygon(ellipse_pts(c, rx, ry, rot, n), col)


## 빠른 타원: 미리 만든 원 메시를 늘려 그림 (매 프레임 삼각분할 없음 → 많이 그릴 때)
static var _disc: ArrayMesh

func ellm(c: Vector2, rx: float, ry: float, col: Color, rot := 0.0) -> void:
	if _disc == null:
		var v := PackedVector2Array([Vector2.ZERO])
		var idx := PackedInt32Array()
		var n := 20
		for i in n:
			v.append(Vector2.from_angle(i * TAU / n))
			idx.append_array([0, i + 1, (i + 1) % n + 1])
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = v
		arr[Mesh.ARRAY_INDEX] = idx
		_disc = ArrayMesh.new()
		_disc.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	draw_mesh(_disc, null, Transform2D(rot, Vector2(rx, ry), 0.0, c), col)


func tri(a: Vector2, b: Vector2, c: Vector2, col: Color) -> void:
	draw_colored_polygon(PackedVector2Array([a, b, c]), col)


func reset_xf() -> void:
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## 현재 변환 기준 pos를 가운데 정렬 기준선으로 글자 그리기
func text_c(pos: Vector2, s: String, size: int, col: Color) -> void:
	var w := 600.0
	var o := pos - Vector2(w / 2.0, 0)
	draw_string_outline(font, o, s, HORIZONTAL_ALIGNMENT_CENTER, w, size, 10, Color(1, 1, 1, col.a))
	draw_string(font, o, s, HORIZONTAL_ALIGNMENT_CENTER, w, size, col)


func _process(d: float) -> void:
	t += d
	tick(d)
	queue_redraw()


func tick(_d: float) -> void:
	pass
