extends Node2D
## 원형 테이블 프로젝션 놀이 메인.
## - 놀이는 1024x1024 정사각형 화면(SubViewport)에 그린다. 테이블 원 = 가운데 반지름 500px.
## - 그 화면을 5점 보정 원근 변환으로 휘어서 출력 → 비스듬한 프로젝터 왜곡 보정
## - 터치/마우스 좌표는 반대로 변환해서 놀이에 전달
## - 아이들이 한동안 안 만지면 다음 놀이로 자동 전환

const ACTIVITIES := [
	"res://scripts/activity_ocean.gd",
	"res://scripts/activity_stream.gd",
	"res://scripts/activity_balloons.gd",
	"res://scripts/activity_shapes.gd",
	"res://scripts/activity_animals.gd",
	"res://scripts/activity_garden.gd",
	"res://scripts/activity_paint.gd",
	"res://scripts/activity_peekaboo.gd",
	"res://scripts/activity_instruments.gd",
]
const NAMES := ["바닷속 친구들", "시냇물 놀이", "풍선 터뜨리기", "모양 맞추기", "동물 친구들",
	"꽃밭과 나비", "빛 물감 놀이", "까꿍 숨바꼭질", "둥둥 악기 놀이"]
const CYCLE_SEC := 180.0  # 이 시간 이상 지났고
const IDLE_SEC := 12.0    # 이 시간 동안 아무도 안 만지면 다음 놀이로
const CONTENT := 1024
const HANDLE_PICK := 70.0

const WARP_SHADER := """
shader_type canvas_item;
uniform sampler2D content : filter_linear;
uniform mat3 hinv;
uniform vec2 rect_size;
uniform float mask_r = 0.48828;
uniform bool mapping = false;
void fragment() {
	vec2 px = UV * rect_size;
	vec3 q = hinv * vec3(px, 1.0);
	vec2 uv = q.xy / q.z;
	vec3 col = vec3(0.0);
	if (q.z > 0.0 && uv.x >= 0.0 && uv.x <= 1.0 && uv.y >= 0.0 && uv.y <= 1.0) {
		float d = distance(uv, vec2(0.5));
		float aa = fwidth(d) * 1.5;
		float inside = 1.0 - smoothstep(mask_r - aa, mask_r + aa, d);
		col = texture(content, uv).rgb * inside;
		if (mapping) {
			col = mix(vec3(0.08, 0.12, 0.18), col, inside);  // 맵핑 중엔 사각형 영역도 보이게
		}
	}
	COLOR = vec4(col, 1.0);
}
"""

var view: SubViewport
var table: Node2D
var fx: Node2D
var guide: Node2D
var vision: Node2D
var act = null
var idx := 0
var warp: ColorRect
var overlay: Node2D
var font: SystemFont
var mapping := false
var sel := 0
var drag_corner := -2  # -2: 없음, -1: 전체 이동, 0~3: 모서리
var drag_last := Vector2.ZERO
var auto_cycle := true
var since_switch := 0.0
var since_touch := 0.0
var toast := ""
var toast_t := 0.0


var bridge_pid := -1


## 배포판: 실행 파일 옆 vision/hand_touch.exe 가 있으면 손 인식 프로그램을 같이 켜고, 끌 때 같이 끔
func _start_bridge() -> void:
	var exe := OS.get_executable_path().get_base_dir().path_join("vision/hand_touch.exe")
	if FileAccess.file_exists(exe) and not OS.has_feature("editor_hint"):
		bridge_pid = OS.create_process(exe, [])
		print("[배포판] 손 인식 시작 pid=", bridge_pid)


func _exit_tree() -> void:
	if bridge_pid > 0:
		OS.kill(bridge_pid)
		bridge_pid = -1


func _ready() -> void:
	randomize()
	get_window().title = "빛놀이 테이블"
	_start_bridge()
	font = SystemFont.new()
	font.font_names = PackedStringArray(["Malgun Gothic", "Apple SD Gothic Neo", "Noto Sans CJK KR", "sans-serif"])
	font.font_weight = 700

	view = SubViewport.new()
	view.size = Vector2i(CONTENT, CONTENT)
	view.disable_3d = true
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(view)
	table = Node2D.new()
	table.position = Vector2(CONTENT, CONTENT) / 2.0
	view.add_child(table)
	fx = load("res://scripts/fx.gd").new()
	table.add_child(fx)
	vision = load("res://scripts/vision_input.gd").new()
	vision.touch.connect(_on_vision)
	table.add_child(vision)
	guide = Node2D.new()
	guide.visible = false
	guide.draw.connect(_draw_guide)
	table.add_child(guide)

	warp = ColorRect.new()
	warp.set_anchors_preset(Control.PRESET_FULL_RECT)
	warp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = WARP_SHADER
	var mat := ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter("content", view.get_texture())
	warp.material = mat
	var layer := CanvasLayer.new()
	add_child(layer)
	layer.add_child(warp)
	overlay = Node2D.new()
	layer.add_child(overlay)
	overlay.draw.connect(_draw_overlay)

	Calib.apply_window()
	_update_cursor()
	get_viewport().size_changed.connect(_apply)
	_apply()
	switch_to(0)


func switch_to(i: int) -> void:
	if act != null:
		act.queue_free()
	idx = posmod(i, ACTIVITIES.size())
	act = load(ACTIVITIES[idx]).new()
	act.fx = fx
	act.font = font
	act.vision = vision
	table.add_child(act)
	table.move_child(fx, -1)     # 파티클은 놀이 위에
	table.move_child(vision, -1)  # 손끝 표시
	table.move_child(guide, -1)  # 맵핑 가이드는 맨 위
	since_switch = 0.0
	_toast(NAMES[idx])
	act.modulate.a = 0.0
	create_tween().tween_property(act, "modulate:a", 1.0, 0.8)


func _apply() -> void:
	Calib.update_matrix()
	table.rotation = deg_to_rad(Calib.rotation_deg)
	var m: ShaderMaterial = warp.material
	m.set_shader_parameter("hinv", Calib.h_inv)
	m.set_shader_parameter("rect_size", get_viewport_rect().size)
	m.set_shader_parameter("mapping", mapping)
	overlay.queue_redraw()


## 출력 화면 좌표 -> 테이블 좌표(중심 0,0 / 반지름 500)
func screen_to_table(p: Vector2) -> Vector2:
	var uv := Calib.screen_to_uv(p)
	return table.to_local(uv * CONTENT)


func _input(e: InputEvent) -> void:
	if e is InputEventScreenTouch or e is InputEventScreenDrag:
		if mapping:
			_mapping_pointer(e)
			return
		var p := screen_to_table(e.position)
		since_touch = 0.0
		if e is InputEventScreenDrag:
			act.touch_move(e.index, p)
		elif e.pressed:
			if p.length() <= 520.0:
				act.touch_down(e.index, p)
		else:
			act.touch_up(e.index, p)
	elif e is InputEventKey and e.pressed:
		_key(e)


func _on_vision(kind: String, id: int, p: Vector2) -> void:
	if mapping or act == null:
		return
	since_touch = 0.0
	match kind:
		"down":
			if p.length() <= 520.0:
				act.touch_down(id, p)
		"move":
			act.touch_move(id, p)
		"up":
			act.touch_up(id, p)


func _mapping_pointer(e: InputEvent) -> void:
	if e.index != 0:
		return
	if e is InputEventScreenTouch:
		if e.pressed:
			drag_corner = -2
			var best := HANDLE_PICK
			for i in 5:
				var dd: float = Calib.points[i].distance_to(e.position)
				if dd < best:
					best = dd
					drag_corner = i
			if drag_corner >= 0:
				sel = drag_corner
			elif Calib.points[0].distance_to(e.position) < Calib.rim_radius():
				drag_corner = -1
			drag_last = e.position
		else:
			drag_corner = -2
	elif drag_corner != -2:
		var delta: Vector2 = e.position - drag_last
		drag_last = e.position
		if drag_corner == -1:
			for i in 5:
				Calib.points[i] += delta
		else:
			Calib.points[drag_corner] += delta
		_apply()


func _key(e: InputEventKey) -> void:
	if e.echo and not mapping:
		return
	match e.keycode:
		KEY_F1, KEY_M:
			if e.echo:
				return
			mapping = not mapping
			guide.visible = mapping
			vision.force_markers = mapping
			guide.queue_redraw()
			if not mapping:
				Calib.save()
				_toast("맵핑 저장됨")
			_update_cursor()
			_apply()
		KEY_F11:
			Calib.fullscreen = not Calib.fullscreen
			Calib.apply_window()
			Calib.save()
			_update_cursor()
		KEY_F2:
			Calib.screen = (DisplayServer.window_get_current_screen() + 1) % DisplayServer.get_screen_count()
			Calib.apply_window()
			Calib.save()
			_toast("모니터 %d" % (Calib.screen + 1))
		KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7, KEY_8, KEY_9:
			switch_to(e.keycode - KEY_1)
		KEY_TAB:
			if mapping:
				sel = (sel + 1) % 5
				overlay.queue_redraw()
			else:
				switch_to(idx + 1)
		KEY_A:
			auto_cycle = not auto_cycle
			_toast("자동 전환 " + ("켜짐" if auto_cycle else "꺼짐"))
		KEY_R:
			if mapping:
				Calib.reset_defaults()
				Calib.rotation_deg = 0.0
				_apply()
		KEY_ESCAPE:
			if e.shift_pressed:
				get_tree().quit()


func _update_cursor() -> void:
	var hide_cursor := Calib.fullscreen and not mapping
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN if hide_cursor else Input.MOUSE_MODE_VISIBLE


func _process(d: float) -> void:
	since_switch += d
	since_touch += d
	toast_t = maxf(0.0, toast_t - d)
	if mapping:
		_mapping_keys(d)
	elif auto_cycle and since_switch > CYCLE_SEC and since_touch > IDLE_SEC:
		switch_to(idx + 1)
	if toast_t > 0.0 or mapping:
		overlay.queue_redraw()


func _mapping_keys(d: float) -> void:
	var fast := 5.0 if Input.is_key_pressed(KEY_SHIFT) else 1.0
	var mv := Vector2(
		float(Input.is_key_pressed(KEY_RIGHT)) - float(Input.is_key_pressed(KEY_LEFT)),
		float(Input.is_key_pressed(KEY_DOWN)) - float(Input.is_key_pressed(KEY_UP))) * 60.0 * fast * d
	var grow := float(Input.is_key_pressed(KEY_EQUAL) or Input.is_key_pressed(KEY_KP_ADD) or Input.is_key_pressed(KEY_PAGEUP)) \
		- float(Input.is_key_pressed(KEY_MINUS) or Input.is_key_pressed(KEY_KP_SUBTRACT) or Input.is_key_pressed(KEY_PAGEDOWN))
	var rot := float(Input.is_key_pressed(KEY_E)) - float(Input.is_key_pressed(KEY_Q))
	if mv == Vector2.ZERO and grow == 0.0 and rot == 0.0:
		return
	if Input.is_key_pressed(KEY_CTRL):
		for i in 5:
			Calib.points[i] += mv
	else:
		Calib.points[sel] += mv
	if grow != 0.0:  # 테두리 4점을 중심점 기준으로 함께 키우기/줄이기
		var c := Calib.points[0]
		var k := 1.0 + grow * 0.4 * fast * d
		for i in range(1, 5):
			Calib.points[i] = c + (Calib.points[i] - c) * k
	Calib.rotation_deg = fposmod(Calib.rotation_deg + rot * 30.0 * fast * d, 360.0)
	_apply()


func _toast(s: String) -> void:
	toast = s
	toast_t = 2.5


## 맵핑 가이드: 놀이 화면 안에 그려져서 원근 변환을 그대로 따라감
func _draw_guide() -> void:
	var cy := Color(0.3, 1.0, 1.0)
	guide.draw_arc(Vector2.ZERO, 498.0, 0.0, TAU, 128, Color.WHITE, 6.0, true)
	guide.draw_arc(Vector2.ZERO, 250.0, 0.0, TAU, 96, cy, 2.0, true)
	for k in 12:
		var a := k * TAU / 12.0
		guide.draw_line(Vector2.from_angle(a) * 60.0, Vector2.from_angle(a) * 498.0, Color(0.3, 1.0, 1.0, 0.5), 2.0)
	guide.draw_circle(Vector2.ZERO, 10.0, cy)
	# 위쪽 표시(노란 화살표) — Q/E로 놀이 방향을 돌릴 때 기준
	guide.draw_colored_polygon(PackedVector2Array([Vector2(0, -470), Vector2(-30, -420), Vector2(30, -420)]), Color.YELLOW)
	# 웹캠 보정 마커는 vision_input.gd 가 그림 (맵핑 중 또는 웹캠 보정 중에 표시)


func _draw_overlay() -> void:
	var white := Color(1, 1, 1, 0.95)
	if mapping:
		var ps := Calib.points
		for i in range(1, 5):
			overlay.draw_line(ps[0], ps[i], Color(1, 1, 1, 0.35), 2.0, true)
		for i in 5:
			var on := i == sel
			var hc := Color(1, 0.85, 0.1) if on else (Color(1, 0.35, 0.35) if i == 0 else Color(1, 1, 1, 0.85))
			# 십자 조준점: 실제 스티커에 정확히 맞추기 쉽게
			overlay.draw_arc(ps[i], 18.0 if on else 14.0, 0.0, TAU, 32, hc, 3.0, true)
			overlay.draw_line(ps[i] - Vector2(26, 0), ps[i] + Vector2(26, 0), hc, 2.0)
			overlay.draw_line(ps[i] - Vector2(0, 26), ps[i] + Vector2(0, 26), hc, 2.0)
			overlay.draw_string_outline(font, ps[i] + Vector2(14, -16), Calib.NAMES[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 20, 6, Color.BLACK)
			overlay.draw_string(font, ps[i] + Vector2(14, -16), Calib.NAMES[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 20, hc)
		var lines := [
			"[프로젝션 맵핑 - 5점]  테이블 정중앙과 테두리 12·3·6·9시에 스티커를 붙이고, 십자 5개를 스티커에 맞추세요.   F1: 저장 후 닫기",
			"마우스: 십자 끌기 / 원 안쪽 끌면 전체 이동   (중심을 맞춰야 안쪽이 틀어지지 않아요)",
			"Tab: 점 선택   방향키: 선택한 점 이동   Ctrl+방향키: 전체 이동",
			"+/- : 테두리 크기   Q/E: 놀이 방향 회전(노란 화살표)   Shift: 빠르게   R: 초기화",
			"F11: 전체화면   F2: 다음 모니터   1~9: 놀이 선택   A: 자동전환   Shift+Esc: 종료",
			"웹캠 인식: " + ("연결됨 (손 %d개)" % vision.active.size() if vision.connected else "없음") + "   — 색깔 점 1~4는 웹캠 보정용",
		]
		for i in lines.size():
			var p := Vector2(16, 30 + i * 26)
			overlay.draw_string_outline(font, p, lines[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 18, 6, Color.BLACK)
			overlay.draw_string(font, p, lines[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 18, white)
	if toast_t > 0.0:
		var col := white
		col.a = clampf(toast_t, 0.0, 1.0) * 0.9
		var y := get_viewport_rect().size.y - 20.0
		overlay.draw_string_outline(font, Vector2(16, y), toast, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, 6, Color(0, 0, 0, col.a))
		overlay.draw_string(font, Vector2(16, y), toast, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, col)
