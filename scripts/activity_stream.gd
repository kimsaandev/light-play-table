extends "res://scripts/activity.gd"
## 시냇물 놀이 (극사실 3D)
## - 진짜 3D 강바닥(모래·자갈 수백 개·바위) 위로 흐르는 수면
## - 물을 만지면 파문이 퍼지고(수면 메시가 실제로 출렁임) 바위에 반사, 바닥 빛무늬도 동그랗게 모였다 퍼짐
## - 손을 대고 있으면 물이 손을 피해 갈라져 흐르고 물살 꼬리가 생김
## - 웹캠/Kinect 손은 '닿음'이 아니라 '손 영역'으로 반응: 움직인 곳 = 물결, 머문 곳 = 장애물·거품 띠
## - 바위 3개를 끌어 옮기면 물길·거품·물살 꼬리가 바뀜
## 수면: 깊이 기반 흡수·산란, 화면 굴절, 프레넬 반사, 햇빛 반짝임, 교차 거품 (stream/shaders3d.gd)

const Sim := preload("res://scripts/stream/shaders.gd")
const S3 := preload("res://scripts/stream/shaders3d.gd")
const SIZE := 1024           # 3D 화면 해상도
const SIM_RES := 512         # 파문 격자
const SIM_SIZE := 10.24      # 파문 격자가 덮는 월드 크기
const WATER_Y := 0.6
const MAX_DROPS := 16
const MAX_OBST := 12
const VISION_ID := 100       # vision_input.gd ID_OFFSET 이상은 웹캠 손
const FINGER_R := 0.2        # 마우스·터치 손가락을 손 영역으로 볼 때 반지름(월드)

var view: SubViewport
var cam: Camera3D
var world: Node3D
var sim := []                # [SubViewport, ShaderMaterial] x 2 (핑퐁)
var frame := 0
var water_mat: ShaderMaterial
var lit_mats: Array[ShaderMaterial] = []   # 빛무늬를 받는 재질 (바닥·자갈·바위)
var rocks := []              # {node: Node3D, r: float, seed: float}
var drags := {}              # 터치 id -> {rock, off: Vector3}
var fingers := {}            # 터치 id -> {p: Vector2 테이블, w: Vector3 월드}
var drops: Array[Vector4] = []
var masks := []              # [SubViewport, Node2D] x 2 — 손·물체 영역 (번갈아 갱신, 차이 = 움직임)
var mask_px: Array[PackedVector2Array] = []   # 이번 프레임 손 영역 (파문 격자 픽셀 좌표)
var flow := Vector2(0.55, 0.13)
var next_rain := 1.5
var rng := RandomNumberGenerator.new()
var sun: DirectionalLight3D


func _ready() -> void:
	rng.seed = 11
	for i in 2:
		sim.append(_make_sim())
	sim[0][1].set_shader_parameter("prev", sim[1][0].get_texture())
	sim[1][1].set_shader_parameter("prev", sim[0][0].get_texture())
	for i in 2:
		masks.append(_make_mask())
	for i in 2:
		sim[i][1].set_shader_parameter("mask_a", masks[0][0].get_texture())
		sim[i][1].set_shader_parameter("mask_b", masks[1][0].get_texture())
	_build_view()
	_build_bed()
	_build_rocks()
	_build_water()
	Sfx.ambient(true, "stream")


func _exit_tree() -> void:
	Sfx.ambient(false, "stream")


# ------------------------------------------------------------------ 구성

func _make_sim() -> Array:
	var vp := SubViewport.new()
	vp.size = Vector2i(SIM_RES, SIM_RES)
	vp.use_hdr_2d = true
	vp.disable_3d = true
	vp.transparent_bg = false
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	var sh := Shader.new()
	sh.code = Sim.SIM
	var m := ShaderMaterial.new()
	m.shader = sh
	m.set_shader_parameter("texel", Vector2.ONE / SIM_RES)
	var cr := ColorRect.new()
	cr.size = Vector2(SIM_RES, SIM_RES)
	cr.material = m
	vp.add_child(cr)
	add_child(vp)
	return [vp, m]


func _make_mask() -> Array:
	var vp := SubViewport.new()
	vp.size = Vector2i(SIM_RES, SIM_RES)
	vp.disable_3d = true
	vp.transparent_bg = false
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	var n := Node2D.new()
	n.draw.connect(_draw_mask.bind(n))
	vp.add_child(n)
	add_child(vp)
	return [vp, n]


func _draw_mask(n: Node2D) -> void:
	for poly in mask_px:
		if poly.size() >= 3 and not Geometry2D.triangulate_polygon(poly).is_empty():
			n.draw_colored_polygon(poly, Color.WHITE)


func _build_view() -> void:
	view = SubViewport.new()
	view.size = Vector2i(SIZE, SIZE)
	view.own_world_3d = true
	view.msaa_3d = Viewport.MSAA_4X
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(view)
	world = Node3D.new()
	view.add_child(world)
	cam = Camera3D.new()
	cam.fov = 40.0
	cam.near = 1.0
	cam.far = 40.0
	world.add_child(cam)
	cam.look_at_from_position(Vector3(0, 14, 0), Vector3.ZERO, Vector3(0, 0, -1))

	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.05, 0.07, 0.08)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.75, 0.78, 0.75)
	env.ambient_light_energy = 0.4
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.0
	env.glow_enabled = true
	env.glow_intensity = 0.5
	env.glow_hdr_threshold = 1.2
	env.ssao_enabled = true
	env.ssao_radius = 0.5
	env.ssao_intensity = 1.8
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.1
	var we := WorldEnvironment.new()
	we.environment = env
	world.add_child(we)

	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-58, 32, 0)
	sun.light_color = Color(1.0, 0.96, 0.88)
	sun.light_energy = 1.35
	sun.shadow_enabled = true
	sun.shadow_blur = 1.5
	sun.directional_shadow_max_distance = 30.0
	world.add_child(sun)


func _mat(code: String) -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = code
	var m := ShaderMaterial.new()
	m.shader = sh
	m.set_shader_parameter("sim_size", SIM_SIZE)
	m.set_shader_parameter("wave_texel", Vector2.ONE / SIM_RES)
	m.set_shader_parameter("water_level", WATER_Y)
	return m


func _build_bed() -> void:
	var floor_mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(13, 13)
	pm.subdivide_width = 120
	pm.subdivide_depth = 120
	floor_mi.mesh = pm
	var fm := _mat(S3.BED)
	fm.set_shader_parameter("dunes", true)
	floor_mi.material_override = fm
	lit_mats.append(fm)
	world.add_child(floor_mi)

	# 자갈 (MultiMesh 한 번에): 납작하고 둥근 돌 수백 개
	var pebble := SphereMesh.new()
	pebble.radial_segments = 14
	pebble.rings = 7
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = pebble
	var count := 1800
	mm.instance_count = count
	var palette := [Color(0.42, 0.4, 0.35), Color(0.55, 0.48, 0.38), Color(0.3, 0.29, 0.27),
		Color(0.6, 0.55, 0.46), Color(0.28, 0.34, 0.22), Color(0.5, 0.4, 0.3), Color(0.18, 0.18, 0.19)]
	for i in count:
		var a := rng.randf() * TAU
		var r := sqrt(rng.randf()) * 5.6
		var big := rng.randf() < 0.05
		var sx := rng.randf_range(0.1, 0.3) * (2.4 if big else 1.0)
		var sz := sx * rng.randf_range(0.6, 1.0)
		var sy := sx * rng.randf_range(0.3, 0.48)
		var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(sx, sy, sz))
		b = Basis(Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)).normalized(), rng.randf_range(-0.2, 0.2)) * b
		mm.set_instance_transform(i, Transform3D(b, Vector3(cos(a) * r, -sy * 0.05, sin(a) * r)))  # 모래에 반쯤 묻힘
		var c: Color = palette[rng.randi() % palette.size()]
		mm.set_instance_color(i, c * rng.randf_range(0.6, 0.85))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	var pmat := _mat(S3.BED)
	pmat.set_shader_parameter("use_vcol", true)
	mmi.material_override = pmat
	lit_mats.append(pmat)
	world.add_child(mmi)


func _build_rocks() -> void:
	var defs := [[Vector3(-1.7, 0, -0.9), 0.85, 1.3], [Vector3(1.2, 0, 1.4), 0.7, 4.1], [Vector3(1.9, 0, -1.8), 0.6, 7.7]]
	for d in defs:
		var node := Node3D.new()
		node.position = d[0]
		world.add_child(node)
		var mi := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 1.0
		sm.height = 2.0
		sm.radial_segments = 64
		sm.rings = 32
		mi.mesh = sm
		var r: float = d[1]
		mi.scale = Vector3(r, r * 0.72, r * 0.9)
		mi.position = Vector3(0, r * 0.32, 0)
		mi.rotation.y = rng.randf() * TAU
		var m := _mat(S3.ROCK)
		m.set_shader_parameter("seed", d[2])
		mi.material_override = m
		lit_mats.append(m)
		node.add_child(mi)
		rocks.append({node = node, r = r, seed = d[2]})


func _build_water() -> void:
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(SIM_SIZE, SIM_SIZE)
	pm.subdivide_width = 255
	pm.subdivide_depth = 255
	mi.mesh = pm
	mi.position = Vector3(0, WATER_Y, 0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.extra_cull_margin = 1.0
	water_mat = _mat(S3.WATER)
	water_mat.set_shader_parameter("sun_dir", sun.global_transform.basis.z)
	mi.material_override = water_mat
	world.add_child(mi)


# ------------------------------------------------------------------ 좌표

func world_at(p: Vector2, h: float) -> Vector3:
	var px := (p + Vector2(500, 500)) * (SIZE / 1000.0)
	var o := cam.project_ray_origin(px)
	var dir := cam.project_ray_normal(px)
	if absf(dir.y) < 0.0001:
		return Vector3(o.x, h, o.z)
	return o + dir * ((h - o.y) / dir.y)


func table_at(w: Vector3) -> Vector2:
	return cam.unproject_position(w) * (1000.0 / SIZE) - Vector2(500, 500)


func _uv(w: Vector3) -> Vector2:
	return Vector2(w.x, w.z) / SIM_SIZE + Vector2(0.5, 0.5)


## 파문: w = 수면 위 점, r = 반지름(월드), s = 세기
func _drop(w: Vector3, r: float, s: float) -> void:
	if drops.size() >= MAX_DROPS:
		return
	var uv := _uv(w)
	drops.append(Vector4(uv.x, uv.y, r / SIM_SIZE, s))


# ------------------------------------------------------------------ 입력

func touch_down(id: int, p: Vector2) -> void:
	for rk in rocks:
		var top: Vector3 = rk.node.global_position + Vector3(0, rk.r * 0.8, 0)
		if table_at(top).distance_to(p) < rk.r * 85.0:
			var w := world_at(p, rk.r * 0.8)
			drags[id] = {rock = rk, off = rk.node.position - Vector3(w.x, 0, w.z)}
			Sfx.stone()
			return
	if id >= VISION_ID:
		return  # 웹캠 손: 물 반응은 손 영역(마스크)이 담당
	var w := world_at(p, WATER_Y)
	fingers[id] = {p = p, w = w}
	_drop(w, 0.22, 1.0)
	Sfx.plop()


func touch_move(id: int, p: Vector2) -> void:
	if drags.has(id):
		var dg: Dictionary = drags[id]
		var rk: Dictionary = dg.rock
		var w := world_at(p, rk.r * 0.8)
		var np: Vector3 = Vector3(w.x, 0, w.z) + dg.off
		var flat := Vector2(np.x, np.z).limit_length(4.3 - rk.r)
		np = Vector3(flat.x, 0, flat.y)
		var mv: Vector3 = np - rk.node.position
		rk.node.position = np
		if mv.length() > 0.01:  # 바위가 밀어내는 물결
			_drop(np + mv.normalized() * rk.r * 1.05 + Vector3(0, WATER_Y, 0), 0.2, clampf(mv.length() * 3.0, 0.05, 0.6))
		_separate(rk)
		return
	if id >= VISION_ID:
		return
	if not fingers.has(id):
		touch_down(id, p)
		return
	var f: Dictionary = fingers[id]
	f.p = p
	f.w = world_at(p, WATER_Y)  # 움직임 물결은 손 영역 마스크가 만듦


func touch_up(id: int, _p: Vector2) -> void:
	drags.erase(id)
	fingers.erase(id)


func _separate(rk: Dictionary) -> void:
	for o in rocks:
		if o == rk:
			continue
		var d: Vector3 = o.node.position - rk.node.position
		d.y = 0.0
		var need: float = (o.r + rk.r) * 0.95
		if d.length() < need and d.length() > 0.001:
			var np: Vector3 = rk.node.position + d.normalized() * need
			var flat := Vector2(np.x, np.z).limit_length(4.3 - o.r)
			o.node.position = Vector3(flat.x, 0, flat.y)


# ------------------------------------------------------------------ 매 프레임

func tick(d: float) -> void:
	var dirn := Vector3(flow.x, 0, flow.y).normalized()
	for rk in rocks:  # 물살에 부딪히는 바위 앞의 잔물결
		_drop(rk.node.position - dirn * rk.r * 1.05 + Vector3(0, WATER_Y, 0), 0.1, 0.05 * sin(t * 9.0 + rk.seed))
	next_rain -= d
	if next_rain <= 0.0:
		next_rain = randf_range(0.8, 2.2)
		var a := randf() * TAU
		var r := randf_range(0.0, 4.0)
		_drop(Vector3(cos(a) * r, WATER_Y, sin(a) * r), 0.09, 0.35)

	# 파문 시뮬레이션 한 단계
	frame += 1
	var cur: Array = sim[frame % 2]
	var m: ShaderMaterial = cur[1]
	m.set_shader_parameter("init", frame < 4)
	var dr := PackedVector4Array()
	for i in MAX_DROPS:
		dr.append(drops[i] if i < drops.size() else Vector4.ZERO)
	m.set_shader_parameter("drops", dr)
	var walls := PackedVector4Array()
	for i in 8:
		if i < rocks.size():
			var uv := _uv(rocks[i].node.position)
			walls.append(Vector4(uv.x, uv.y, rocks[i].r * 0.8 / SIM_SIZE, 0.0))
		else:
			walls.append(Vector4.ZERO)
	m.set_shader_parameter("walls", walls)
	cur[0].render_target_update_mode = SubViewport.UPDATE_ONCE
	drops.clear()

	# 손 영역 마스크 갱신 (두 장 번갈아 → 파문 셰이더가 차이로 움직임을 앎)
	var areas := _hand_areas()
	mask_px.clear()
	for a in areas:
		var px := PackedVector2Array()
		for q in a:
			px.append((q / SIM_SIZE + Vector2(0.5, 0.5)) * SIM_RES)
		mask_px.append(px)
	var mk: Array = masks[frame % 2]
	mk[1].queue_redraw()
	mk[0].render_target_update_mode = SubViewport.UPDATE_ONCE

	var tex: Texture2D = cur[0].get_texture()
	var obst := PackedVector4Array()
	for rk in rocks:
		var rp: Vector3 = rk.node.position
		obst.append(Vector4(rp.x, rp.z, rk.r * 0.92, 1.0))
	for a in areas:  # 손 영역은 같은 넓이의 원으로 보고 물이 돌아 흐름
		if obst.size() >= MAX_OBST:
			break
		var c := Vector2.ZERO
		for q in a:
			c += q
		c /= a.size()
		var area := absf(_area(a))
		obst.append(Vector4(c.x, c.y, sqrt(area / PI) * 1.05, 0.5))
	while obst.size() < MAX_OBST:
		obst.append(Vector4.ZERO)
	water_mat.set_shader_parameter("wave", tex)
	water_mat.set_shader_parameter("mask", mk[0].get_texture())
	water_mat.set_shader_parameter("time_s", t)
	water_mat.set_shader_parameter("flow", flow)
	water_mat.set_shader_parameter("obst", obst)
	for lm in lit_mats:
		lm.set_shader_parameter("wave", tex)
		lm.set_shader_parameter("time_s", t)


## 손 영역들 (월드 xz 다각형): 웹캠/Kinect가 보낸 영역 + 마우스·터치 손가락(작은 원)
func _hand_areas() -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	if vision != null:
		for poly in vision.hands:
			var a := PackedVector2Array()
			for p in poly:
				var w := world_at(p, WATER_Y)
				a.append(Vector2(w.x, w.z))
			out.append(a)
	for id in fingers:
		var fw: Vector3 = fingers[id].w
		var a := PackedVector2Array()
		for k in 14:
			a.append(Vector2(fw.x, fw.z) + Vector2.from_angle(k * TAU / 14.0) * FINGER_R)
		out.append(a)
	return out


static func _area(poly: PackedVector2Array) -> float:
	var s := 0.0
	for i in poly.size():
		var a := poly[i]
		var b := poly[(i + 1) % poly.size()]
		s += a.x * b.y - b.x * a.y
	return s * 0.5


func _draw() -> void:
	if view != null:
		draw_texture_rect(view.get_texture(), Rect2(-R, -R, R * 2.0, R * 2.0), false)
