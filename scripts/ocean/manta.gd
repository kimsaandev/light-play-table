extends Node3D
## 가오리. 평면 메시를 셰이더로 오려 만들고 날개를 퍼덕임 (shaders.gd MANTA)
## - 엄마 가오리: 바닥 가까이 큰 원을 그리며 유유히
## - 아기 가오리(leader 지정): 엄마 뒤 옆을 졸졸 따라감
## - loop(): 재주넘기

const Shaders := preload("res://scripts/ocean/shaders.gd")

var size_k := 1.0
var leader: Node3D = null
var top_color := Color(0.2, 0.34, 0.66)
var edge_color := Color(0.42, 0.7, 0.95)
var orbit_r := 3.0
var height := 0.8
var ang := 0.0

var mat: ShaderMaterial
var body: Node3D
var t := 0.0
var phase := 0.0
var loop_t := 0.0
var cool := 0.0


func _ready() -> void:
	t = randf() * 10.0
	body = Node3D.new()
	add_child(body)
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(2.8, 2.8) * size_k
	pm.subdivide_width = 40
	pm.subdivide_depth = 40
	var sh := Shader.new()
	sh.code = Shaders.MANTA
	mat = ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter("half_size", 1.4 * size_k)
	mat.set_shader_parameter("top_color", top_color)
	mat.set_shader_parameter("edge_color", edge_color)
	mi.mesh = pm
	mi.material_override = mat
	mi.extra_cull_margin = 2.0  # 셰이더로 날개가 움직여서 잘리지 않게
	body.add_child(mi)


func loop() -> bool:
	if cool > 0.0 or loop_t > 0.0:
		return false
	loop_t = 1.6
	cool = 3.0
	return true


func step(d: float) -> void:
	t += d
	cool = maxf(0.0, cool - d)
	var excited := loop_t > 0.0
	phase += d * (1.7 + (3.0 if excited else 0.0)) / sqrt(size_k)
	mat.set_shader_parameter("flap_phase", phase)

	if leader == null:
		ang += d * (0.13 + (0.25 if excited else 0.0))
		var p := Vector3(cos(ang) * orbit_r, height + sin(t * 0.5) * 0.15, sin(ang) * orbit_r * 0.8)
		var dir := p - position
		position = p
		if dir.length() > 0.0001:
			rotation.y = atan2(-dir.x, -dir.z)
	else:
		var lb := leader.global_transform.basis
		var goal := leader.global_position + lb.z * 1.5 + lb.x * 1.0 + Vector3(0, 0.35, 0)
		var dir := goal - position
		position = position.lerp(goal, minf(1.0, d * 1.5))
		if dir.length() > 0.01:
			rotation.y = lerp_angle(rotation.y, atan2(-dir.x, -dir.z), minf(1.0, d * 3.0))

	if loop_t > 0.0:
		loop_t = maxf(0.0, loop_t - d)
		var k := 1.0 - loop_t / 1.6
		body.rotation.x = ease(k, -2.0) * TAU
		body.position.y = sin(k * PI) * 0.9
	else:
		body.rotation.x = 0.0
		body.position.y = 0.0
	body.rotation.z = sin(t * 0.8) * 0.12
