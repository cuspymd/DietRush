class_name SupplyCrate
extends Node3D
## 건강한 중립 몬스터 (기획서 2.4). 공격하지 않는다. 정해진 횟수만큼 맞히면 부서지며 아이템을 떨어뜨리고,
## 부수지 못해 방어선에 닿으면 건강식을 먹은 것이라 칼로리 게이지가 내려간다.
## 종류마다 떨어뜨리는 것이 다르다. 머리 위 글씨로 무엇이 나올지 알려 준다.
##   SALAD     샐러드 그릇. 메인 무기 선택 (빨강, 파랑)
##   BROCCOLI  브로콜리. 보조 무기 칼. 좌우로 흔들리며 내려온다
##   CARROT    당근. 보조 무기 유도탄. 곧게 내려온다
##   MELON     수박. 폭탄. 빨리 굴러오는 대신 덜 튼튼하다
## 동시에 몇 개만 존재하므로 적과 달리 노드로 만든다. 이동과 판정은 main.gd가 담당한다.

enum { SALAD, BROCCOLI, MELON, CARROT }

const COUNT := 4

const NAMES := ["SALAD", "BROCCOLI", "MELON", "CARROT"]
## 머리 위에 함께 보여 주는 내용물
const DROPS := ["WEAPON", "+KNIFE", "BOMB", "+HOMING"]
## 기본 값(GameTuning.crate_hits, crate_speed)에 곱하는 배율. crate_hits는 피해 1인 탄의 발 수이고,
## 실제로는 맞은 탄의 피해만큼 깎인다 (레이저의 레벨당 피해 증가, 당근 미사일 피해 2가 반영된다)
const HITS_MULT := [1.0, 0.6, 0.6, 0.4]
const SPEED_MULT := [1.0, 1.0, 1.4, 1.0]
## 좌우로 흔들리는 속도 (m/s)
const SWAY := [0.0, 2.0, 0.0, 0.0]
## 건강한 몬스터는 초록 계열이다 (당근은 주황 몸통에 초록 잎)
const COLOR := [Color(0.4, 0.85, 0.35), Color(0.12, 0.5, 0.2), Color(0.65, 0.95, 0.25), Color(1.0, 0.5, 0.12)]
const LABEL_COLOR := [Color(0.75, 0.85, 1.0), Color(0.9, 0.95, 0.9), Color(1.0, 0.65, 0.3), Color(0.6, 1.0, 0.55)]

const FLASH_TIME := 0.06

var id := 0
var kind := SALAD
## 남은 내구도 (피해 1인 탄 기준 발 수). 탄의 피해만큼 깎인다
var durability := 12.0
## 남은 발 수 (머리 위 표시, 테스트용). 피해 1인 탄 기준이라 소수점은 올린다
var hits_left: int:
	get:
		return ceili(durability - 0.0001)
var half_width := 0.6
var half_depth := 0.45

var _flash := 0.0
var _time := 0.0
var _body: Node3D
var _mat: StandardMaterial3D
var _label: Label3D


func setup(crate_kind: int, hits: int, crate_id: int) -> void:
	kind = crate_kind
	durability = float(maxi(1, roundi(float(hits) * HITS_MULT[kind])))
	id = crate_id


func _ready() -> void:
	_mat = StandardMaterial3D.new()
	_mat.albedo_color = COLOR[kind]
	_mat.emission_enabled = true
	_mat.emission = Color(0.05, 0.25, 0.05)
	_body = Node3D.new()
	add_child(_body)
	var leaf := StandardMaterial3D.new()
	leaf.albedo_color = Color(0.3, 0.8, 0.25)
	match kind:
		BROCCOLI:
			_add_cylinder(0.2, 0.26, 0.5, 0.25, Color(0.65, 0.85, 0.45))
			_add_ball(0.42, Vector3(0.0, 0.8, 0.0))
			_add_ball(0.3, Vector3(-0.36, 0.65, 0.0))
			_add_ball(0.3, Vector3(0.36, 0.65, 0.0))
		CARROT:
			# 뾰족한 끝이 아래로 가게 세운 당근
			_add_cylinder(0.34, 0.05, 1.0, 0.5, COLOR[CARROT], _mat)
			_add_ball(0.2, Vector3(-0.14, 1.1, 0.0), leaf)
			_add_ball(0.24, Vector3(0.1, 1.16, 0.0), leaf)
		MELON:
			_add_ball(0.6, Vector3(0.0, 0.6, 0.0))
		_:
			_add_cylinder(0.65, 0.4, 0.5, 0.25, Color(0.95, 0.95, 0.9))
			_add_ball(0.32, Vector3(-0.25, 0.6, 0.0))
			_add_ball(0.36, Vector3(0.2, 0.62, 0.0))

	_label = Label3D.new()
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.no_depth_test = true
	_label.position.y = 1.9
	_label.font_size = 60
	_label.outline_size = 16
	_label.pixel_size = 0.012
	_label.modulate = LABEL_COLOR[kind]
	add_child(_label)
	_update_label()


func _add_ball(radius: float, at: Vector3, mat: Material = null) -> void:
	var ball := SphereMesh.new()
	ball.radius = radius
	ball.height = radius * 2.0
	ball.radial_segments = 12
	ball.rings = 6
	_add_mesh(ball, mat if mat != null else _mat, at)


func _add_cylinder(top: float, bottom: float, height: float, y: float, color: Color, shared: Material = null) -> void:
	var mat := shared
	if mat == null:
		mat = StandardMaterial3D.new()
		(mat as StandardMaterial3D).albedo_color = color
	var cyl := CylinderMesh.new()
	cyl.top_radius = top
	cyl.bottom_radius = bottom
	cyl.height = height
	cyl.radial_segments = 12
	_add_mesh(cyl, mat, Vector3(0.0, y, 0.0))


func _add_mesh(mesh: PrimitiveMesh, mat: Material, at: Vector3) -> void:
	mesh.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = at
	_body.add_child(mi)


## speed(m/s)로 내려온다. half는 좌우로 넘지 않는 한계
func advance(delta: float, speed: float, half: float) -> void:
	_time += delta
	position.z += speed * SPEED_MULT[kind] * delta
	position.x = clampf(position.x + cos(_time * 2.0) * SWAY[kind] * delta, -half, half)


## 피해 amount인 탄 한 발에 맞는다. 부서졌으면 true
func hit(amount := 1.0) -> bool:
	durability -= amount
	_flash = FLASH_TIME
	_update_label()
	return durability <= 0.0001


func _process(delta: float) -> void:
	_flash = maxf(_flash - delta, 0.0)
	var flashing := _flash > 0.0
	_mat.albedo_color = Color.WHITE if flashing else COLOR[kind]
	_body.scale = Vector3.ONE * (1.12 if flashing else 1.0)


func _update_label() -> void:
	_label.text = "%s\n%s %d" % [DROPS[kind], NAMES[kind], maxi(hits_left, 0)]
