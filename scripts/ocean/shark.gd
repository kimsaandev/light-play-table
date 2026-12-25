extends Node3D
## 아기 상어 친구 (오리지널 캐릭터). 기본 도형으로 조립, 앞쪽 = -Z, 위쪽(카메라 쪽) = +Y
## - 평소엔 바닷속을 느긋하게 돌아다님
## - attract(손 위치)가 있으면 빠르게 헤엄쳐 와서 손 주변을 빙글빙글
## - celebrate(): 공중제비 + 통통 커짐

var color := Color(1.0, 0.55, 0.45)
var pitch := 1.0
var vel := Vector3.ZERO
var target := Vector3.ZERO
var attract = null  # Vector3 또는 null
var t := 0.0
var happy := 0.0
var cool := 0.0
var wander := 0.0
var body: Node3D
var tail: Node3D
var fins: Array[Node3D] = []


func _ready() -> void:
	t = randf() * 10.0
	_build()
	_new_target()


func _mat(c: Color, rough := 0.35) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.rim_enabled = true
	m.rim = 0.5
	m.rim_tint = 0.3
	return m


func _ball(parent: Node3D, pos: Vector3, size: Vector3, mat: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radial_segments = 28
	sm.rings = 14
	mi.mesh = sm
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	mi.scale = size
	parent.add_child(mi)
	return mi


func _prism(parent: Node3D, pos: Vector3, size: Vector3, rot: Vector3, mat: Material, apex := 0.5) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var pm := PrismMesh.new()
	pm.size = size
	pm.left_to_right = apex
	mi.mesh = pm
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


func _build() -> void:
	body = Node3D.new()
	add_child(body)
	var skin := _mat(color)
	var belly := _mat(Color(1.0, 0.96, 0.9))
	var dark := _mat(Color(0.04, 0.04, 0.07), 0.1)
	var white := _mat(Color.WHITE, 0.25)
	var shine := StandardMaterial3D.new()
	shine.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	shine.albedo_color = Color.WHITE
	var cheek := _mat(Color(1.0, 0.45, 0.58, 0.75))
	cheek.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

	# 몸통 + 배
	_ball(body, Vector3.ZERO, Vector3(0.68, 0.56, 1.2), skin)
	_ball(body, Vector3(0, -0.1, -0.08), Vector3(0.54, 0.4, 0.95), belly)
	# 등지느러미 (뒤로 살짝 누운 삼각형)
	_prism(body, Vector3(0, 0.34, 0.1), Vector3(0.38, 0.34, 0.07), Vector3(0, PI / 2.0, 0), skin, 0.2)
	# 가슴지느러미 (양옆 뒤쪽으로)
	for sx in [-1.0, 1.0]:
		var pivot := Node3D.new()
		pivot.position = Vector3(sx * 0.27, -0.08, -0.05)
		pivot.rotation.y = -sx * 2.3
		body.add_child(pivot)
		_prism(pivot, Vector3(0, 0, -0.2), Vector3(0.3, 0.42, 0.05), Vector3(-PI / 2.0, 0, 0), skin)
		fins.append(pivot)
	# 꼬리 (흔들리는 축)
	tail = Node3D.new()
	tail.position = Vector3(0, 0, 0.48)
	body.add_child(tail)
	_ball(tail, Vector3(0, 0.0, 0.16), Vector3(0.3, 0.28, 0.44), skin)
	# 초승달 모양 꼬리지느러미 (위에서 보이게 눕혀서)
	_ball(tail, Vector3(0, 0.02, 0.4), Vector3(0.62, 0.07, 0.2), skin)
	_ball(tail, Vector3(0, 0.03, 0.47), Vector3(0.3, 0.08, 0.12), skin)
	# 큰 눈 + 반짝이 + 볼터치 (위에서 잘 보이게 머리 위쪽에)
	for sx in [-1.0, 1.0]:
		_ball(body, Vector3(sx * 0.19, 0.19, -0.36), Vector3.ONE * 0.25, white)
		_ball(body, Vector3(sx * 0.19, 0.285, -0.40), Vector3.ONE * 0.15, dark)
		_ball(body, Vector3(sx * 0.165, 0.35, -0.43), Vector3.ONE * 0.055, shine)
		_ball(body, Vector3(sx * 0.31, 0.12, -0.27), Vector3(0.15, 0.05, 0.12), cheek, Vector3(0, 0, sx * 0.6))
	# 웃는 입 (작은 반원 호)
	var mouth := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.07
	tm.outer_radius = 0.095
	mouth.mesh = tm
	mouth.material_override = dark
	mouth.position = Vector3(0, 0.2, -0.53)
	mouth.scale = Vector3(1.0, 0.4, 0.6)
	body.add_child(mouth)


func _new_target() -> void:
	var a := randf() * TAU
	var r := randf_range(0.5, 3.4)
	target = Vector3(cos(a) * r, randf_range(1.5, 2.4), sin(a) * r)
	wander = randf_range(3.0, 7.0)


func celebrate() -> bool:
	if cool > 0.0:
		return false
	happy = 1.0
	cool = 1.8
	return true


func step(d: float) -> void:
	t += d
	cool = maxf(0.0, cool - d)
	wander -= d
	var goal := target
	var speed := 1.1
	if attract != null:
		var a: Vector3 = attract
		var to := a - position
		to.y = 0.0
		speed = 2.6
		goal = a
		if to.length() < 1.0:  # 손 주변을 빙글빙글
			var tang := Vector3(-to.z, 0.0, to.x).normalized()
			goal = a - to.normalized() * 0.8 + tang * 1.2
			speed = 1.7
	elif wander <= 0.0 or position.distance_to(target) < 0.5:
		_new_target()
	var desired := goal - position
	if desired.length() > 0.001:
		desired = desired.normalized() * speed
	vel = vel.lerp(desired, minf(1.0, d * 1.6))
	if Vector2(position.x, position.z).length() > 3.9:
		vel -= Vector3(position.x, 0.0, position.z).normalized() * d * 3.0
	position += vel * d
	position.y = clampf(position.y, 1.3, 2.6)

	var yaw_before := rotation.y
	if Vector2(vel.x, vel.z).length() > 0.05:
		rotation.y = lerp_angle(rotation.y, atan2(-vel.x, -vel.z), minf(1.0, d * 4.0))
	var turn := wrapf(rotation.y - yaw_before, -PI, PI) / maxf(d, 0.0001)

	var wig := 5.0 + vel.length() * 5.0
	tail.rotation.y = sin(t * wig) * 0.55
	body.rotation.y = -sin(t * wig) * 0.07
	for i in fins.size():
		fins[i].rotation.z = sin(t * wig * 0.5 + i) * 0.25

	if happy > 0.0:
		happy = maxf(0.0, happy - d)
		var k := 1.0 - happy
		body.rotation.z = ease(k, -2.0) * TAU
		body.position.y = sin(k * PI) * 0.8
		scale = Vector3.ONE * (1.0 + sin(k * PI) * 0.3)
		if happy <= 0.0:
			body.rotation.z = 0.0
	else:
		body.rotation.z = lerpf(body.rotation.z, clampf(-turn * 0.25, -0.5, 0.5), minf(1.0, d * 3.0))
		body.position.y = sin(t * 1.7) * 0.06
		scale = Vector3.ONE
