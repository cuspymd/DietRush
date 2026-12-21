class_name BulletPool
extends Node3D
## 데이터 지향 탄환 풀. 배열로 관리하고 MultiMesh로 그린다.
## 탄환마다 속도 벡터, 피해, 관통 수, 판정 반지름, 종류(무기 계열)를 가진다.
## 탄환 뒤에는 끝이 가늘어지는 궤적을 두 번째 MultiMesh로 그린다. 탄환이 노드가 아니라서
## Trail3D 같은 노드 기반 궤적 대신, 날아간 거리만큼 늘어나는 원뿔 하나로 표현한다.

## 탄 종류 (확산탄, 레이저, 보조 무기 유도탄)
enum { FORK, LASER, CARROT }

const CAPACITY := 2000
## 3D 변환 12 + 색상 4
const STRIDE := 16
## MultiMesh의 처음 칸 수. 모자라면 두 배씩 늘려, 매 프레임 넘기는 버퍼가 실제 탄 수에 맞게 작게 유지된다
const MIN_INSTANCES := 128
## 궤적 최대 길이 (m)
const TRAIL_LENGTH := 2.2
## 궤적 시작 굵기 (반지름, m)
const TRAIL_RADIUS := 0.13
## 종류별 탄 색, 궤적 색, 탄 크기 (가로, 세로 길이)
const COLOR := [Color(1.0, 0.95, 0.55), Color(0.55, 0.85, 1.0), Color(1.0, 0.6, 0.15)]
const TRAIL_COLOR := [Color(1.0, 0.72, 0.28, 0.75), Color(0.3, 0.6, 1.0, 0.85), Color(0.4, 1.0, 0.35, 0.8)]
const SIZE := [Vector2(1.0, 1.0), Vector2(0.7, 2.0), Vector2(1.8, 0.9)]
const TRAIL_SCALE := [1.0, 1.3, 1.6]

var count := 0
var xs := PackedFloat32Array()
var zs := PackedFloat32Array()
var vxs := PackedFloat32Array()
var vzs := PackedFloat32Array()
## 이번 프레임 이동 전 위치. 빠른 탄의 터널링을 막기 위해 선분으로 판정한다.
var prev_zs := PackedFloat32Array()
var damages := PackedFloat32Array()
var radii := PackedFloat32Array()
var kinds := PackedInt32Array()
var pierce := PackedInt32Array()
var last_hit := PackedInt32Array()
## 날아간 거리. 궤적이 총구 뒤로 뻗지 않게 길이를 제한한다.
var traveled := PackedFloat32Array()
## 유도탄이 쫓는 적 ID (0이면 없음)
var targets := PackedInt32Array()

var _mm: MultiMesh
var _buffer := PackedFloat32Array()
var _trail_mm: MultiMesh
var _trail_buffer := PackedFloat32Array()
## 두 MultiMesh의 지금 칸 수
var _instances := MIN_INSTANCES


func _ready() -> void:
	xs.resize(CAPACITY)
	zs.resize(CAPACITY)
	vxs.resize(CAPACITY)
	vzs.resize(CAPACITY)
	prev_zs.resize(CAPACITY)
	damages.resize(CAPACITY)
	radii.resize(CAPACITY)
	kinds.resize(CAPACITY)
	pierce.resize(CAPACITY)
	last_hit.resize(CAPACITY)
	traveled.resize(CAPACITY)
	targets.resize(CAPACITY)
	_buffer.resize(_instances * STRIDE)
	_trail_buffer.resize(_instances * STRIDE)

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.14, 0.14, 0.6)
	mesh.material = mat
	_mm = _make_multimesh(mesh, "Render_bullets")

	# 궤적: 높이 1m 원뿔(앞쪽이 굵고 뒤쪽이 뾰족). 가산 합성으로 빛나 보이게 한다.
	var trail_mat := StandardMaterial3D.new()
	trail_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	trail_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	trail_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	trail_mat.vertex_color_use_as_albedo = true
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = TRAIL_RADIUS
	cone.height = 1.0
	cone.radial_segments = 6
	cone.rings = 1
	cone.cap_top = false
	cone.cap_bottom = false
	cone.material = trail_mat
	_trail_mm = _make_multimesh(cone, "Render_trails")


func _make_multimesh(mesh: Mesh, node_name: String) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = _instances
	mm.visible_instance_count = 0
	var mmi := MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)
	return mm


func clear() -> void:
	count = 0


func spawn(kind: int, x: float, z: float, vx: float, vz: float, damage: float, pierce_count: int, radius: float) -> void:
	if count >= CAPACITY:
		return
	xs[count] = x
	zs[count] = z
	vxs[count] = vx
	vzs[count] = vz
	prev_zs[count] = z
	damages[count] = damage
	radii[count] = radius
	kinds[count] = kind
	pierce[count] = pierce_count
	last_hit[count] = 0
	traveled[count] = 0.0
	targets[count] = 0
	count += 1


func consume_pierce(b: int, enemy_id: int) -> void:
	pierce[b] -= 1
	last_hit[b] = enemy_id


func remove_at(b: int) -> void:
	var last := count - 1
	if b != last:
		xs[b] = xs[last]
		zs[b] = zs[last]
		vxs[b] = vxs[last]
		vzs[b] = vzs[last]
		prev_zs[b] = prev_zs[last]
		damages[b] = damages[last]
		radii[b] = radii[last]
		kinds[b] = kinds[last]
		pierce[b] = pierce[last]
		last_hit[b] = last_hit[last]
		traveled[b] = traveled[last]
		targets[b] = targets[last]
	count -= 1


## 필드 밖(위쪽 despawn_z 너머, 좌우 half_width 밖, 아래쪽 bottom_z 너머)으로 나간 탄은 지운다
func advance(delta: float, despawn_z: float, half_width := INF, bottom_z := INF) -> void:
	var b := count - 1
	while b >= 0:
		prev_zs[b] = zs[b]
		xs[b] += vxs[b] * delta
		zs[b] += vzs[b] * delta
		traveled[b] += Vector2(vxs[b], vzs[b]).length() * delta
		if zs[b] < despawn_z or zs[b] > bottom_z or absf(xs[b]) > half_width:
			remove_at(b)
		b -= 1


## 탄 하나의 3x4 변환을 행 우선으로 쓴다.
## 로컬 Z를 진행 반대 방향(back)으로, 로컬 Y를 위로 두고 X = Y × Z로 맞춘다.
func _write_bullet(buf: PackedFloat32Array, o: int, b: int) -> void:
	var dir := Vector2(vxs[b], vzs[b]).normalized()
	var bx := -dir.x
	var bz := -dir.y
	var sz: Vector2 = SIZE[kinds[b]]
	var w := sz.x
	var l := sz.y
	buf[o] = bz * w
	buf[o + 1] = 0.0
	buf[o + 2] = bx * l
	buf[o + 3] = xs[b]
	buf[o + 4] = 0.0
	buf[o + 5] = w
	buf[o + 6] = 0.0
	buf[o + 7] = 0.5
	buf[o + 8] = -bx * w
	buf[o + 9] = 0.0
	buf[o + 10] = bz * l
	buf[o + 11] = zs[b]
	var c: Color = COLOR[kinds[b]]
	buf[o + 12] = c.r
	buf[o + 13] = c.g
	buf[o + 14] = c.b
	buf[o + 15] = 1.0


## 궤적 원뿔: 로컬 Y(높이)를 진행 반대 방향으로 눕혀 길이만큼 늘린다. 굵은 바닥면이 탄환 쪽에 온다.
## 기저 열 X = (bz, 0, -bx), Y = back * len, Z = (0, -1, 0)
func _write_trail(buf: PackedFloat32Array, o: int, b: int) -> void:
	var dir := Vector2(vxs[b], vzs[b]).normalized()
	var bx := -dir.x
	var bz := -dir.y
	var k := kinds[b]
	var length := maxf(minf(traveled[b], TRAIL_LENGTH * TRAIL_SCALE[k]), 0.01)
	var thick: float = TRAIL_SCALE[k]
	buf[o] = bz * thick
	buf[o + 1] = bx * length
	buf[o + 2] = 0.0
	buf[o + 3] = xs[b] + bx * length * 0.5
	buf[o + 4] = 0.0
	buf[o + 5] = 0.0
	buf[o + 6] = -thick
	buf[o + 7] = 0.5
	buf[o + 8] = -bx * thick
	buf[o + 9] = bz * length
	buf[o + 10] = 0.0
	buf[o + 11] = zs[b] + bz * length * 0.5
	var c: Color = TRAIL_COLOR[k]
	buf[o + 12] = c.r
	buf[o + 13] = c.g
	buf[o + 14] = c.b
	buf[o + 15] = c.a


## 탄 n개를 그릴 수 있게 두 MultiMesh의 칸과 버퍼를 두 배씩 늘린다 (MultiMesh.buffer는 칸 수 x STRIDE와 크기가 같아야 한다)
func _ensure_instances(n: int) -> void:
	if n <= _instances:
		return
	while _instances < n:
		_instances *= 2
	_instances = mini(_instances, CAPACITY)
	for mm in [_mm, _trail_mm]:
		mm.visible_instance_count = 0
		mm.instance_count = _instances
	_buffer.resize(_instances * STRIDE)
	_trail_buffer.resize(_instances * STRIDE)


func render() -> void:
	_ensure_instances(count)
	for b in count:
		_write_bullet(_buffer, b * STRIDE, b)
		_write_trail(_trail_buffer, b * STRIDE, b)
	_mm.buffer = _buffer
	_mm.visible_instance_count = count
	_trail_mm.buffer = _trail_buffer
	_trail_mm.visible_instance_count = count


## 테스트용: b번 탄 궤적의 길이
func trail_length(b: int) -> float:
	return Vector2(_trail_buffer[b * STRIDE + 1], _trail_buffer[b * STRIDE + 9]).length()
