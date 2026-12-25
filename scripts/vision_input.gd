extends Node2D
## 외부 인식기(웹캠 MediaPipe, 나중에 Azure Kinect 등)에서 UDP로 손끝 좌표를 받아 터치로 변환.
## 패킷(JSON): {"t": [[id, x, y], ...]}  — 좌표는 테이블 좌표(중심 0,0 / 반지름 500)
##            {"calib": 1}               — 인식기가 카메라 보정 중 → 보정 마커 표시
##            "h": [[x0, y0, x1, y1, ...], ...] — (선택) 손·물체 영역 다각형들 (테이블 좌표)
##                 물 놀이처럼 손 전체 영역이 필요한 놀이가 hands 로 읽음. Kinect 깊이 blob도 같은 형식
## 매 프레임 현재 보이는 손끝 전체를 보낸다. 새 id = 누름, 계속 있음 = 끌기, 사라짐 = 뗌.
## 테이블 노드의 자식이라 감지된 손끝 위치에 은은한 링을 그려준다(아이에게 "여기 있어" 피드백).

signal touch(kind: String, id: int, p: Vector2)  # kind: down / move / up

const PORT := 4242
const ID_OFFSET := 100     # 마우스/실제 터치 index와 겹치지 않게
const TIMEOUT := 0.35      # 이 시간 동안 패킷이 없으면 모두 뗀 것으로

## 카메라 보정 마커 (테이블 좌표, 순서·색). vision/hand_touch.py 의 MARKERS 와 같아야 함
const MARKERS := [Vector2(0, -380), Vector2(380, 0), Vector2(0, 380), Vector2(-380, 0)]
const MARKER_COLORS := [Color(1.0, 0.15, 0.15), Color(0.1, 0.85, 0.2), Color(0.15, 0.35, 1.0), Color(0.85, 0.2, 0.95)]

var udp := PacketPeerUDP.new()
var active := {}  # id -> Vector2
var hands: Array[PackedVector2Array] = []  # 손·물체 영역 (테이블 좌표 다각형)
var last_packet := 0.0
var t := 0.0
var connected := false
var force_markers := false     # 맵핑 화면에서 켜짐
var calib_until := 0.0         # 인식기가 보정 중이라고 알려온 동안 켜짐


func _ready() -> void:
	var err := udp.bind(PORT, "127.0.0.1")
	if err != OK:
		push_warning("vision UDP bind 실패: %d" % err)


func markers_visible() -> bool:
	return force_markers or t < calib_until


func _process(d: float) -> void:
	t += d
	var latest = null
	while udp.get_available_packet_count() > 0:
		var data = JSON.parse_string(udp.get_packet().get_string_from_utf8())
		if data is Dictionary:
			last_packet = t
			connected = true
			if data.has("calib"):
				calib_until = t + 0.6
			if data.has("t"):
				latest = data["t"]
			if data.has("h"):
				_set_hands(data["h"])
	if latest != null:
		_update(latest)
	elif t - last_packet > TIMEOUT:
		if not active.is_empty():
			_update([])
		hands.clear()
	if connected and t - last_packet > 2.0:
		connected = false
	queue_redraw()


func _set_hands(list) -> void:
	hands.clear()
	if not (list is Array):
		return
	for flat in list:
		if not (flat is Array) or flat.size() < 6:
			continue
		var poly := PackedVector2Array()
		for i in range(0, flat.size() - 1, 2):
			poly.append(Vector2(float(flat[i]), float(flat[i + 1])))
		hands.append(poly)


func _update(list: Array) -> void:
	var seen := {}
	for item in list:
		if not (item is Array) or item.size() < 3:
			continue
		var id := int(item[0]) + ID_OFFSET
		var p := Vector2(float(item[1]), float(item[2]))
		seen[id] = p
		if active.has(id):
			touch.emit("move", id, p)
		else:
			touch.emit("down", id, p)
	for id in active.keys():
		if not seen.has(id):
			touch.emit("up", id, active[id])
	active = seen


func _draw() -> void:
	if markers_visible():
		draw_circle(Vector2.ZERO, 500.0, Color(0, 0, 0, 0.35))  # 놀이를 어둡게 해서 점이 잘 보이게
		for i in MARKERS.size():
			var m: Vector2 = MARKERS[i]
			var c: Color = MARKER_COLORS[i]
			draw_circle(m, 44.0, Color.WHITE)
			draw_circle(m, 36.0, c)
			draw_circle(m, 7.0, Color.WHITE)
			# 번호는 점 안쪽(테이블 중심 방향)에 크게
			var lp := m * 0.78
			draw_circle(lp, 30.0, Color(1, 1, 1, 0.9))
			draw_string(_font(), lp + Vector2(-13, 15), str(i + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 42, c.darkened(0.3))
	for id in active:
		var p: Vector2 = active[id]
		var pulse := 0.5 + 0.5 * sin(t * 6.0 + id)
		draw_circle(p, 34.0, Color(1, 1, 1, 0.18))
		draw_arc(p, 30.0 + pulse * 6.0, 0.0, TAU, 32, Color(1, 1, 1, 0.75), 5.0, true)


func _font() -> Font:
	return ThemeDB.fallback_font
