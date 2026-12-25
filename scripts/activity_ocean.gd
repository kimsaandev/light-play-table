extends "res://scripts/activity.gd"
## 바닷속 친구들 (3D)
## 위에서 내려다본 바닷속. 돌고래 4마리, 엄마·아기 가오리, 물고기 떼, 해초, 산호.
## - 손을 올리면 가까운 돌고래가 헤엄쳐 와서 손 주변을 빙글빙글
## - 돌고래를 만지면 공중제비 + 웃음소리, 가오리를 만지면 재주넘기
## (코드 안의 sharks 변수/shark.gd 는 '손 따라오는 친구' 역할 이름. 기본 그림은 돌고래)
## - 물을 만지면 거품이 보글보글 + 물결 파문, 물고기 떼는 흩어졌다 다시 모임
## 렌더링: 3D SubViewport(글로우·안개·SSAO·피사계심도) → 2D 후처리(굴절·파문·색수차·비네팅)

const Shaders := preload("res://scripts/ocean/shaders.gd")
const SharkScript := preload("res://scripts/ocean/shark.gd")
const MantaScript := preload("res://scripts/ocean/manta.gd")
const OctopusScript := preload("res://scripts/ocean/octopus.gd")
const CrabScript := preload("res://scripts/ocean/crab.gd")
const TurtleScript := preload("res://scripts/ocean/turtle.gd")
const JellyScript := preload("res://scripts/ocean/jellyfish.gd")
const PufferScript := preload("res://scripts/ocean/pufferfish.gd")
const Art := preload("res://scripts/ocean/art2d.gd")
const Parts := preload("res://scripts/ocean/parts.gd")
## characters/ 폴더에 이 이름의 PNG를 넣으면 기본 그림 대신 사용 (옆모습은 오른쪽을 보게)
## 그림 파일이 하나라도 있으면 "파일이 있는 캐릭터만" 등장 (상어 수 = shark_0, shark_1, ... 파일 수)
const SPRITE_KEYS := ["shark", "shark_0", "shark_1", "shark_2", "shark_3", "shark_4", "shark_5", "shark_6",
	"shark_7", "manta", "manta_baby", "octopus", "crab", "turtle", "tutle", "jelly", "jelly_0", "jelly_1",
	"puffer", "fish"]

const SIZE := 1024
## 기본 그림(파일 없을 때)은 상어가 아니라 돌고래 4마리로 그림 (art2d.gd dolphin)
const SHARK_COLORS := [Color(0.5, 0.74, 0.98), Color(0.45, 0.84, 0.82), Color(0.72, 0.66, 0.98), Color(0.98, 0.68, 0.78)]
const SHARK_PITCH := [1.0, 1.12, 1.26, 1.5, 1.68, 0.9, 1.35, 1.8]
const FISH := 18

var sub: SubViewport
var cam: Camera3D
var world: Node3D
var post: ShaderMaterial
var sharks := []
var mantas := []
var friends := []  # 문어·꽃게·거북이·해파리·복어 (공통: step, poke, hit_px, fx_color)
var mm: MultiMesh
var fish_pos: Array[Vector3] = []
var fish_dir: Array[Vector3] = []
var fish_col: Array[Color] = []
var fish_mi: MultiMeshInstance3D
var school_c := Vector3(0, 1.1, 0)
var school_flee := Vector3.ZERO
var scatter := 0.0
var bubble_pool: Array[GPUParticles3D] = []
var bubble_next := 0
var ripples := []
var touches := {}  # id -> {p: Vector2, fx: float}
var rng := RandomNumberGenerator.new()
var stickers: Node2D        # 2D 캐릭터 레이어 (후처리 셰이더 영향 없음)
var textures := {}          # 키 -> Texture2D (characters/*.png)
var facing := {}            # 노드 id -> 1 / -1 (좌우 방향, 깜빡임 방지)
var use_files := false      # characters/ 에 그림이 있으면 그 캐릭터만 등장
var fish_on := true


func _ready() -> void:
	rng.seed = 7
	_build_viewport()
	_load_textures()
	use_files = not textures.is_empty()
	_build_environment()
	_build_floor_and_decor()
	_build_creatures()
	_build_particles()
	var sh := Shader.new()
	sh.code = Shaders.POST
	post = ShaderMaterial.new()
	post.shader = sh
	material = post
	stickers = Node2D.new()
	stickers.draw.connect(_draw_stickers)
	add_child(stickers)
	for n in sharks + mantas + friends:
		_shadow_only(n)
	Sfx.ambient(true)


func _exit_tree() -> void:
	Sfx.ambient(false)


# ------------------------------------------------------------------ 구성

func _build_viewport() -> void:
	sub = SubViewport.new()
	sub.size = Vector2i(SIZE, SIZE)
	sub.own_world_3d = true
	sub.msaa_3d = Viewport.MSAA_4X
	sub.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(sub)
	world = Node3D.new()
	sub.add_child(world)
	cam = Camera3D.new()
	cam.fov = 40.0
	world.add_child(cam)
	# 화면 위쪽 = -Z, 오른쪽 = +X (테이블 좌표와 같은 방향)
	cam.look_at_from_position(Vector3(0, 14, 0), Vector3.ZERO, Vector3(0, 0, -1))


func _build_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.1, 0.55, 0.85)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.55, 0.8, 1.0)
	env.ambient_light_energy = 0.7
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 0.95
	env.glow_enabled = true
	env.glow_intensity = 0.6
	env.glow_bloom = 0.06
	env.glow_hdr_threshold = 1.3
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	env.fog_enabled = true
	env.fog_light_color = Color(0.2, 0.7, 1.0)
	env.fog_density = 0.008
	env.fog_height = 1.2
	env.fog_height_density = 0.0
	env.ssao_enabled = true
	env.ssao_radius = 0.8
	env.ssao_intensity = 1.0
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.25
	env.adjustment_contrast = 1.0
	var we := WorldEnvironment.new()
	we.environment = env
	world.add_child(we)

	var attrs := CameraAttributesPractical.new()
	attrs.dof_blur_far_enabled = true
	attrs.dof_blur_far_distance = 12.6
	attrs.dof_blur_far_transition = 2.5
	attrs.dof_blur_amount = 0.025
	cam.attributes = attrs

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-62, 25, 0)
	sun.light_color = Color(1.0, 0.97, 0.88)
	sun.light_energy = 1.0
	sun.shadow_enabled = true
	sun.shadow_blur = 2.0
	sun.directional_shadow_max_distance = 30.0
	world.add_child(sun)


func _shader_mat(code: String) -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = code
	var m := ShaderMaterial.new()
	m.shader = sh
	return m


func _std(c: Color, rough := 0.6, glow := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	if glow > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = glow
	return m


func _add_mesh(mesh: Mesh, mat: Material, pos: Vector3, scl := Vector3.ONE, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	mi.scale = scl
	world.add_child(mi)
	return mi


func _ring_pos(r0: float, r1: float, y := 0.0) -> Vector3:
	var a := rng.randf() * TAU
	var r := rng.randf_range(r0, r1)
	return Vector3(cos(a) * r, y, sin(a) * r)


func _build_floor_and_decor() -> void:
	# 노란 모래 바닥 (참고: 밝은 만화풍 바닷속)
	var pm := PlaneMesh.new()
	pm.size = Vector2(13, 13)
	pm.subdivide_width = 90
	pm.subdivide_depth = 90
	var floor_mat := _shader_mat(Shaders.FLOOR)
	floor_mat.set_shader_parameter("sand_a", Color(0.95, 0.8, 0.38))
	floor_mat.set_shader_parameter("sand_b", Color(0.88, 0.66, 0.28))
	floor_mat.set_shader_parameter("caustic_strength", 0.5)
	_add_mesh(pm, floor_mat, Vector3.ZERO)

	var ball := SphereMesh.new()
	ball.radial_segments = 20
	ball.rings = 10
	# 회색 조약돌
	var pebble := _std(Color(0.66, 0.68, 0.72), 0.8)
	for i in 12:
		var s := rng.randf_range(0.35, 0.7)
		_add_mesh(ball, pebble, _ring_pos(3.6, 4.8, 0.05), Vector3(1.0, 0.45, 0.8) * s, Vector3(0, rng.randf() * TAU, 0))
	# 청록 관 산호 (위에서 보면 구멍 뚫린 동그라미들)
	for i in 4:
		_tube_coral(_ring_pos(3.4, 4.5), Color(0.3, 0.78, 0.72))
	# 분홍·보라·주황 가지 산호
	var branch_cols := [Color(1.0, 0.45, 0.68), Color(0.68, 0.52, 0.95), Color(1.0, 0.6, 0.35), Color(0.95, 0.5, 0.85)]
	for i in 9:
		_branch_coral(_ring_pos(3.3, 4.6), branch_cols[i % branch_cols.size()])
	# 초록 해초
	var weed_a := _shader_mat(Shaders.WEED)
	weed_a.set_shader_parameter("base_col", Color(0.15, 0.6, 0.25))
	weed_a.set_shader_parameter("tip_col", Color(0.55, 0.95, 0.4))
	var weed_b := _shader_mat(Shaders.WEED)
	weed_b.set_shader_parameter("base_col", Color(0.1, 0.55, 0.4))
	weed_b.set_shader_parameter("tip_col", Color(0.45, 0.9, 0.6))
	for i in 22:
		var mi := _add_mesh(_weed_mesh(rng.randf_range(1.3, 2.3), 0.24), weed_a if i % 2 == 0 else weed_b, _ring_pos(3.4, 4.7))
		mi.rotation.y = rng.randf() * TAU
		mi.rotate_object_local(Vector3.RIGHT, rng.randf_range(0.6, 1.0))  # 위에서 보이도록 눕힘
	# 불가사리
	var star_cols := [Color(1.0, 0.45, 0.35), Color(1.0, 0.4, 0.6), Color(1.0, 0.7, 0.25)]
	for i in 5:
		var st := _std(star_cols[i % star_cols.size()], 0.7)
		st.cull_mode = BaseMaterial3D.CULL_DISABLED
		_add_mesh(_star_mesh(0.3), st, _ring_pos(2.6, 4.0, 0.12), Vector3.ONE * rng.randf_range(0.8, 1.2), Vector3(0, rng.randf() * TAU, 0))


func _toon(c: Color) -> StandardMaterial3D:
	var m := _std(c, 0.55)
	m.rim_enabled = true
	m.rim = 0.4
	return m


## 관 산호: 굵기가 다른 원통 여러 개, 윗면에 어두운 구멍
func _tube_coral(c: Vector3, col: Color) -> void:
	var body := _toon(col)
	var hole := _std(col.darkened(0.45), 0.9)
	for k in rng.randi_range(4, 6):
		var r := rng.randf_range(0.09, 0.15)
		var h := rng.randf_range(0.4, 1.0)
		var off := Vector3(rng.randf_range(-0.3, 0.3), 0, rng.randf_range(-0.3, 0.3))
		var cm := CylinderMesh.new()
		cm.top_radius = r
		cm.bottom_radius = r * 1.1
		cm.height = h
		cm.radial_segments = 16
		_add_mesh(cm, body, c + off + Vector3(0, h / 2.0, 0))
		var cap := CylinderMesh.new()
		cap.top_radius = r * 0.6
		cap.bottom_radius = r * 0.6
		cap.height = 0.02
		cap.radial_segments = 16
		_add_mesh(cap, hole, c + off + Vector3(0, h + 0.005, 0))


## 가지 산호: 바깥으로 뻗는 가지 + 끝에 동글동글
func _branch_coral(c: Vector3, col: Color) -> void:
	var body := _toon(col)
	var tip := _toon(col.lightened(0.25))
	var n := rng.randi_range(4, 6)
	var yaw0 := rng.randf() * TAU
	for k in n:
		var yaw := yaw0 + k * TAU / n + rng.randf_range(-0.3, 0.3)
		var dir := Vector3(cos(yaw), 0, sin(yaw))
		var tilt := rng.randf_range(0.6, 1.0)
		var len := rng.randf_range(0.45, 0.7)
		var axis := Vector3(sin(tilt) * dir.x, cos(tilt), sin(tilt) * dir.z)
		_capsule(c + axis * len / 2.0, axis, len, 0.06, body)
		var end := c + axis * len
		_add_mesh(Parts.sphere(), tip, end, Vector3.ONE * 0.13)
		# 작은 곁가지
		var side := Vector3(-dir.z, 0, dir.x) * (1.0 if k % 2 == 0 else -1.0)
		var axis2 := (axis + side * 0.8).normalized()
		var mid := c + axis * len * 0.55
		_capsule(mid + axis2 * 0.17, axis2, 0.34, 0.045, body)
		_add_mesh(Parts.sphere(), tip, mid + axis2 * 0.34, Vector3.ONE * 0.1)


func _capsule(center: Vector3, axis: Vector3, length: float, radius: float, m: Material) -> void:
	var cm := CapsuleMesh.new()
	cm.radius = radius
	cm.height = length + radius * 2.0
	cm.radial_segments = 10
	cm.rings = 4
	var mi := _add_mesh(cm, m, center)
	var n := axis.normalized()
	if absf(n.dot(Vector3.UP)) < 0.999:
		mi.quaternion = Quaternion(Vector3.UP, n)


func _weed_mesh(h: float, w: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var seg := 10
	for i in seg:
		var y0 := h * i / seg
		var y1 := h * (i + 1) / seg
		var w0 := w * (1.0 - 0.7 * float(i) / seg)
		var w1 := w * (1.0 - 0.7 * float(i + 1) / seg)
		for v in [Vector3(-w0 / 2, y0, 0), Vector3(w0 / 2, y0, 0), Vector3(w1 / 2, y1, 0),
				Vector3(-w0 / 2, y0, 0), Vector3(w1 / 2, y1, 0), Vector3(-w1 / 2, y1, 0)]:
			st.set_uv(Vector2(0.0, v.y / h))
			st.add_vertex(v)
	st.generate_normals()
	return st.commit()


func _star_mesh(r: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pts: Array[Vector3] = []
	for i in 10:
		var rr := r if i % 2 == 0 else r * 0.45
		var a := i * TAU / 10.0
		pts.append(Vector3(cos(a) * rr, 0.0 if i % 2 == 0 else 0.04, sin(a) * rr))
	var c := Vector3(0, r * 0.35, 0)
	for i in 10:
		st.add_vertex(c)
		st.add_vertex(pts[i])
		st.add_vertex(pts[(i + 1) % 10])
	st.generate_normals()
	return st.commit()


func _fish_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var nose := Vector3(0, 0, -0.18)
	var l := Vector3(-0.07, 0, 0)
	var r := Vector3(0.07, 0, 0)
	var joint := Vector3(0, 0, 0.12)
	var top := Vector3(0, 0.045, -0.02)
	for tri in [[nose, l, top], [l, joint, top], [joint, r, top], [r, nose, top],
			[Vector3(0, 0.01, 0.1), Vector3(-0.07, 0.01, 0.22), Vector3(0.07, 0.01, 0.22)]]:
		for v in tri:
			st.add_vertex(v)
	st.generate_normals()
	return st.commit()


func _build_creatures() -> void:
	var n_sharks := SHARK_COLORS.size()
	if use_files:
		n_sharks = 0
		while textures.has("shark_%d" % n_sharks):
			n_sharks += 1
		if n_sharks == 0 and textures.has("shark"):
			n_sharks = 4
	for i in n_sharks:
		var s = SharkScript.new()
		s.color = SHARK_COLORS[i % SHARK_COLORS.size()]
		s.pitch = SHARK_PITCH[i % SHARK_PITCH.size()]
		var a := i * TAU / n_sharks
		s.position = Vector3(cos(a) * 2.0, 2.0, sin(a) * 2.0)
		world.add_child(s)
		sharks.append(s)
	var mom = null
	if _want(["manta"]):
		mom = MantaScript.new()
		mom.orbit_r = 3.0
		world.add_child(mom)
		mantas.append(mom)
	if _want(["manta_baby", "manta"]):
		var baby = MantaScript.new()
		baby.size_k = 0.55
		baby.leader = mom
		baby.orbit_r = 2.4
		baby.top_color = Color(0.45, 0.4, 0.8)
		baby.edge_color = Color(0.7, 0.65, 1.0)
		baby.position = Vector3(3.5, 1.1, 1.0)
		world.add_child(baby)
		mantas.append(baby)
	# 바다 친구들 (그림 파일이 있는 친구만)
	if _want(["octopus"]):
		var octo = OctopusScript.new()
		octo.position = Vector3(-2.3, 0.15, 1.7)
		octo.rotation.y = atan2(-2.3, 1.7)  # 가운데를 바라보게
		_add_friend(octo)
	if _want(["crab"]):
		var crab = CrabScript.new()
		crab.base_ang = -0.7
		_add_friend(crab)
	if _want(["turtle", "tutle"]):
		_add_friend(TurtleScript.new())
	var jcols := [Color(1.0, 0.6, 0.85), Color(0.6, 0.75, 1.0)]
	for i in 2:
		if _want(["jelly_%d" % i, "jelly"]):
			var j = JellyScript.new()
			j.tint = jcols[i]
			j.position = _ring_pos(1.0, 2.8, 2.8)
			_add_friend(j)
	if _want(["puffer"]):
		var puffer = PufferScript.new()
		puffer.position = Vector3(1.5, 1.8, -1.5)
		_add_friend(puffer)
	fish_on = _want(["fish"])
	# 물고기 떼 (MultiMesh 한 번에 그리기)
	mm = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = _fish_mesh()
	mm.instance_count = FISH
	var fm := StandardMaterial3D.new()
	fm.vertex_color_use_as_albedo = true
	fm.cull_mode = BaseMaterial3D.CULL_DISABLED
	fm.roughness = 0.35
	fm.rim_enabled = true
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = fm
	world.add_child(mmi)
	fish_mi = mmi
	mmi.visible = fish_on
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY  # 2D로 그리고 그림자만
	for i in FISH:
		var fc := Color.from_hsv(rng.randf_range(0.07, 0.15), 0.85, 1.0)
		mm.set_instance_color(i, fc)
		fish_col.append(fc)
		fish_dir.append(Vector3(0, 0, -1))
		fish_pos.append(school_c + Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)))


func _bubble_mesh() -> SphereMesh:
	var sm := SphereMesh.new()
	sm.radius = 0.05
	sm.height = 0.1
	sm.radial_segments = 12
	sm.rings = 6
	sm.material = _shader_mat(Shaders.BUBBLE)
	return sm


func _bubble_emitter(amount: int, one_shot: bool) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = amount
	p.lifetime = 1.6
	p.one_shot = one_shot
	p.explosiveness = 0.85 if one_shot else 0.0
	p.emitting = not one_shot
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 40.0
	pm.initial_velocity_min = 0.25
	pm.initial_velocity_max = 0.8
	pm.gravity = Vector3(0, 0.25, 0)
	pm.scale_min = 0.5
	pm.scale_max = 1.7
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.2
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.6
	pm.turbulence_noise_scale = 3.0
	p.process_material = pm
	p.draw_pass_1 = _bubble_mesh()
	p.visibility_aabb = AABB(Vector3(-5, -2, -5), Vector3(10, 12, 10))
	return p


## 그림 파일 모드면 해당 파일이 있을 때만 true, 아니면 항상 true(기본 그림)
func _want(keys: Array) -> bool:
	return not use_files or _tex(keys) != null


func _add_friend(f) -> void:
	world.add_child(f)
	friends.append(f)


func _build_particles() -> void:
	# 바닥 틈에서 계속 올라오는 거품
	for i in 4:
		var e := _bubble_emitter(6, false)
		e.lifetime = 3.0
		e.position = _ring_pos(2.5, 4.2, 0.2)
		world.add_child(e)
	# 터치용 거품 (돌려 쓰기)
	for i in 8:
		var e := _bubble_emitter(26, true)
		world.add_child(e)
		bubble_pool.append(e)
	# 반짝이는 플랑크톤
	var sp := GPUParticles3D.new()
	sp.amount = 90
	sp.lifetime = 7.0
	sp.preprocess = 7.0
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(4.5, 1.2, 4.5)
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 180.0
	pm.initial_velocity_min = 0.02
	pm.initial_velocity_max = 0.15
	pm.gravity = Vector3.ZERO
	pm.scale_min = 0.5
	pm.scale_max = 1.3
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.3
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1, 1, 1, 0))
	ramp.add_point(0.2, Color(1, 1, 1, 1))
	ramp.add_point(0.8, Color(1, 1, 1, 1))
	ramp.set_color(ramp.get_point_count() - 1, Color(1, 1, 1, 0))
	var rt := GradientTexture1D.new()
	rt.gradient = ramp
	pm.color_ramp = rt
	sp.process_material = pm
	sp.position = Vector3(0, 2.2, 0)
	var q := QuadMesh.new()
	q.size = Vector2(0.09, 0.09)
	var dot := Gradient.new()
	dot.set_color(0, Color(1, 1, 1, 1))
	dot.set_color(1, Color(1, 1, 1, 0))
	var dt := GradientTexture2D.new()
	dt.gradient = dot
	dt.fill = GradientTexture2D.FILL_RADIAL
	dt.fill_from = Vector2(0.5, 0.5)
	dt.fill_to = Vector2(1.0, 0.5)
	var qm := StandardMaterial3D.new()
	qm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	qm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	qm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	qm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	qm.vertex_color_use_as_albedo = true
	qm.albedo_color = Color(1.0, 0.95, 0.75)
	qm.albedo_texture = dt
	q.material = qm
	sp.draw_pass_1 = q
	sp.visibility_aabb = AABB(Vector3(-6, -3, -6), Vector3(12, 6, 12))
	world.add_child(sp)


# ------------------------------------------------------------------ 좌표 변환

## 테이블 좌표 → 3D 공간에서 높이 h 평면 위의 점 (카메라 광선과 교차)
func world_at(p: Vector2, h: float) -> Vector3:
	var px := (p + Vector2(500, 500)) * (SIZE / 1000.0)
	var o := cam.project_ray_origin(px)
	var dir := cam.project_ray_normal(px)
	if absf(dir.y) < 0.0001:
		return Vector3(o.x, h, o.z)
	return o + dir * ((h - o.y) / dir.y)


## 3D 점 → 화면(테이블 좌표)에서 보이는 위치
func table_at(w: Vector3) -> Vector2:
	return cam.unproject_position(w) * (1000.0 / SIZE) - Vector2(500, 500)


# ------------------------------------------------------------------ 입력

func touch_down(id: int, p: Vector2) -> void:
	touches[id] = {p = p, fx = t}
	_splash(p, 1.0)
	_poke(p)


func touch_move(id: int, p: Vector2) -> void:
	if not touches.has(id):
		touch_down(id, p)
		return
	var tc: Dictionary = touches[id]
	if tc.p.distance_to(p) > 40.0 and t - tc.fx > 0.2:
		tc.fx = t
		_splash(p, 0.5)
	tc.p = p
	_poke(p)


func touch_up(id: int, _p: Vector2) -> void:
	touches.erase(id)


func _splash(p: Vector2, s: float) -> void:
	ripples.push_front({uv = (p + Vector2(500, 500)) / 1000.0, age = 0.0, s = s})
	if ripples.size() > 8:
		ripples.resize(8)
	var e := bubble_pool[bubble_next]
	bubble_next = (bubble_next + 1) % bubble_pool.size()
	e.position = world_at(p, 1.4)
	e.restart()
	e.emitting = true
	if s >= 1.0:
		Sfx.bubble()


func _poke(p: Vector2) -> void:
	for s in sharks:
		if table_at(s.global_position).distance_to(p) < 85.0 and s.celebrate():
			Sfx.happy(s.pitch)
			fx.burst(table_at(s.global_position), s.color.lightened(0.3), 20)
	for f in friends:
		if table_at(f.global_position).distance_to(p) < f.hit_px and f.poke():
			fx.burst(table_at(f.global_position), f.fx_color, 18)
	for m in mantas:
		if table_at(m.global_position).distance_to(p) < 130.0 * m.size_k and m.loop():
			Sfx.whoosh()
			fx.burst(table_at(m.global_position), Color(0.7, 0.9, 1.0), 16)
	if fish_on and scatter < 0.3 and table_at(school_c).distance_to(p) < 140.0:
		var w := world_at(p, school_c.y)
		var away := school_c - w
		away.y = 0.0
		school_flee = away.normalized() * 3.0 if away.length() > 0.01 else Vector3(3, 0, 0)
		scatter = 1.0


# ------------------------------------------------------------------ 매 프레임

func tick(d: float) -> void:
	# 손마다 가장 가까운 상어 한 마리가 따라옴
	for s in sharks:
		s.attract = null
	for id in touches:
		var wp := world_at(touches[id].p, 2.0)
		var best = null
		var bd := 6.0
		for s in sharks:
			var dd := Vector2(s.position.x - wp.x, s.position.z - wp.z).length()
			if s.attract == null and dd < bd:
				best = s
				bd = dd
		if best != null:
			best.attract = wp
	for s in sharks:
		s.step(d)
	for m in mantas:
		m.step(d)
	for f in friends:
		f.step(d)
	_fish(d)

	for r in ripples:
		r.age += d
	ripples = ripples.filter(func(r): return r.age < 2.5)
	var arr := PackedVector4Array()
	for i in 8:
		if i < ripples.size():
			var r: Dictionary = ripples[i]
			arr.append(Vector4(r.uv.x, r.uv.y, r.age, r.s))
		else:
			arr.append(Vector4.ZERO)
	post.set_shader_parameter("ripples", arr)
	post.set_shader_parameter("time_s", t)
	stickers.queue_redraw()


func _fish(d: float) -> void:
	scatter = maxf(0.0, scatter - d * 0.45)
	school_flee = school_flee.lerp(Vector3.ZERO, minf(1.0, d * 1.2))
	var wander := Vector3(cos(t * 0.21) * 2.6, 1.1 + sin(t * 0.5) * 0.2, sin(t * 0.29) * 2.2)
	school_c = school_c.lerp(wander, minf(1.0, d * 0.5)) + school_flee * d
	var flat := Vector2(school_c.x, school_c.z).limit_length(3.6)
	school_c = Vector3(flat.x, school_c.y, flat.y)
	for i in FISH:
		var a := i * 2.39996 + t * (0.6 + (i % 3) * 0.15)
		var rr := (0.35 + (i % 5) * 0.12) * (1.0 + scatter * 2.5)
		var goal := school_c + Vector3(cos(a) * rr, sin(i * 1.3 + t) * 0.15, sin(a) * rr)
		var old := fish_pos[i]
		var np := old.lerp(goal, minf(1.0, d * (2.0 + scatter * 4.0)))
		fish_pos[i] = np
		var dir := np - old
		if dir.length() > 0.0005:
			fish_dir[i] = fish_dir[i].lerp(dir.normalized(), minf(1.0, d * 8.0))
		var b := Basis()
		if dir.length() > 0.0001:
			b = Basis.looking_at(dir.normalized(), Vector3.UP)
		mm.set_instance_transform(i, Transform3D(b.scaled(Vector3.ONE * 1.4), np))


func _draw() -> void:
	draw_texture_rect(sub.get_texture(), Rect2(-R, -R, R * 2.0, R * 2.0), false)


# ------------------------------------------------------------------ 2D 캐릭터

## 3D 몸은 안 보이게 하고 모래 위 그림자만 남김 (2D 스티커가 물속에 떠 있는 입체감)
func _shadow_only(n: Node) -> void:
	if n is GeometryInstance3D:
		n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	for c in n.get_children():
		_shadow_only(c)


func _load_textures() -> void:
	for key in SPRITE_KEYS:
		var path := "res://characters/%s.png" % key
		if FileAccess.file_exists(path):
			var img := Image.load_from_file(ProjectSettings.globalize_path(path))
			if img != null and not img.is_empty():
				textures[key] = ImageTexture.create_from_image(img)
	if not textures.is_empty():
		print("[바닷속] 사용자 캐릭터 그림: ", textures.keys())


func _tex(keys: Array) -> Texture2D:
	for k in keys:
		if textures.has(k):
			return textures[k]
	return null


## 카메라에 가까울수록(높이 떠 있을수록) 크게
func _depth(w: Vector3) -> float:
	return 12.0 / maxf(14.0 - w.y, 1.0)


func _heading(n: Node3D) -> Vector2:
	var fwd := -n.global_transform.basis.z
	return table_at(n.global_position + fwd * 0.4) - table_at(n.global_position)


## 옆모습 캐릭터: 가장 가까운 테이블 가장자리 쪽 아이에게 똑바로 보이게 세우고,
## 헤엄치는 방향에 따라 좌우만 뒤집음 (+ 살짝 기울임)
func _side_xf(n: Node3D, p: Vector2, s: float, extra := 0.0) -> Transform2D:
	return _side_xf_h(n.get_instance_id(), p, _heading(n), s, extra)


func _side_xf_h(id, p: Vector2, heading: Vector2, s: float, extra := 0.0) -> Transform2D:
	var th := upright(p)
	var hl := heading.rotated(-th)
	var f: float = facing.get(id, 1.0)
	if absf(hl.x) > hl.length() * 0.3:
		f = 1.0 if hl.x > 0.0 else -1.0
	facing[id] = f
	var tilt := clampf(atan2(hl.y, absf(hl.x) + 0.001), -0.45, 0.45)
	return Transform2D(th, p) * Transform2D(tilt * f + extra, Vector2.ZERO) * Transform2D.IDENTITY.scaled(Vector2(f * s, s))


## 정면 캐릭터: 가까운 가장자리 쪽 아이에게 똑바로
func _front_xf(p: Vector2, s: float, extra := 0.0) -> Transform2D:
	return Transform2D(upright(p) + extra, p) * Transform2D.IDENTITY.scaled(Vector2(s, s))


## 위에서 본 캐릭터: 헤엄치는 방향으로 회전
func _top_xf(n: Node3D, p: Vector2, s: float, extra := 0.0) -> Transform2D:
	return Transform2D(_heading(n).angle() + extra, p) * Transform2D.IDENTITY.scaled(Vector2(s, s))


func _draw_tex(tex: Texture2D, px: float) -> void:
	var sz := tex.get_size()
	var k := px / maxf(sz.x, sz.y)
	stickers.draw_texture_rect(tex, Rect2(-sz * k / 2.0, sz * k), false)


func _draw_stickers() -> void:
	if cam == null:
		return
	var items := []
	for i in sharks.size():
		items.append([sharks[i].global_position.y, "shark", sharks[i], i])
	for i in mantas.size():
		items.append([mantas[i].global_position.y + mantas[i].body.position.y, "manta", mantas[i], i])
	var ji := 0
	for f in friends:
		items.append([f.global_position.y, f.kind, f, ji if f.kind == "jelly" else 0])
		if f.kind == "jelly":
			ji += 1
	if fish_on:
		for i in fish_pos.size():
			items.append([fish_pos[i].y, "fish", null, i])
	items.sort_custom(func(a, b): return a[0] < b[0])
	var ci := stickers
	for it in items:
		if it[1] == "fish":
			_draw_fish(it[3])
			continue
		var n = it[2]
		var idx: int = it[3]
		var p := table_at(n.global_position)
		var s := _depth(n.global_position)
		match it[1]:
			"shark":
				var k: float = 1.0 - n.happy
				var spin: float = ease(k, -2.0) * TAU if n.happy > 0.0 else 0.0
				ci.draw_set_transform_matrix(_side_xf(n, p, 0.95 * s * n.scale.x, spin))
				var tex := _tex(["shark_%d" % idx, "shark"])
				if tex: _draw_tex(tex, 190.0)
				else: Art.dolphin(ci, n.color, n.tail.rotation.y, sin(k * PI) if n.happy > 0.0 else 0.0)
			"manta":
				var ms: float = n.size_k * s * (1.0 + n.body.position.y * 0.35)
				ci.draw_set_transform_matrix(_top_xf(n, p, ms, n.body.rotation.x))
				var tex := _tex(["manta_baby", "manta"] if idx == 1 else ["manta"])
				if tex: _draw_tex(tex, 260.0)
				else: Art.manta(ci, n.top_color, 0.78 + 0.22 * cos(n.phase))
			"octopus":
				var hop: float = n.body.position.y
				ci.draw_set_transform_matrix(_front_xf(p, 0.9 * s * (1.0 + hop * 0.5)))
				var tex := _tex(["octopus"])
				if tex: _draw_tex(tex, 150.0)
				else: Art.octopus(ci, n.skin.albedo_color, n.t, n.hop)
			"crab":
				var open := clampf((absf(n.jaws[0][0].rotation.y) - 0.07) / 0.7, 0.0, 1.0)
				ci.draw_set_transform_matrix(_front_xf(p, 0.75 * s * (1.0 + n.body.position.y * 0.6)))
				var tex := _tex(["crab"])
				if tex: _draw_tex(tex, 150.0)
				else: Art.crab(ci, Color(0.95, 0.36, 0.26), open, n.t * 9.0)
			"turtle":
				ci.draw_set_transform_matrix(_top_xf(n, p, 0.85 * s * (1.0 + n.body.position.y * 0.4), n.body.rotation.y))
				var tex := _tex(["turtle", "tutle"])
				if tex: _draw_tex(tex, 170.0)
				else: Art.turtle(ci, n.t * 2.5 * (2.0 if n.spin > 0.0 else 1.0))
			"jelly":
				ci.draw_set_transform_matrix(_front_xf(p, 0.85 * s * (1.0 + n.flash * 0.3)))
				var tex := _tex(["jelly_%d" % idx, "jelly"])
				if tex: _draw_tex(tex, 120.0)
				else: Art.jelly(ci, n.tint, n.t, sin(n.t * 2.4), n.flash)
			"puffer":
				ci.draw_set_transform_matrix(_side_xf(n, p, s))
				var tex := _tex(["puffer"])
				if tex: _draw_tex(tex, 80.0 * (1.0 + n.puff * 0.8))
				else: Art.puffer(ci, n.puff, n.tail.rotation.y)
	ci.draw_set_transform_matrix(Transform2D.IDENTITY)


func _draw_fish(i: int) -> void:
	var w := fish_pos[i]
	var p := table_at(w)
	var heading := table_at(w + fish_dir[i] * 0.3) - p
	var tail := sin(t * 14.0 + i * 1.7) * (0.35 + scatter * 0.4)
	stickers.draw_set_transform_matrix(_side_xf_h("fish%d" % i, p, heading, _depth(w) * 1.05))
	var tex := _tex(["fish"])
	if tex:
		_draw_tex(tex, 46.0)
	else:
		Art.fish(stickers, fish_col[i], tail)
