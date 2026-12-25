extends RefCounted
## 바다 친구들 조립용 공용 부품 (동글동글 장난감 같은 스타일)
## 좌표 규칙: 앞 = -Z, 위(카메라 쪽) = +Y

static var _sphere: SphereMesh
static var _dark: StandardMaterial3D
static var _white: StandardMaterial3D
static var _shine: StandardMaterial3D
static var _cheek: StandardMaterial3D


static func sphere() -> SphereMesh:
	if _sphere == null:
		_sphere = SphereMesh.new()
		_sphere.radial_segments = 24
		_sphere.rings = 12
	return _sphere


static func mat(c: Color, rough := 0.35, glow := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.rim_enabled = true
	m.rim = 0.5
	m.rim_tint = 0.3
	if glow > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = glow
	if c.a < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m


static func ball(parent: Node3D, pos: Vector3, size: Vector3, m: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = sphere()
	mi.material_override = m
	mi.position = pos
	mi.rotation = rot
	mi.scale = size
	parent.add_child(mi)
	return mi


static func cone(parent: Node3D, pos: Vector3, dir: Vector3, length: float, radius: float, m: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.0
	cm.bottom_radius = radius
	cm.height = length
	cm.radial_segments = 8
	cm.rings = 1
	mi.mesh = cm
	mi.material_override = m
	var n := dir.normalized()
	mi.quaternion = Quaternion(Vector3.UP, n) if absf(n.dot(Vector3.UP)) < 0.999 else Quaternion.IDENTITY
	mi.position = pos + n * length * 0.5
	parent.add_child(mi)
	return mi


static func _mats() -> void:
	if _dark != null:
		return
	_dark = mat(Color(0.04, 0.04, 0.07), 0.1)
	_white = mat(Color.WHITE, 0.25)
	_shine = StandardMaterial3D.new()
	_shine.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_shine.albedo_color = Color.WHITE
	_cheek = mat(Color(1.0, 0.45, 0.58, 0.75))


## 위를 바라보는 큰 눈 한 쌍 (+ 반짝이), 선택적으로 볼터치
static func eyes(parent: Node3D, center: Vector3, spacing: float, size: float, cheeks := true) -> void:
	_mats()
	for sx in [-1.0, 1.0]:
		var p := center + Vector3(sx * spacing, 0, 0)
		ball(parent, p, Vector3.ONE * size, _white)
		ball(parent, p + Vector3(0, size * 0.38, -size * 0.12), Vector3.ONE * size * 0.6, _dark)
		ball(parent, p + Vector3(-sx * size * 0.1, size * 0.62, -size * 0.25), Vector3.ONE * size * 0.22, _shine)
		if cheeks:
			ball(parent, p + Vector3(sx * size * 0.75, -size * 0.25, size * 0.35), Vector3(size * 0.6, size * 0.2, size * 0.45), _cheek)


static func dark() -> StandardMaterial3D:
	_mats()
	return _dark
