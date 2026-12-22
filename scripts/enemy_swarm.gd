class_name EnemySwarm
extends Node3D
## 데이터 지향 음식 몬스터 저장소. 적마다 노드를 만들지 않고 배열로 관리하며,
## 종류별 MultiMesh 하나로 한 번에 그린다. 삭제는 마지막 원소와 교체(swap-remove).
## MultiMesh의 칸 수는 종류마다 필요한 만큼만 두고 모자라면 두 배로 늘린다. 매 프레임 넘기는 버퍼가
## 실제로 그리는 수에 맞춰 작아지게 하기 위해서다 (전체 용량으로 두면 종류마다 약 290KB를 매 프레임 넘긴다).

const CAPACITY := 4000
const PUFF_CAPACITY := 512
const PUFF_TIME := 0.18
const FLASH_TIME := 0.08
## 밀려나는 속도 (m/s)
const PUSH_SPEED := 14.0
## 3D 변환 12 + 색상 4
const STRIDE := 16
## 종류별 MultiMesh의 처음 칸 수. 모자라면 두 배씩 늘린다
const MIN_INSTANCES := 64

var count := 0
var xs := PackedFloat32Array()
var zs := PackedFloat32Array()
var hps := PackedFloat32Array()
## 스폰할 때의 HP (부스러기를 떨어뜨리는 적이 얼마나 줄었는지 표시용)
var max_hps := PackedFloat32Array()
var flashes := PackedFloat32Array()
## 남은 예고 시간. 0보다 크면 제자리에서 번쩍이며 기다린다 (돌격형)
var waits := PackedFloat32Array()
## 좌우 이동 속도 (m/s). 벽에 튕기는 적(도넛)만 쓴다
var vxs := PackedFloat32Array()
## 위쪽으로 밀려날 거리 (m). 칼에 맞으면 생기고, 짧은 시간에 나눠 밀려난다
var pushes := PackedFloat32Array()
var types := PackedInt32Array()
## 교체 삭제로 인덱스가 바뀌어도 유지되는 고유 ID (관통탄 중복 타격 방지 등)
var ids := PackedInt32Array()

var _next_id := 1
## 지그재그하는 적이 넘지 않는 좌우 한계 (main.gd가 필드 폭에 맞춰 설정)
var half_width := 4.6
## 튕기는 적의 좌우 속도 (m/s, main.gd가 설정). 스폰할 때 ±30% 안에서 고르고 방향도 무작위다
var bounce_speed := 4.0
## 종류별 전진 속도 배율 (스테이지 규칙, set_type_speeds). 인덱스는 EnemyTypes 종류 ID
var type_speed := PackedFloat32Array()
## 갈라진 적의 HP 배율 (main.gd가 설정)
var split_hp_mult := 1.0
var _time := 0.0

# 처치 연출(납작하게 퍼지며 사라짐)
var _puff_count := 0
var _puff_x := PackedFloat32Array()
var _puff_z := PackedFloat32Array()
var _puff_t := PackedFloat32Array()
var _puff_type := PackedInt32Array()

var _multimeshes: Array[MultiMesh] = []
var _buffers: Array[PackedFloat32Array] = []
## 종류별 MultiMesh의 지금 칸 수
var _capacities := PackedInt32Array()
## render()에서 적 인덱스를 종류별로 모아 두는 작업 배열 (매 프레임 새로 만들지 않게 재사용)
var _order := PackedInt32Array()


func _ready() -> void:
	type_speed.resize(EnemyTypes.COUNT)
	type_speed.fill(1.0)
	xs.resize(CAPACITY)
	zs.resize(CAPACITY)
	hps.resize(CAPACITY)
	max_hps.resize(CAPACITY)
	flashes.resize(CAPACITY)
	waits.resize(CAPACITY)
	vxs.resize(CAPACITY)
	pushes.resize(CAPACITY)
	types.resize(CAPACITY)
	ids.resize(CAPACITY)
	_puff_x.resize(PUFF_CAPACITY)
	_puff_z.resize(PUFF_CAPACITY)
	_puff_t.resize(PUFF_CAPACITY)
	_puff_type.resize(PUFF_CAPACITY)

	_order.resize(CAPACITY)
	_capacities.resize(EnemyTypes.COUNT)
	for t in EnemyTypes.COUNT:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = _make_mesh(t)
		mm.visible_instance_count = 0
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "Render_%s" % EnemyTypes.NAMES[t]
		mmi.multimesh = mm
		add_child(mmi)
		_multimeshes.append(mm)
		_buffers.append(PackedFloat32Array())
		_set_capacity(t, MIN_INSTANCES)


func _make_mesh(t: int) -> Mesh:
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.55
	var mesh: PrimitiveMesh
	match t:
		EnemyTypes.JELLY:
			var sphere := SphereMesh.new()
			sphere.radius = 0.35
			sphere.height = 0.55
			sphere.radial_segments = 12
			sphere.rings = 6
			mesh = sphere
		EnemyTypes.DONUT:
			var torus := TorusMesh.new()
			torus.inner_radius = 0.14
			torus.outer_radius = 0.38
			torus.rings = 12
			torus.ring_segments = 6
			mesh = torus
		EnemyTypes.HOTDOG:
			# 핫도그: 앞뒤로 긴 빵. 돌격 방향(+Z)으로 길다
			var dog := BoxMesh.new()
			dog.size = Vector3(0.42, 0.36, 0.95)
			mesh = dog
		EnemyTypes.FRIES:
			# 감자튀김: 세워 둔 길쭉한 막대 묶음
			var fry := BoxMesh.new()
			fry.size = Vector3(0.38, 0.8, 0.3)
			mesh = fry
		EnemyTypes.POPCORN:
			# 팝콘 통: 위가 넓은 통
			var bucket := CylinderMesh.new()
			bucket.top_radius = 0.5
			bucket.bottom_radius = 0.36
			bucket.height = 0.8
			bucket.radial_segments = 10
			mesh = bucket
		EnemyTypes.KERNEL:
			var kernel := SphereMesh.new()
			kernel.radius = 0.2
			kernel.height = 0.34
			kernel.radial_segments = 8
			kernel.rings = 4
			mesh = kernel
		_:
			# 피자: 세워 든 피자 상자. 넓은 판으로 뒤따르는 음식을 막는다
			var box := BoxMesh.new()
			box.size = Vector3(1.1, 0.9, 0.45)
			mesh = box
	mesh.material = mat
	return mesh


func clear() -> void:
	count = 0
	_puff_count = 0
	# 쓰나미 웨이브에서 늘어난 칸을 스테이지가 바뀔 때 되돌린다
	for t in _capacities.size():
		if _capacities[t] > MIN_INSTANCES:
			_set_capacity(t, MIN_INSTANCES)


## 종류 t의 MultiMesh 칸 수와 버퍼 크기를 cap으로 맞춘다. MultiMesh.buffer는 칸 수 x STRIDE와 크기가 같아야 한다.
func _set_capacity(t: int, cap: int) -> void:
	var mm := _multimeshes[t]
	mm.visible_instance_count = 0
	mm.instance_count = cap
	var buf := PackedFloat32Array()
	buf.resize(cap * STRIDE)
	_buffers[t] = buf
	_capacities[t] = cap


## 종류 t를 n개 그릴 수 있게 칸을 두 배씩 늘린다
func _ensure_capacity(t: int, n: int) -> void:
	var cap := _capacities[t]
	if n <= cap:
		return
	while cap < n:
		cap *= 2
	_set_capacity(t, mini(cap, CAPACITY + PUFF_CAPACITY))


func spawn(t: int, x: float, z: float, hp_mult := 1.0) -> void:
	if count >= CAPACITY:
		return
	xs[count] = x
	zs[count] = z
	hps[count] = EnemyTypes.HP[t] * hp_mult
	max_hps[count] = hps[count]
	flashes[count] = 0.0
	waits[count] = EnemyTypes.WINDUP[t]
	vxs[count] = 0.0
	pushes[count] = 0.0
	if EnemyTypes.BOUNCES[t]:
		vxs[count] = bounce_speed * randf_range(0.7, 1.3) * (1.0 if randf() < 0.5 else -1.0)
	types[count] = t
	ids[count] = _next_id
	_next_id += 1
	count += 1


## 종류별 전진 속도 배율을 정한다 (적 이름 -> 배율). 사전에 없는 종류는 1.0
func set_type_speeds(mults: Dictionary) -> void:
	type_speed.resize(EnemyTypes.COUNT)
	type_speed.fill(1.0)
	for kind: String in mults:
		type_speed[EnemyTypes.BY_NAME[kind]] = float(mults[kind])


## 피해를 주고 처치되었으면 true
func damage(e: int, amount: float) -> bool:
	hps[e] -= amount
	flashes[e] = FLASH_TIME
	return hps[e] <= 0.0


func remove_at(e: int) -> void:
	var last := count - 1
	if e != last:
		xs[e] = xs[last]
		zs[e] = zs[last]
		hps[e] = hps[last]
		max_hps[e] = max_hps[last]
		flashes[e] = flashes[last]
		waits[e] = waits[last]
		vxs[e] = vxs[last]
		pushes[e] = pushes[last]
		types[e] = types[last]
		ids[e] = ids[last]
	count -= 1


## 체력이 0 이하인 적을 처치 연출과 함께 제거. 분열형(팝콘 통)은 작은 적들로 갈라진다.
func remove_dead() -> void:
	var splits: Array[Vector3] = []
	var e := count - 1
	while e >= 0:
		if hps[e] <= 0.0:
			var t := types[e]
			_add_puff(xs[e], zs[e], t)
			if EnemyTypes.SPLIT_INTO[t] >= 0:
				splits.append(Vector3(xs[e], zs[e], t))
			remove_at(e)
		e -= 1
	for sp in splits:
		var t := int(sp.z)
		var into: int = EnemyTypes.SPLIT_INTO[t]
		var n: int = EnemyTypes.SPLIT_COUNT[t]
		for i in n:
			# 부채꼴로 흩어진다
			var off := (float(i) - float(n - 1) * 0.5) * 0.55
			spawn(into, clampf(sp.x + off, -half_width, half_width), sp.y - absf(off) * 0.4, split_hp_mult)


func advance(delta: float, speed_mult := 1.0) -> void:
	_time += delta
	for e in count:
		var t := types[e]
		if pushes[e] > 0.0:
			# 밀려나는 동안은 전진하지 않는다
			var step := minf(pushes[e], PUSH_SPEED * delta)
			pushes[e] -= step
			zs[e] -= step
			if flashes[e] > 0.0:
				flashes[e] -= delta
			continue
		if waits[e] > 0.0:
			waits[e] -= delta
			if flashes[e] > 0.0:
				flashes[e] -= delta
			continue
		zs[e] += EnemyTypes.MOVE_SPEED[t] * type_speed[t] * speed_mult * delta
		if EnemyTypes.BOUNCES[t]:
			xs[e] += vxs[e] * delta
			if absf(xs[e]) > half_width:
				# 벽에 닿으면 안쪽으로 튕긴다
				vxs[e] = -signf(xs[e]) * absf(vxs[e])
				xs[e] = clampf(xs[e], -half_width, half_width)
		var zig: float = EnemyTypes.ZIGZAG[t]
		if zig > 0.0:
			# 적마다 위상이 다른 좌우 흔들림
			xs[e] = clampf(xs[e] + cos(_time * 2.4 + float(ids[e]) * 1.7) * zig * delta, -half_width, half_width)
		if flashes[e] > 0.0:
			flashes[e] -= delta
	var p := _puff_count - 1
	while p >= 0:
		_puff_t[p] -= delta
		if _puff_t[p] <= 0.0:
			_remove_puff(p)
		p -= 1


func render(time: float) -> void:
	# 적 인덱스를 종류별로 한 번만 나눈다 (계수 정렬). 종류마다 전체 적을 다시 훑지 않게 하기 위해서다
	var starts := PackedInt32Array()
	starts.resize(EnemyTypes.COUNT + 1)
	starts.fill(0)
	for e in count:
		starts[types[e] + 1] += 1
	for t in EnemyTypes.COUNT:
		starts[t + 1] += starts[t]
	var cursor := starts.duplicate()
	for e in count:
		var t := types[e]
		_order[cursor[t]] = e
		cursor[t] += 1
	var puffs := PackedInt32Array()
	puffs.resize(EnemyTypes.COUNT)
	puffs.fill(0)
	for p in _puff_count:
		puffs[_puff_type[p]] += 1

	for t in EnemyTypes.COUNT:
		_ensure_capacity(t, starts[t + 1] - starts[t] + puffs[t])
		var buf: PackedFloat32Array = _buffers[t]
		var base_col: Color = EnemyTypes.COLOR[t]
		var puff_col := base_col.lerp(Color.WHITE, 0.6)
		var y0: float = EnemyTypes.HEIGHT[t]
		var n := 0
		for i in range(starts[t], starts[t + 1]):
			var e := _order[i]
			var s := 1.0
			var col := base_col
			if flashes[e] > 0.0:
				s = 1.18
				col = Color.WHITE
			elif waits[e] > 0.0:
				# 돌격 예고: 빠르게 깜빡이며 부풀었다 줄었다 한다
				var blink := sin(time * 40.0) * 0.5 + 0.5
				col = base_col.lerp(Color.WHITE, blink * 0.8)
				s = 1.0 + blink * 0.25
			var y := y0
			if EnemyTypes.CRUMBS[t] > 0:
				# 뜯겨 나간 만큼 작아진다 (판정 크기는 그대로). 바닥에 붙어 있게 높이도 맞춘다
				var left := 0.55 + 0.45 * clampf(hps[e] / max_hps[e], 0.0, 1.0)
				s *= left
				y *= left
			if t == EnemyTypes.JELLY:
				y += absf(sin(time * 7.0 + float(ids[e]) * 1.7)) * 0.18
			var o := n * STRIDE
			buf[o] = s
			buf[o + 1] = 0.0
			buf[o + 2] = 0.0
			buf[o + 3] = xs[e]
			buf[o + 4] = 0.0
			buf[o + 5] = s
			buf[o + 6] = 0.0
			buf[o + 7] = y
			buf[o + 8] = 0.0
			buf[o + 9] = 0.0
			buf[o + 10] = s
			buf[o + 11] = zs[e]
			buf[o + 12] = col.r
			buf[o + 13] = col.g
			buf[o + 14] = col.b
			buf[o + 15] = 1.0
			n += 1
		for p in _puff_count:
			if _puff_type[p] != t:
				continue
			var k := 1.0 - _puff_t[p] / PUFF_TIME
			var sxz := 1.0 + k * 0.9
			var sy := maxf(1.0 - k * 0.85, 0.05)
			var o := n * STRIDE
			buf[o] = sxz
			buf[o + 1] = 0.0
			buf[o + 2] = 0.0
			buf[o + 3] = _puff_x[p]
			buf[o + 4] = 0.0
			buf[o + 5] = sy
			buf[o + 6] = 0.0
			buf[o + 7] = y0 * sy
			buf[o + 8] = 0.0
			buf[o + 9] = 0.0
			buf[o + 10] = sxz
			buf[o + 11] = _puff_z[p]
			buf[o + 12] = puff_col.r
			buf[o + 13] = puff_col.g
			buf[o + 14] = puff_col.b
			buf[o + 15] = 1.0
			n += 1
		_multimeshes[t].buffer = buf
		_multimeshes[t].visible_instance_count = n


func _add_puff(x: float, z: float, t: int) -> void:
	if _puff_count >= PUFF_CAPACITY:
		return
	_puff_x[_puff_count] = x
	_puff_z[_puff_count] = z
	_puff_t[_puff_count] = PUFF_TIME
	_puff_type[_puff_count] = t
	_puff_count += 1


func _remove_puff(p: int) -> void:
	var last := _puff_count - 1
	_puff_x[p] = _puff_x[last]
	_puff_z[p] = _puff_z[last]
	_puff_t[p] = _puff_t[last]
	_puff_type[p] = _puff_type[last]
	_puff_count -= 1
