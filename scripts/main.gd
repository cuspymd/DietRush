extends Node3D
## 게임 루프: 스테이지와 웨이브 진행, 무기와 자동 사격, 떨어지는 아이템, 충돌 판정,
## 칼로리 게이지(방어선 HP), 승패.
##
## 개발용 명령줄 인자 (-- 뒤에 붙인다):
##   --stage=N            스테이지 N부터 시작 (튜닝값 start_stage보다 우선)
##   --wave-mult=X        웨이브 적 수 배율 (튜닝값 wave_size_mult, 스테이지 진행 빠른 확인용)
##   --autopilot          플레이어 자동 좌우 이동
##   --smart-pilot        밸런스 측정용 자동 조종 (급한 적과 아이템을 쫓음)
##   --one-stage          스테이지 하나가 끝나면 결과 한 줄을 출력하고 종료 (밸런스 측정용)
##   --stress=N           시작 시 젤리 N개 추가 스폰 (성능 측정)
##   --god                방어선 HP 감소 없음
##   --log-stats          1초마다 FPS와 개체 수 출력
##   --quit-after=SEC     SEC초 후 종료
##   --screenshot=PATH    종료 직전 화면을 PNG로 저장 (--quit-after와 함께)
##   --crate-now          시작하자마자 건강 몬스터 4종을 하나씩 스폰
##   --weapon=N           무기 계열 N으로 시작 (0 SPREAD, 1 LASER)
##   --level=N            무기 레벨 N으로 시작 (1~5)
##   --knife=N            칼질 오라 레벨 N으로 시작 (0~5)
##   --homing=N           보조 무기 당근 미사일 레벨 N으로 시작 (0~5)
##   --bomb-at=SEC        SEC초에 폭탄을 터뜨린다 (화면 확인용)
##   --choice-now         스테이지 시작 직후 무기 선택 아이템 3개를 떨어뜨린다
##   --debug-panel        디버그 튜닝 패널을 연 상태로 시작
##   --debug-group=NAME   튜닝 패널을 열고 NAME 그룹을 펼친 상태로 시작
##
## 디버그 튜닝 패널: F1 또는 ` 키, 또는 화면 오른쪽 위 TUNE 버튼.

## WAVE_BREAK는 웨이브 사이 휴식이고, wave_index가 -1이면 스테이지 시작 배너다.
enum State { PLAYING, WAVE_BREAK, STAGE_CLEAR, GAME_OVER, VICTORY }

const GRID_CELL := 1.0
## 한 프레임에 진행하는 게임 시간의 상한(초). 프레임이 튀어도 적과 탄이 한 번에 크게 건너뛰지 않게 한다.
## 이보다 느린 프레임에서는 게임이 조금 느리게 흐른다
const MAX_STEP := 0.05

@export var tuning: GameTuning

var state := State.PLAYING
var hp := 0
var stage_index := 0
var wave_index := 0
var to_spawn := 0
## 이번 스테이지에서 처치한 수와 그 칼로리 합 (먹지 않고 막아 낸 칼로리)
var kills := 0
var kcal_blocked := 0
## 이번 스테이지에서 먹은 양 합계. god 모드에서도 센다 (밸런스 측정용)
var eaten_total := 0
## 이번 스테이지에서 웨이브마다 먹은 양 (밸런스 측정용)
var _eaten_by_wave := PackedInt32Array()

## 현재 스테이지 데이터 (StageTable.STAGES의 한 항목)
var _stage: Dictionary = {}

var _spawn_timer := 0.0
var _fire_timer := 0.0
var _stun_timer := 0.0
var _break_timer := 0.0
var _shake := 0.0
var _elapsed := 0.0
var _rng := RandomNumberGenerator.new()

# 건강한 중립 몬스터 (supply_crate.gd)
var _crates: Array[SupplyCrate] = []
var _crate_thresholds := PackedInt32Array()
var _next_crate := 0
var _spawned_total := 0
var _crate_id := 0

# 무기 (기획서 4장). 스테이지마다 SPREAD 레벨 1, 칼 레벨 0으로 처음부터 다시 쌓는다.
var weapon := Weapons.SPREAD
var weapon_level := 1
## 모은 P 아이템 수 (Weapons.P_NEED만큼 모으면 레벨 업, 최고 레벨이면 RUSH)
var power := 0
## RUSH 남은 시간(초)
var rush_left := 0.0
var _pickup_group := 0
## 보조 무기 칼질 오라 레벨 (0 = 없음)
var knife_level := 0
## 보조 무기 당근 미사일 레벨 (0 = 없음)
var homing_level := 0
var _homing_timer := 0.0
## 가진 폭탄 수
var bombs := 0
var _bomb_wave: BombWave
## 터지기를 기다리는 피자 폭발 (x, z, 남은 시간)
var _blasts: Array[Vector3] = []
## 이번 폭탄에 이미 맞은 적 ID
var _bomb_hit := {}
var _bomb_button: Button
var _flash: ColorRect
var _knife_timer := 0.0
var _knife_aura: KnifeAura
var _drones: SideDrones
var _sfx: Sfx
## 이번 스테이지에 쓴 등장 차례 수. 보조 무기 차례와 메인 무기 차례가 번갈아 온다
var _crates_spawned := 0
## 이번 스테이지에서 부순 샐러드 수 (스테이지 규칙 first_weapon)
var _salads_opened := 0
## 시간 차를 두고 나올 건강 몬스터 (종류, X좌표, 남은 시간)
var _late_crates: Array[Vector3] = []
## 건강 몬스터를 먹어 내려간 칼로리 합 (밸런스 측정용)
var healed_total := 0
## 유도탄을 좌우로 번갈아 쏘기 위한 발사 횟수

# 떨어지는 아이템
var _pickups: Array[Pickup] = []
var _water_thresholds := PackedInt32Array()
var _next_water := 0
var _bomb_thresholds := PackedInt32Array()
var _next_bomb := 0
var _hotdog_timer := 0.0
## 아직 내보내지 않은 덤 적의 몫 (_update_horde)
var _horde_debt := 0.0
## 시차를 두고 나올 핫도그 수와 다음 핫도그까지 남은 시간
var _hotdog_queue := 0
var _hotdog_gap := 0.0
var _last_hotdog_x := 99.0

## 적을 X축 칸으로 나눈 공간 격자. 칸마다 적 인덱스 목록.
var _grid: Array[Array] = []
var _grid_cols := 0

# 개발용 옵션
var _stress := 0
var _god := false
var _log_stats := false
var _quit_after := -1.0
var _screenshot_path := ""
var _stats_timer := 0.0
var _crate_now := false
var _weapon_arg := -1
var _level_arg := 0
var _knife_arg := 0
var _homing_arg := 0
var _bomb_at := -1.0
var _choice_now := false
## 밸런스 측정용 자동 조종: 방어선에 가장 가까운 적을 쫓고, 낮게 떨어진 아이템은 받으러 간다
var _smart_pilot := false
## 측정용: 첫 스테이지가 끝나면 결과 한 줄을 출력하고 종료한다
var _one_stage := false
var _stage_time := 0.0
var _items_taken := 0

# 디버그 튜닝 패널
var _debug_panel: DebugPanel
var _tune_button: Button
var _debug_paused := false
## 플레이어가 건 일시정지 (II 버튼, P, Esc). 창이 포커스를 잃거나 앱이 백그라운드로 가도 걸린다
var _user_paused := false
var _pause_button: Button
var _debug_open_at_start := false
var _debug_group_at_start := ""
var _stage_arg := 0

# 연출
var _gauge: KcalGauge
var _banner_sub: Label
var _popups: KcalPopups
var _crumbs: CrumbPool
## 부스러기를 맞은 뒤 남은 무적 시간(초)
var _crumb_grace := 0.0
## 맞은 부스러기 칼로리 중 아직 게이지에 반영되지 않은 소수점 몫
var _crumb_kcal := 0.0

@onready var player: Player = $Player
@onready var enemies: EnemySwarm = $EnemySwarm
@onready var bullets: BulletPool = $BulletPool
@onready var camera: Camera3D = $Camera3D
@onready var stats_label: Label = $HUD/Stats
@onready var center_label: Label = $HUD/Center
@onready var _ground: MeshInstance3D = $Ground
@onready var _world_env: WorldEnvironment = $WorldEnvironment
@onready var _sun: DirectionalLight3D = $Sun


func _ready() -> void:
	if tuning == null:
		tuning = GameTuning.new()
	_register_input()
	_parse_dev_args()
	player.setup(tuning, camera)
	_grid_cols = int(ceil(tuning.field_width / GRID_CELL)) + 2
	enemies.half_width = tuning.field_width * 0.5 - 0.4
	for c in _grid_cols:
		_grid.append([])
	_sfx = Sfx.new()
	_sfx.name = "Sfx"
	add_child(_sfx)
	# 화면 없이 돌리는 테스트와 측정에서는 소리를 내지 않는다
	_sfx.muted = DisplayServer.get_name() == "headless"
	_bomb_wave = BombWave.new()
	_bomb_wave.name = "BombWave"
	_bomb_wave.setup(tuning.field_width)
	add_child(_bomb_wave)
	_crumbs = CrumbPool.new()
	_crumbs.name = "CrumbPool"
	add_child(_crumbs)
	_popups = KcalPopups.new()
	_popups.name = "KcalPopups"
	add_child(_popups)
	_build_hud()
	_knife_aura = KnifeAura.new()
	_knife_aura.name = "KnifeAura"
	player.add_child(_knife_aura)
	_drones = SideDrones.new()
	_drones.name = "SideDrones"
	add_child(_drones)
	_build_debug_panel()
	_start_game()


func _process(frame_delta: float) -> void:
	_elapsed += frame_delta
	_sfx.volume = tuning.sfx_volume
	_update_dev(frame_delta)
	# 게임 진행에는 상한을 둔 시간을 쓴다 (MAX_STEP)
	var delta := minf(frame_delta, MAX_STEP)
	_update_shake(delta)

	if state == State.GAME_OVER or state == State.VICTORY:
		if Input.is_action_just_pressed("restart"):
			_restart_after_end()
	elif _is_paused():
		pass
	else:
		player.autopilot_target = _autopilot_target()
		player.pointer_blocked = _is_pointer_over_debug_ui()
		player.keyboard_blocked = get_viewport().gui_get_focus_owner() is LineEdit
		player.update_move(delta)
		_stage_time += delta
		if state == State.PLAYING:
			_update_spawning(delta)
		_update_firing(delta)
		_update_homing(delta)
		_steer_homing(delta)
		enemies.split_hp_mult = tuning.enemy_hp_mult
		bullets.advance(delta, tuning.spawn_z - 3.0, tuning.field_width * 0.5 + 1.0, tuning.defense_z + 3.0)
		enemies.bounce_speed = tuning.donut_bounce_speed * float(_rule("bounce_mult", 1.0))
		enemies.advance(delta, _speed_mult())
		_update_crates(delta)
		_update_pickups(delta)
		_update_crumbs(delta)
		_resolve_bullet_hits()
		_update_knife(delta)
		_update_bomb(delta)
		_update_blasts(delta)
		_resolve_enemy_reach()
		_update_wave_state(delta)
		_popups.update(delta)

	enemies.render(_elapsed)
	bullets.render()
	_crumbs.render(_elapsed)
	_update_hud()


func _unhandled_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	var clicked := mb != null and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT
	if not clicked:
		return
	if state == State.GAME_OVER or state == State.VICTORY:
		_restart_after_end()
	elif _user_paused:
		# 일시정지 중에는 화면 아무 곳이나 누르면 이어 한다 (자동으로 멈춘 뒤 버튼을 찾지 않아도 되게)
		_set_user_paused(false)


## 창이 포커스를 잃거나 앱이 백그라운드로 가면 저절로 멈춘다. 돌아와도 플레이어가 이어 하기 전까지는 멈춰 있다
func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
		if _can_auto_pause():
			_set_user_paused(true)


## 화면 없이 돌리는 테스트와 자동 조종 측정은 포커스와 상관없이 계속 돈다
func _can_auto_pause() -> bool:
	return is_node_ready() and DisplayServer.get_name() != "headless" and not player.autopilot


func _is_paused() -> bool:
	return _debug_paused or _user_paused


## 끝난 화면(게임 오버, 전체 클리어)에서는 멈출 것이 없으므로 걸지 않는다
func _set_user_paused(on: bool) -> void:
	if on and (state == State.GAME_OVER or state == State.VICTORY):
		return
	_user_paused = on


func _toggle_user_pause() -> void:
	_set_user_paused(not _user_paused)


# --- 게임 흐름 ---------------------------------------------------------------

## 새 게임: start_stage(또는 --stage)부터 시작한다
func _start_game() -> void:
	var first := _stage_arg if _stage_arg > 0 else tuning.start_stage
	_begin_stage(clampi(first, 1, StageTable.COUNT) - 1)


## 게임 오버면 같은 스테이지를 다시, 전체 클리어면 새 게임
func _restart_after_end() -> void:
	if state == State.VICTORY:
		_start_game()
	else:
		_retry_stage()


## 현재 스테이지를 처음부터 다시 한다
func _retry_stage() -> void:
	_begin_stage(stage_index)


## 스테이지를 처음부터 시작한다. 칼로리 게이지와 무기(메인, 보조)를 모두 처음으로 되돌린다.
## 개발용 --weapon, --level, --knife 인자가 있으면 그 상태로 시작한다.
func _begin_stage(index: int) -> void:
	stage_index = clampi(index, 0, StageTable.COUNT - 1)
	_stage = StageTable.get_stage(stage_index)
	_user_paused = false
	weapon = clampi(_weapon_arg, 0, Weapons.COUNT - 1) if _weapon_arg >= 0 else Weapons.SPREAD
	weapon_level = clampi(_level_arg, 1, Weapons.MAX_LEVEL) if _level_arg > 0 else 1
	knife_level = clampi(_knife_arg, 0, Weapons.KNIFE_MAX)
	homing_level = clampi(_homing_arg, 0, Weapons.HOMING_MAX)
	_homing_timer = 0.0
	bombs = tuning.bomb_start
	_bomb_wave.stop()
	power = 0
	rush_left = 0.0
	_knife_timer = 0.0
	_crates_spawned = 0
	_salads_opened = 0
	healed_total = 0
	_blasts.clear()
	_apply_knife_level()
	enemies.clear()
	bullets.clear()
	_popups.clear()
	_clear_pickups()
	_crumbs.clear()
	_crumb_grace = 0.0
	_crumb_kcal = 0.0
	hp = tuning.base_hp
	kills = 0
	kcal_blocked = 0
	eaten_total = 0
	_eaten_by_wave.resize(_wave_count())
	_eaten_by_wave.fill(0)
	_stage_time = 0.0
	_items_taken = 0
	_stun_timer = 0.0
	_fire_timer = 0.0
	_hotdog_timer = float(_stage.hotdog_every) * tuning.hotdog_every_mult * 0.5
	_hotdog_queue = 0
	_hotdog_gap = 0.0
	_horde_debt = 0.0
	player.position.x = 0.0
	_reset_crates()
	enemies.set_type_speeds(_rule("type_speed", {}))
	_apply_theme()
	_gauge.set_value(0, tuning.base_hp, true)
	# 시작 배너를 띄운 뒤 첫 웨이브로 넘어간다
	wave_index = -1
	to_spawn = 0
	state = State.WAVE_BREAK
	_break_timer = tuning.stage_intro
	print("[stage] %d %s" % [stage_index + 1, _stage.title])
	if _crate_now:
		for kind in SupplyCrate.COUNT:
			_spawn_crate(kind, (float(kind) - 1.5) * 2.6, -12.0)
	if _choice_now or _rule("start_choice", false):
		_drop_weapon_choice(0.0, -14.0)
	_spawn_burst(_stress)


## 스테이지 규칙 값 (stage_table.gd의 rule). 이 스테이지에 그 규칙이 없으면 fallback
func _rule(key: String, fallback: Variant) -> Variant:
	return (_stage.get("rule", {}) as Dictionary).get(key, fallback)


## 스테이지마다 바닥색, 배경색, 환경광, 해 밝기를 바꾼다 (stage_table.gd의 theme)
func _apply_theme() -> void:
	var plane := _ground.mesh as PrimitiveMesh
	var mat: StandardMaterial3D = plane.material as StandardMaterial3D if plane != null else null
	if mat != null:
		mat.albedo_color = StageTable.theme_value(_stage, "ground")
	var env := _world_env.environment
	env.background_color = StageTable.theme_value(_stage, "background")
	env.ambient_light_color = StageTable.theme_value(_stage, "ambient")
	env.ambient_light_energy = StageTable.theme_value(_stage, "ambient_energy")
	_sun.light_energy = StageTable.theme_value(_stage, "sun")


func _wave_count() -> int:
	return (_stage.waves as Array).size()


func _wave_size(i: int) -> int:
	return maxi(1, roundi(float(_stage.waves[i]) * tuning.wave_size_mult))


## 적 전진 속도 배율 = 웨이브 배율 x 스테이지 배율.
## 웨이브 배율은 speed_ramp_wave(기본 3) 웨이브부터 마지막 웨이브까지 enemy_speed_mult에서
## final_speed_mult까지 고르게 오른다 (5웨이브 스테이지: 2.0, 2.0, 2.33, 2.67, 3.0).
## 무기가 세지는 만큼 뒤 웨이브일수록 적도 빨라지게 하기 위해서다. 필드에 있는 적에게도 바로 적용된다.
func _speed_mult() -> float:
	return _wave_speed_mult(wave_index) * float(_stage.speed)


func _wave_speed_mult(i: int) -> float:
	var base := tuning.enemy_speed_mult
	var start := tuning.speed_ramp_wave - 1
	var last := _wave_count() - 1
	if i < start or last < start:
		return base
	var steps := last - start + 1
	return lerpf(base, tuning.final_speed_mult, float(i - start + 1) / float(steps))


## 웨이브와 별개로 젤리 n마리를 필드 위쪽에 흩뿌린다 (성능 측정, 디버그용)
func _spawn_burst(n: int) -> void:
	var half := tuning.field_width * 0.5 - 0.4
	for i in n:
		enemies.spawn(EnemyTypes.JELLY, _rng.randf_range(-half, half), _rng.randf_range(tuning.spawn_z, -8.0), tuning.enemy_hp_mult)


func _begin_wave() -> void:
	state = State.PLAYING
	to_spawn = _wave_size(wave_index)
	# 무리 단위로 나와 웨이브 몫을 조금 넘긴 만큼이 쌓여 상자가 점점 일찍 나오지 않게 맞춘다
	_spawned_total = 0
	for i in wave_index:
		_spawned_total += _wave_size(i)
	_spawn_timer = 0.0
	_sfx.play("wave")
	if wave_index == 0:
		_queue_first_salad()


func _update_wave_state(delta: float) -> void:
	match state:
		State.PLAYING:
			if to_spawn == 0 and enemies.count == 0:
				if wave_index + 1 < _wave_count():
					state = State.WAVE_BREAK
					_break_timer = float(_rule("wave_break", tuning.wave_break))
				elif stage_index + 1 < StageTable.COUNT:
					_clear_stage()
					state = State.STAGE_CLEAR
					_break_timer = tuning.stage_clear_time
				else:
					_clear_stage()
					state = State.VICTORY
		State.WAVE_BREAK:
			_break_timer -= delta
			if _break_timer <= 0.0:
				wave_index += 1
				_begin_wave()
		State.STAGE_CLEAR:
			_break_timer -= delta
			if _break_timer <= 0.0:
				_begin_stage(stage_index + 1)


func _clear_stage() -> void:
	_sfx.play("clear" if stage_index + 1 < StageTable.COUNT else "victory")
	_crumbs.clear()
	if _one_stage:
		print("[result] stage=%d eaten=%d time=%.0f items=%d weapon=%s lv=%d knife=%d homing=%d bombs_left=%d healed=%d hp=%d waves=%s" % [
			stage_index + 1, eaten_total, _stage_time, _items_taken, Weapons.NAMES[weapon], weapon_level, knife_level, homing_level, bombs, healed_total, hp, "/".join(Array(_eaten_by_wave))])
		get_tree().quit()
	# 남은 건강 몬스터는 치운다 (클리어 배너 중에 열리지 않게). 떨어지는 아이템은 계속 먹을 수 있다.
	for crate in _crates:
		crate.queue_free()
	_crates.clear()
	_late_crates.clear()
	print("[stage] %d clear hp=%d kills=%d" % [stage_index + 1, hp, kills])


func _update_spawning(delta: float) -> void:
	_spawn_timer -= delta
	var half := tuning.field_width * 0.5
	while to_spawn > 0 and _spawn_timer <= 0.0:
		var pattern := StageTable.pick(_stage.patterns, _rng.randf())
		var n := _spawn_pattern(pattern)
		# 큰 패턴일수록 다음 패턴까지 오래 기다린다 (interval은 4마리분 간격)
		_spawn_timer += float(_stage.interval) * tuning.spawn_interval_mult * float(n) / 4.0
		to_spawn = maxi(to_spawn - n, 0)
		_spawned_total += n
		_update_horde(n)
		while _next_crate < _crate_thresholds.size() and _spawned_total >= _crate_thresholds[_next_crate]:
			_next_crate += 1
			_spawn_crate_turn()
		while _next_water < _water_thresholds.size() and _spawned_total >= _water_thresholds[_next_water]:
			_next_water += 1
			_drop_item(Pickup.WATER, _rng.randf_range(-half + 0.8, half - 0.8), tuning.spawn_z + 2.0)
		while _next_bomb < _bomb_thresholds.size() and _spawned_total >= _bomb_thresholds[_next_bomb]:
			_next_bomb += 1
			_spawn_crate(SupplyCrate.MELON, _rng.randf_range(-half + 0.8, half - 0.8), tuning.spawn_z)
	_update_hotdogs(delta)


## 출현 패턴 하나를 필드 위쪽에 만들고, 웨이브 몫에서 뺄 적 수를 돌려준다 (stage_table.gd 참고).
## 튼튼한 적(피자, 감자튀김, 팝콘 통)은 여러 마리분으로 센다.
func _spawn_pattern(pattern: String) -> int:
	var half := tuning.field_width * 0.5
	var z0 := tuning.spawn_z
	var hpm := tuning.enemy_hp_mult
	var n := 0
	match pattern:
		"scatter":
			# 필드 절반 남짓한 폭에 듬성듬성 흩어진 젤리 떼. 앞뒤 간격도 제각각이라 줄을 이루지 않는다
			var cnt := _rng.randi_range(6, 8)
			var span := _rng.randf_range(4.0, 6.5)
			var left := _rng.randf_range(-half + 0.4, half - 0.4 - span)
			var slot := span / float(cnt)
			for i in cnt:
				var x := left + slot * (float(i) + _rng.randf_range(0.15, 0.85))
				enemies.spawn(EnemyTypes.JELLY, x, z0 - _rng.randf_range(0.0, 3.0), hpm)
			n = cnt
		"wall":
			# 어깨를 맞댄 피자 2~4개(앞뒤로 조금씩 어긋남)와 그 뒤에 숨은 젤리 무리.
			# 관통탄으로 뚫거나 옆으로 돌아간다
			var w := _rng.randi_range(2, 4)
			var span := float(w - 1) * 1.15
			var cx := _rng.randf_range(-half + 0.6 + span * 0.5, half - 0.6 - span * 0.5)
			for i in w:
				var x := cx - span * 0.5 + float(i) * 1.15 + _rng.randf_range(-0.12, 0.12)
				enemies.spawn(EnemyTypes.PIZZA, x, z0 - _rng.randf_range(0.0, 0.7), hpm)
			var behind := _rng.randi_range(4, 7)
			for i in behind:
				var x := clampf(cx + _rng.randf_range(-span * 0.5, span * 0.5), -half + 0.4, half - 0.4)
				enemies.spawn(EnemyTypes.JELLY, x, z0 - 1.2 - _rng.randf_range(0.0, 1.5), hpm)
			# 피자는 5발이 필요하므로 웨이브 몫을 3마리분으로 센다
			n = w * 3 + behind
		"column":
			# 한 레인을 따라 앞뒤로 이어진 행렬. 좌우로 조금씩 흔들리고 간격도 고르지 않다
			var length := _rng.randi_range(6, 9)
			var x := _rng.randf_range(-half + 0.9, half - 0.9)
			var z := z0
			for i in length:
				var t := _pick_type()
				enemies.spawn(t, x + _rng.randf_range(-0.3, 0.3), z, hpm)
				z -= _rng.randf_range(0.7, 1.2)
				# 섞여 나온 튼튼한 적(피자, 감자튀김)은 여러 마리분으로 센다
				n += int(EnemyTypes.QUOTA[t])
		"donut_pack":
			var cnt := _rng.randi_range(4, 6)
			var cx := _rng.randf_range(-half + 1.0, half - 1.0)
			for i in cnt:
				enemies.spawn(EnemyTypes.DONUT, clampf(cx + _rng.randf_range(-1.0, 1.0), -half + 0.4, half - 0.4),
						z0 - _rng.randf_range(0.0, 1.5), hpm)
			n = cnt
		"fries_line":
			# 감자튀김 3~4개가 필드에 흩어져 지그재그로 내려온다 (앞뒤로 어긋나 있어 한 줄이 아니다)
			var cnt := _rng.randi_range(3, 4)
			var gap := (tuning.field_width - 1.6) / float(cnt)
			for i in cnt:
				var x := -half + 0.8 + gap * (float(i) + _rng.randf_range(0.2, 0.8))
				enemies.spawn(EnemyTypes.FRIES, x, z0 - _rng.randf_range(0.0, 3.0), hpm)
			# 감자튀김은 2발이 필요하므로 2마리분으로 센다
			n = cnt * 2
		"popcorn":
			# 팝콘 통 1~2개. 처치하면 팝콘 알 4개로 갈라지므로 통 하나를 5마리분으로 센다
			var cnt := _rng.randi_range(1, 2)
			for i in cnt:
				enemies.spawn(EnemyTypes.POPCORN, _rng.randf_range(-half + 0.8, half - 0.8), z0 - float(i) * 1.5, hpm)
			n = cnt * 5
		_:
			# cluster: mix 비율로 뽑은 무리
			var cnt := _rng.randi_range(tuning.cluster_min, maxi(tuning.cluster_min, tuning.cluster_max))
			var cx := _rng.randf_range(-half + 0.8, half - 0.8)
			for i in cnt:
				var x := clampf(cx + _rng.randf_range(-0.9, 0.9), -half + 0.4, half - 0.4)
				var t := _pick_type()
				enemies.spawn(t, x, z0 - _rng.randf_range(0.0, 1.5), hpm)
				n += int(EnemyTypes.QUOTA[t])
	return n


func _is_tsunami(wave: int) -> bool:
	return wave >= tuning.horde_wave and tuning.tsunami_ratio > 0.0


## 뒤 웨이브(horde_wave부터)에는 적 n마리가 나올 때마다 정해진 비율만큼 적을 덤으로 낸다.
## 조금씩 흘리지 않고 모아서 빽빽한 떼로 내보내, 세진 무기로 한꺼번에 쓸어버리게 한다.
## 그다음 웨이브부터는 필드를 뒤덮는 쓰나미가 된다. 웨이브의 적 수와 길이는 그대로다.
## 한 무리의 구성은 스테이지 표의 horde, tsunami를 따른다 (스테이지의 대표 적으로 절정을 만든다).
## 덤의 양은 웨이브 몫의 비율이라 구성과 상관없이 같다. 무리가 작으면 더 자주 나온다.
func _update_horde(n: int) -> void:
	if wave_index < tuning.horde_wave - 1:
		return
	var tsunami := _is_tsunami(wave_index)
	var group := StageTable.horde_group(_stage, tsunami)
	var cost := float(maxi(StageTable.group_quota(group), 1))
	var stage_mult := lerpf(1.0, tuning.horde_last_stage_mult, float(stage_index) / float(StageTable.COUNT - 1))
	_horde_debt += float(n) * stage_mult * (tuning.tsunami_ratio if tsunami else tuning.horde_ratio)
	while _horde_debt >= cost:
		_horde_debt -= cost
		_spawn_horde(group, 3.8 if tsunami else 1.4, 4.0 if tsunami else 2.5)


## 좌우 ±spread, 앞뒤 depth 안에 무리를 흩뿌린다.
## 큰 적(피자, 팝콘 통)은 서로 떨어뜨려 벽이 되지 않게 떼 사이사이에 두고, 핫도그는 시차를 두고 뒤따르게 한다.
func _spawn_horde(group: Dictionary, spread: float, depth: float) -> void:
	var limit := tuning.field_width * 0.5 - 0.4
	var cx := _rng.randf_range(spread - limit, limit - spread)
	var hpm := tuning.enemy_hp_mult
	for kind: String in group:
		var t: int = EnemyTypes.BY_NAME[kind]
		var cnt := int(group[kind])
		if t == EnemyTypes.HOTDOG:
			_hotdog_queue += cnt
			continue
		var big: bool = int(EnemyTypes.QUOTA[t]) >= 3
		for i in cnt:
			if big:
				var slot := spread * 2.0 / float(cnt)
				var x := cx - spread + slot * (float(i) + _rng.randf_range(0.3, 0.7))
				enemies.spawn(t, x, tuning.spawn_z - depth * _rng.randf_range(0.2, 0.6), hpm)
			else:
				enemies.spawn(t, clampf(cx + _rng.randf_range(-spread, spread), -limit, limit),
						tuning.spawn_z - _rng.randf_range(0.0, depth), hpm)


## 핫도그(돌격형): 웨이브 스폰 중 일정 간격으로 따로 나온다. 한 무리라도 동시에 나오지 않고
## 한 마리씩 시차(hotdog_stagger)를 두고 서로 다른 레인에 나온다.
## 등장 직후 잠깐 번쩍이며 예고한 뒤 빠르게 달려온다.
func _update_hotdogs(delta: float) -> void:
	if _hotdog_queue > 0:
		_hotdog_gap -= delta
		if _hotdog_gap <= 0.0:
			_hotdog_gap = tuning.hotdog_stagger
			_hotdog_queue -= 1
			_spawn_hotdog()
	var every := _hotdog_interval()
	if to_spawn <= 0 or every <= 0.0:
		return
	_hotdog_timer -= delta
	if _hotdog_timer > 0.0:
		return
	_hotdog_timer += every * _rng.randf_range(0.75, 1.25)
	_hotdog_queue += int(_stage.hotdog_group)
	_hotdog_gap = minf(_hotdog_gap, 0.0)


## 지금의 핫도그 출현 간격(초). 뒤 웨이브일수록, 또 한 웨이브 안에서는 후반일수록 짧아진다.
## 무기가 세지는 만큼 긴장감이 떨어지지 않게 하기 위해서다.
func _hotdog_interval() -> float:
	var every: float = float(_stage.hotdog_every) * tuning.hotdog_every_mult
	var progress := clampf(float(wave_index) / float(maxi(_wave_count() - 1, 1)), 0.0, 1.0)
	every *= lerpf(1.0, tuning.hotdog_last_wave_mult, progress)
	if wave_index >= 0 and to_spawn * 2 < _wave_size(wave_index):
		every *= tuning.hotdog_late_mult
	return every


func _spawn_hotdog() -> void:
	var half := tuning.field_width * 0.5 - 0.6
	# 바로 전 핫도그와 다른 레인에 나온다
	var x := 0.0
	for attempt in 8:
		x = _rng.randf_range(-half, half)
		if absf(x - _last_hotdog_x) >= 2.0:
			break
	_last_hotdog_x = x
	var z := tuning.spawn_z + 1.0
	enemies.spawn(EnemyTypes.HOTDOG, x, z, tuning.enemy_hp_mult)
	_popups.spawn(x, z, "!", EnemyTypes.COLOR[EnemyTypes.HOTDOG].lerp(Color.WHITE, 0.3), 1.8)


func _pick_type() -> int:
	var kind := StageTable.pick(_stage.mix, _rng.randf())
	return EnemyTypes.BY_NAME.get(kind, EnemyTypes.JELLY)


func _update_firing(delta: float) -> void:
	rush_left = maxf(rush_left - delta, 0.0)
	if _stun_timer > 0.0:
		_stun_timer -= delta
		return
	var rate: float = [tuning.fire_rate, tuning.laser_fire_rate][weapon]
	if rush_left > 0.0:
		rate *= tuning.rush_fire_mult
	var interval := 1.0 / rate
	_fire_timer = maxf(_fire_timer - delta, -interval)
	while _fire_timer <= 0.0:
		_fire_timer += interval
		_fire_volley()


## 무기 계열과 레벨에 따라 한 번 쏜다 (scripts/weapons.gd)
func _fire_volley() -> void:
	var half := tuning.field_width * 0.5
	var px := player.position.x
	var z := tuning.player_z + tuning.muzzle_offset_z
	var lv := weapon_level
	_sfx.play("shoot_laser" if weapon == Weapons.LASER else "shoot_spread")
	match weapon:
		Weapons.SPREAD:
			# 좁은 부채꼴
			var n := Weapons.spread_shots(lv)
			for s in n:
				var a := deg_to_rad((float(s) - float(n - 1) * 0.5) * tuning.spread_deg)
				bullets.spawn(BulletPool.FORK, px, z, sin(a) * tuning.bullet_speed, -cos(a) * tuning.bullet_speed,
						tuning.bullet_damage, tuning.bullet_pierce, tuning.bullet_radius)
		Weapons.LASER:
			# 나란한 직선 관통탄. 피해는 레벨마다 +15%
			var lines: int = Weapons.LASER_LINES[lv - 1]
			var pierce: int = Weapons.LASER_PIERCE[lv - 1]
			var dmg := tuning.laser_damage * (1.0 + 0.15 * float(lv - 1))
			for s in lines:
				var x := clampf(px + (float(s) - float(lines - 1) * 0.5) * tuning.laser_spacing, -half, half)
				bullets.spawn(BulletPool.LASER, x, z, 0.0, -tuning.laser_speed, dmg, pierce, tuning.laser_radius)


# --- 보조 무기: 당근 미사일 ---------------------------------------------------

## 레벨별 간격으로 유도탄을 쏜다. 메인 무기와 별개라 기절해도 멈추지 않고 RUSH의 영향도 받지 않는다
func _update_homing(delta: float) -> void:
	_place_drones()
	_drones.follow(delta, player.position.x, tuning.player_z, _drone_limit())
	_homing_timer = maxf(_homing_timer - delta, 0.0)
	if homing_level <= 0 or _homing_timer > 0.0 or enemies.count == 0:
		return
	_homing_timer = Weapons.HOMING_INTERVAL[homing_level - 1] * tuning.homing_interval_mult
	_fire_homing()


## 레벨에 맞는 수의 보조 기체를 플레이어 양옆에 둔다
func _place_drones() -> void:
	var n: int = Weapons.HOMING_DRONES[homing_level - 1] if homing_level > 0 else 0
	if n != _drones.count:
		_drones.set_count(n, player.position.x, tuning.player_z, _drone_limit())


func _drone_limit() -> float:
	return tuning.field_width * 0.5 - 0.2


## 보조 기체마다 한 발씩, 바깥쪽으로 조금 벌어지며 나가서 앞쪽 폭 안의 가까운 적을 쫓는다
func _fire_homing() -> void:
	_place_drones()
	_sfx.play("homing")
	for i in _drones.count:
		var at := _drones.drone_position(i)
		var a := deg_to_rad(10.0 * signf(SideDrones.SLOTS[i].x))
		bullets.spawn(BulletPool.CARROT, at.x, at.z + tuning.muzzle_offset_z, sin(a) * tuning.homing_speed, -cos(a) * tuning.homing_speed,
				tuning.homing_damage, 0, tuning.homing_radius)


## 유도탄이 앞쪽의 가장 가까운 적을 향해 방향을 튼다. 속력은 그대로다.
## 플레이어 위치에서 좌우 homing_lock_width 안의 적만 새로 노린다. 탄 위치를 기준으로 하면 날아가며
## 옆 적을 잇달아 잡아 필드 전체를 덮는다. 가만히 서서 필드 전체를 막을 수 없게 하기 위해서다.
## 이미 다른 유도탄들이 처치할 만큼 노리는 적은 건너뛰어, 몰려오는 적을 나눠 맡는다.
func _steer_homing(delta: float) -> void:
	if enemies.count == 0:
		return
	var exs := enemies.xs
	var ezs := enemies.zs
	var eids := enemies.ids
	var max_turn := tuning.homing_turn * delta
	var index_of := {}
	for e in enemies.count:
		index_of[eids[e]] = e
	# 적 ID -> 그 적을 노리는 유도탄들의 피해 합
	var claimed := {}
	for b in bullets.count:
		if bullets.kinds[b] == BulletPool.CARROT and bullets.targets[b] != 0:
			claimed[bullets.targets[b]] = float(claimed.get(bullets.targets[b], 0.0)) + bullets.damages[b]
	for b in bullets.count:
		if bullets.kinds[b] != BulletPool.CARROT:
			continue
		var bx := bullets.xs[b]
		var bz := bullets.zs[b]
		# 쫓던 적이 살아 있으면 계속 쫓고, 없으면 새로 고른다
		var tid := bullets.targets[b]
		var target: int = index_of.get(tid, -1)
		if target < 0 or ezs[target] > bz:
			target = -1
			if tid != 0:
				claimed[tid] = float(claimed.get(tid, 0.0)) - bullets.damages[b]
			var best := INF
			for e in enemies.count:
				var dz := bz - ezs[e]
				if dz < 0.0 or enemies.hps[e] <= 0.0 or absf(exs[e] - player.position.x) > tuning.homing_lock_width:
					continue
				if float(claimed.get(eids[e], 0.0)) >= enemies.hps[e]:
					continue
				var d := dz * dz + (exs[e] - bx) * (exs[e] - bx) * 2.0
				if d < best:
					best = d
					target = e
			bullets.targets[b] = eids[target] if target >= 0 else 0
			if target >= 0:
				claimed[eids[target]] = float(claimed.get(eids[target], 0.0)) + bullets.damages[b]
		if target < 0:
			continue
		var v := Vector2(bullets.vxs[b], bullets.vzs[b])
		var want := Vector2(exs[target] - bx, ezs[target] - bz).angle()
		var cur := v.angle()
		var diff := wrapf(want - cur, -PI, PI)
		var na := cur + clampf(diff, -max_turn, max_turn)
		var speed := v.length()
		bullets.vxs[b] = cos(na) * speed
		bullets.vzs[b] = sin(na) * speed


## 음식을 먹어 칼로리 게이지가 찬다. x, z는 먹은 위치 (연출용)
func _damage_line(amount: int, x: float, z: float) -> void:
	_shake = 0.3
	eaten_total += amount
	_eaten_by_wave[clampi(wave_index, 0, _wave_count() - 1)] += amount
	_gauge.bump()
	_sfx.play("eat")
	_popups.spawn(x, z, "+%d" % amount, Color(1.0, 0.3, 0.28), 1.3)
	if _god:
		return
	hp = maxi(hp - amount, 0)
	if hp == 0:
		state = State.GAME_OVER
		_sfx.play("gameover")


# --- 건강한 중립 몬스터 (기획서 2.4) ---------------------------------------------------

func _reset_crates() -> void:
	for crate in _crates:
		crate.queue_free()
	_crates.clear()
	_late_crates.clear()
	_spawned_total = 0
	_next_crate = 0
	# 보조 무기 차례와 샐러드 차례를 웨이브마다 나눠 웨이브 중반에 낸다 (1개면 절반, 2개면 1/3과 2/3 지점, 조금씩 무작위).
	var total := 0
	var per_wave := _crates_per_wave(maxi(0, int(_stage.crates) + tuning.crate_count_add))
	_crate_thresholds = PackedInt32Array()
	for i in _wave_count():
		var size := _wave_size(i)
		for k in per_wave[i]:
			var at := float(k + 1) / float(per_wave[i] + 1) + _rng.randf_range(-0.08, 0.08)
			_crate_thresholds.append(total + int(size * at))
		total += size
	# 물병은 상자 사이 구간에 떨어지게 조금 어긋나게 둔다
	_next_water = 0
	_water_thresholds = PackedInt32Array()
	for k in tuning.water_per_stage:
		_water_thresholds.append(int(total * (k + 0.6) / float(tuning.water_per_stage)))
	# 수박은 따로 정해진 지점에 낸다
	_next_bomb = 0
	_bomb_thresholds = PackedInt32Array()
	for k in tuning.bomb_per_stage:
		_bomb_thresholds.append(int(total * (k + 0.5) / float(tuning.bomb_per_stage)))


## 상자 n개를 웨이브에 고르게 나눈다. 남는 몫은 적이 많은 뒤 웨이브에 주고,
## 웨이브 수보다 적으면 앞 웨이브부터 하나씩 준다.
func _crates_per_wave(n: int) -> PackedInt32Array:
	var waves := _wave_count()
	var base := n / waves
	var extra := n % waves
	var out := PackedInt32Array()
	for i in waves:
		var gets_extra := i < extra if base == 0 else i >= waves - extra
		out.append(base + (1 if gets_extra else 0))
	return out


## 보조 무기 차례와 메인 무기 차례(샐러드)를 번갈아 낸다. 첫 차례는 보조 무기다.
## 보조 무기 차례에는 브로콜리(칼)와 당근(유도탄)이 시간 차를 두고 다른 쪽에서 나온다. 하나를 놓쳐도 하나가 남는다.
## 최고 레벨이 된 보조 무기의 몬스터는 나오지 않고, 둘 다 최고 레벨이면 샐러드가 나온다.
func _spawn_crate_turn() -> void:
	_crates_spawned += 1
	var kinds: Array[int] = []
	if _crates_spawned % 2 == 1:
		kinds = _sub_crates()
	if kinds.is_empty():
		kinds = [SupplyCrate.SALAD]
	elif kinds.size() > 1 and not _rule("knife_first", false) and _rng.randf() < 0.5:
		# knife_first 규칙이 있으면 브로콜리(칼)가 늘 먼저 나온다
		kinds.reverse()
	var limit := tuning.field_width * 0.5 - 0.8
	var side := 1.0 if _rng.randf() < 0.5 else -1.0
	for i in kinds.size():
		var x := _rng.randf_range(-limit, limit) if kinds.size() == 1 else side * _rng.randf_range(1.0, limit)
		if i == 0:
			_spawn_crate(kinds[i], x, tuning.spawn_z)
		else:
			_late_crates.append(Vector3(kinds[i], x, tuning.crate_pair_delay * _rng.randf_range(0.8, 1.2)))
		side = -side


## 무기가 가장 약한 첫 웨이브를 넘기기 쉽게, 등장 차례와 별개로 샐러드(메인 무기)를 웨이브 초반에 하나 더 낸다
func _queue_first_salad() -> void:
	if _crate_thresholds.is_empty():
		return
	var limit := tuning.field_width * 0.5 - 1.5
	_late_crates.append(Vector3(SupplyCrate.SALAD, _rng.randf_range(-limit, limit), tuning.first_salad_delay))


## 아직 최고 레벨이 아닌 보조 무기를 주는 몬스터 종류
func _sub_crates() -> Array[int]:
	var out: Array[int] = []
	if knife_level < Weapons.KNIFE_MAX:
		out.append(SupplyCrate.BROCCOLI)
	if homing_level < Weapons.HOMING_MAX:
		out.append(SupplyCrate.CARROT)
	return out


func _spawn_crate(kind: int, x: float, z: float) -> void:
	_crate_id += 1
	var crate := SupplyCrate.new()
	# 적 ID(양수)와 겹치지 않게 음수 ID를 쓴다. 관통탄 중복 타격 방지용.
	crate.setup(kind, tuning.crate_hits, -_crate_id)
	crate.position = Vector3(x, 0.0, z)
	add_child(crate)
	_crates.append(crate)
	print("[crate] spawned %s x=%.1f" % [SupplyCrate.NAMES[kind], x])


## 부수지 못해 방어선에 닿으면 건강식을 먹은 것이라 칼로리 게이지가 내려간다.
## 웨이브의 적을 다 처치하면 혼자 천천히 내려오는 빈 시간이 없게 빨리 내려온다.
func _update_crates(delta: float) -> void:
	for i in range(_late_crates.size() - 1, -1, -1):
		var late := _late_crates[i]
		late.z -= delta
		_late_crates[i] = late
		if late.z <= 0.0:
			_late_crates.remove_at(i)
			_spawn_crate(int(late.x), late.y, tuning.spawn_z)
	var field_empty := wave_index >= 0 and to_spawn == 0 and enemies.count == 0
	var speed := maxf(tuning.crate_speed, tuning.crate_clear_speed) if field_empty else tuning.crate_speed
	for i in range(_crates.size() - 1, -1, -1):
		var crate := _crates[i]
		crate.advance(delta, speed, tuning.field_width * 0.5 - 0.6)
		if crate.position.z >= tuning.defense_z:
			_crates.remove_at(i)
			_eat_healthy(crate)
			crate.queue_free()


func _eat_healthy(crate: SupplyCrate) -> void:
	var amount := mini(tuning.crate_heal, tuning.base_hp - hp)
	healed_total += amount
	_sfx.play("heal")
	hp += amount
	print("[crate] eaten %s heal=%d" % [SupplyCrate.NAMES[crate.kind], amount])
	_popups.spawn(crate.position.x, tuning.defense_z - 0.5, "-%d KCAL" % amount if amount > 0 else "YUM!", Color(0.45, 1.0, 0.45), 1.3)


## 부수면 종류에 맞는 아이템이 떨어진다. 게임은 멈추지 않는다.
func _open_crate(crate: SupplyCrate) -> void:
	_sfx.play("crate_open")
	_crates.erase(crate)
	crate.queue_free()
	print("[crate] opened %s" % SupplyCrate.NAMES[crate.kind])
	var x := crate.position.x
	var z := crate.position.z
	match crate.kind:
		SupplyCrate.MELON:
			_drop_item(Pickup.BOMB, x, z)
		SupplyCrate.BROCCOLI:
			_drop_item(Pickup.KNIFE, x, z)
		SupplyCrate.CARROT:
			_drop_item(Pickup.HOMING, x, z)
		_:
			_salads_opened += 1
			var first: String = _rule("first_weapon", "")
			if _salads_opened == 1 and Weapons.NAMES.has(first):
				# 스테이지 규칙: 첫 샐러드는 고르기 대신 정해진 무기 하나만 준다
				_drop_item(Pickup.WEAPON, x, z, Weapons.NAMES.find(first))
			else:
				_drop_weapon_choice(x, z)


# --- 떨어지는 아이템 ----------------------------------------------------------

func _drop_item(kind: int, x: float, z: float, weapon_kind := -1) -> Pickup:
	var item := Pickup.new()
	item.setup(kind, weapon_kind if weapon_kind >= 0 else _rng.randi_range(0, Weapons.COUNT - 1))
	item.position = Vector3(x, 0.0, z)
	item.vx = tuning.item_drift * (1.0 if _rng.randf() < 0.5 else -1.0)
	add_child(item)
	_pickups.append(item)
	return item


## 메인 무기 아이템 2개(빨강, 파랑). 지금 무기와 같은 색은 레벨 +1, 다른 색은 레벨을 유지한 채 계열이 바뀐다.
func _drop_weapon_choice(x: float, z: float) -> void:
	_scatter_choice([_drop_item(Pickup.WEAPON, x, z, Weapons.SPREAD), _drop_item(Pickup.WEAPON, x, z, Weapons.LASER)])


## 상자 자리에서 터져 나온 선택지들이 왼쪽과 오른쪽으로 무작위 각도로 흩어진다. 어느 것이 어느 쪽인지도 무작위다.
## 벽에 닿으면 튕기고, 하나를 먹으면 나머지는 사라진다.
func _scatter_choice(items: Array[Pickup]) -> void:
	_pickup_group += 1
	var side := 1.0 if _rng.randf() < 0.5 else -1.0
	for item in items:
		var a := side * _rng.randf_range(tuning.weapon_choice_spread / 4.0, tuning.weapon_choice_spread)
		item.vx = tuning.item_fall_speed * tan(deg_to_rad(a))
		item.position.z -= _rng.randf_range(0.0, 1.2)
		item.group = _pickup_group
		side = -side


func _clear_pickups() -> void:
	for item in _pickups:
		item.queue_free()
	_pickups.clear()


func _update_pickups(delta: float) -> void:
	var half := tuning.field_width * 0.5 - 0.5
	var px := player.position.x
	var taken_group := 0
	for i in range(_pickups.size() - 1, -1, -1):
		var item := _pickups[i]
		item.update(delta)
		item.position.z += tuning.item_fall_speed * delta
		item.position.x += item.vx * delta
		if absf(item.position.x) > half:
			item.position.x = clampf(item.position.x, -half, half)
			item.vx = -item.vx
		if absf(item.position.x - px) < tuning.item_pickup_radius \
				and absf(item.position.z - tuning.player_z) < tuning.item_pickup_radius:
			_collect(item)
			taken_group = item.group
			_pickups.remove_at(i)
			item.queue_free()
		elif item.position.z > tuning.defense_z + 1.0:
			_pickups.remove_at(i)
			item.queue_free()
	# 고르지 않은 나머지 선택지는 사라진다
	if taken_group != 0:
		for i in range(_pickups.size() - 1, -1, -1):
			if _pickups[i].group == taken_group:
				_pickups[i].queue_free()
				_pickups.remove_at(i)


## 아이템 효과. 같은 색 무기는 레벨 +1, P는 칸을 채우면 레벨 +1, 다른 색 무기는 레벨을 유지한 채 계열만 바꾼다.
func _collect(item: Pickup) -> void:
	_items_taken += 1
	_sfx.play("pickup")
	var text := ""
	match item.kind:
		Pickup.WEAPON:
			if item.weapon == weapon:
				text = _level_up()
			else:
				weapon = item.weapon
				text = "%s Lv%d" % [Weapons.NAMES[weapon], weapon_level]
		Pickup.POWER:
			text = _add_power()
		Pickup.WATER:
			hp = mini(hp + tuning.water_heal, tuning.base_hp)
			_sfx.play("heal")
			text = "KCAL -%d" % tuning.water_heal
		Pickup.KNIFE:
			if knife_level >= Weapons.KNIFE_MAX:
				text = _start_rush()
			else:
				knife_level += 1
				_sfx.play("levelup")
				_apply_knife_level()
				text = "KNIFE Lv%d" % knife_level
		Pickup.HOMING:
			if homing_level >= Weapons.HOMING_MAX:
				text = _start_rush()
			else:
				homing_level += 1
				_sfx.play("levelup")
				text = "HOMING Lv%d" % homing_level
		Pickup.BOMB:
			bombs = mini(bombs + 1, tuning.bomb_max)
			text = "BOMB %d/%d" % [bombs, tuning.bomb_max]
	print("[item] ", text)
	_popups.spawn(player.position.x, tuning.player_z - 1.0, text, item.color().lerp(Color.WHITE, 0.2), 1.3)


## P 한 칸을 채운다. 다 차면 레벨 업, 최고 레벨이면 RUSH
func _add_power() -> String:
	power += 1
	var need: int = Weapons.P_NEED[weapon_level - 1]
	if power < need:
		return "P %d/%d" % [power, need]
	power = 0
	return _level_up()


## 잠깐 연사가 빨라진다. 발동 중에 다시 얻으면 시간을 처음으로 되돌린다
func _start_rush() -> String:
	rush_left = tuning.rush_time
	_sfx.play("rush")
	return "RUSH!"


func _level_up() -> String:
	if weapon_level >= Weapons.MAX_LEVEL:
		return _start_rush()
	weapon_level += 1
	_sfx.play("levelup")
	return "%s Lv%d" % [Weapons.NAMES[weapon], weapon_level]


## 측정용 자동 조종. 사람처럼 "급한 것부터" 처리한다:
## 낮게 내려온 아이템 > 방어선에 가장 가까운 적 > 상자
func _smart_target() -> Variant:
	# 곧 닿을 부스러기는 사람처럼 옆으로 피한다
	if tuning.crumb_damage > 0 and _crumb_grace <= 0.0:
		for c in _crumbs.count:
			var dz := tuning.player_z - _crumbs.zs[c]
			if dz < 0.0 or dz > 2.0:
				continue
			var hit_x := _crumbs.xs[c] + _crumbs.vxs[c] * dz / _crumbs.vzs[c]
			var dx := player.position.x - hit_x
			if absf(dx) < 0.65:
				return player.position.x + (1.5 if dx >= 0.0 else -1.5)
	# 선택지가 여럿이면 가까운 쪽을 고른다
	var near: Pickup = null
	for item in _pickups:
		if item.position.z > -8.0 and (near == null
				or absf(item.position.x - player.position.x) < absf(near.position.x - player.position.x)):
			near = item
	if near != null:
		return near.position.x
	var best := -1
	var best_z := -INF
	for e in enemies.count:
		var z := enemies.zs[e] + (6.0 if enemies.types[e] == EnemyTypes.HOTDOG else 0.0)
		if z > best_z and enemies.zs[e] < tuning.player_z + 0.5:
			best_z = z
			best = e
	if best >= 0 and best_z > -18.0:
		return enemies.xs[best]
	if not _crates.is_empty():
		return _crates[0].position.x
	return enemies.xs[best] if best >= 0 else null


# --- 폭탄 (기획서 2.4) --------------------------------------------------------

## 충격파가 필드를 훑는 속도 (m/s)
const BOMB_WAVE_SPEED := 60.0


## 폭탄을 하나 써서 필드의 적과 부스러기를 쓸어버린다. 적이 없을 때는 낭비하지 않게 쓰이지 않는다.
func _use_bomb() -> void:
	if bombs <= 0 or _bomb_wave.active or enemies.count == 0 or _is_paused() \
			or (state != State.PLAYING and state != State.WAVE_BREAK):
		return
	bombs -= 1
	_sfx.play("bomb")
	_bomb_hit.clear()
	_bomb_wave.start(tuning.player_z)
	_flash.color.a = 0.55
	_shake = 0.5
	print("[bomb] used, left=%d" % bombs)


func _update_bomb(delta: float) -> void:
	_flash.color.a = maxf(_flash.color.a - delta * 1.8, 0.0)
	var typing := get_viewport().gui_get_focus_owner() is LineEdit
	if (Input.is_action_just_pressed("bomb") and not typing and not _is_pointer_over_debug_ui()) \
			or (_smart_pilot and _bot_wants_bomb()):
		_use_bomb()
	if not _bomb_wave.active:
		return
	_bomb_wave.advance(BOMB_WAVE_SPEED * delta)
	var front := _bomb_wave.front_z
	# 팝콘 통에서 갈라져 나온 알도 새 ID로 다음 프레임에 맞는다
	for e in enemies.count:
		if enemies.zs[e] < front or enemies.hps[e] <= 0.0 or _bomb_hit.has(enemies.ids[e]):
			continue
		_bomb_hit[enemies.ids[e]] = true
		if enemies.damage(e, tuning.bomb_damage):
			_on_kill(enemies.types[e], enemies.xs[e], enemies.zs[e])
	enemies.remove_dead()
	for c in range(_crumbs.count - 1, -1, -1):
		if _crumbs.zs[c] >= front:
			_crumbs.remove_at(c)
	if front < tuning.spawn_z - 3.0:
		_bomb_wave.stop()


## 측정용 자동 조종은 방어선 앞에 적이 몰리면 폭탄을 쓴다
func _bot_wants_bomb() -> bool:
	var near := 0
	var urgent := 0
	for e in enemies.count:
		near += 1 if enemies.zs[e] > -6.0 else 0
		urgent += 1 if enemies.zs[e] > -1.5 else 0
	return near >= 7 or urgent >= 3


# --- 보조 무기: 칼질 오라 ----------------------------------------------------

## 칼질 오라가 플레이어 중심보다 뒤로 닿는 거리 (m)
const KNIFE_BACK_MARGIN := 0.3


func _knife_radius() -> float:
	return Weapons.KNIFE_RADIUS[knife_level - 1] * tuning.knife_radius_mult if knife_level > 0 else 0.0


func _apply_knife_level() -> void:
	if _knife_aura != null:
		_knife_aura.set_level(knife_level, _knife_radius())


## 주기적으로 플레이어 앞쪽 반원(반경 안, 플레이어보다 위쪽) 안의 모든 음식을 베고, 살아남은 적은 밀어낸다.
## 음식은 앞에서만 오므로 뒤쪽은 베지 않는다. 옆으로 스치는 적은 잡도록 몸 반지름만큼은 여유를 둔다.
func _update_knife(delta: float) -> void:
	if knife_level <= 0:
		return
	var r := _knife_radius()
	_cut_crumbs(r)
	_knife_timer -= delta
	if _knife_timer > 0.0:
		return
	_knife_timer += Weapons.KNIFE_INTERVAL[knife_level - 1] * tuning.knife_interval_mult
	_knife_aura.set_level(knife_level, r)
	_knife_aura.pulse()
	var dmg: float = Weapons.KNIFE_DAMAGE[knife_level - 1] * tuning.knife_damage_mult
	var px := player.position.x
	var pz := tuning.player_z
	var r2 := r * r
	var hit := 0
	for e in enemies.count:
		var dx := enemies.xs[e] - px
		var dz := enemies.zs[e] - pz
		if dz > KNIFE_BACK_MARGIN or dx * dx + dz * dz > r2 or enemies.hps[e] <= 0.0:
			continue
		hit += 1
		_shed_crumbs(e, dmg)
		if enemies.damage(e, dmg):
			_on_kill(enemies.types[e], enemies.xs[e], enemies.zs[e])
		else:
			# 살아남은 적은 밀려나 다시 쏠 시간을 번다
			enemies.pushes[e] = tuning.knife_knockback
	enemies.remove_dead()
	# 실제로 벤 순간이 손에 잡히게 헛스윙과 소리, 흔들림을 다르게 한다
	_sfx.play("knife_hit" if hit > 0 else "knife")
	if hit > 0:
		_shake = maxf(_shake, 0.08)


## 칼 범위에 들어온 부스러기는 베는 간격을 기다리지 않고 바로 없앤다. 간격 사이에 빠져나와 맞지 않게 하기 위해서다.
func _cut_crumbs(r: float) -> void:
	var r2 := (r + CrumbPool.RADIUS) * (r + CrumbPool.RADIUS)
	var cut := false
	for c in range(_crumbs.count - 1, -1, -1):
		var dx := _crumbs.xs[c] - player.position.x
		var dz := _crumbs.zs[c] - tuning.player_z
		if dz <= KNIFE_BACK_MARGIN and dx * dx + dz * dz <= r2:
			_crumbs.remove_at(c)
			cut = true
	if cut:
		_knife_aura.pulse()
		_sfx.play("knife_hit")


## 자동 조종: 상자를 먼저, 없으면 가장 아래(급한) 아이템을 쫓는다
## (--smart-pilot이면 _smart_target)
func _autopilot_target() -> Variant:
	if _smart_pilot:
		return _smart_target()
	if not _crates.is_empty():
		return _crates[0].position.x
	var best: Pickup = null
	for item in _pickups:
		if best == null or item.position.z > best.position.z:
			best = item
	return best.position.x if best != null else null


# --- HUD ---------------------------------------------------------------------

func _build_hud() -> void:
	_gauge = KcalGauge.new()
	_gauge.name = "KcalGauge"
	$HUD.add_child(_gauge)
	$HUD.move_child(_gauge, 0)
	# 배너 아래 작은 글씨 (스테이지 설명, 클리어 기록 등)
	_banner_sub = Label.new()
	_banner_sub.name = "BannerSub"
	_banner_sub.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_banner_sub.offset_top = 260.0
	_banner_sub.offset_left = 30.0
	_banner_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_sub.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_banner_sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_banner_sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner_sub.add_theme_constant_override("outline_size", 8)
	_banner_sub.add_theme_color_override("font_outline_color", Color.BLACK)
	_banner_sub.add_theme_color_override("font_color", Color(1.0, 0.92, 0.6))
	$HUD.add_child(_banner_sub)
	# 폭탄이 터질 때의 번쩍임
	_flash = ColorRect.new()
	_flash.color = Color(1.0, 1.0, 1.0, 0.0)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	$HUD.add_child(_flash)
	# 폭탄 버튼. 디버그 패널이 화면 오른쪽을 덮으므로 왼쪽 아래에 둔다
	_bomb_button = Button.new()
	_bomb_button.focus_mode = Control.FOCUS_NONE
	_bomb_button.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	_bomb_button.add_theme_font_size_override("font_size", 26)
	_bomb_button.add_theme_color_override("font_color", Pickup.BOMB_COLOR)
	_bomb_button.anchor_top = 1.0
	_bomb_button.anchor_bottom = 1.0
	_bomb_button.offset_left = 12.0
	_bomb_button.offset_right = 152.0
	_bomb_button.offset_top = -100.0
	_bomb_button.offset_bottom = -12.0
	_bomb_button.pressed.connect(_use_bomb)
	$HUD.add_child(_bomb_button)
	# 일시정지 버튼. 오른쪽 위 TUNE 버튼 왼쪽에 두고, 튜닝 패널이 열리면 패널의 Pause를 쓰므로 숨긴다
	_pause_button = Button.new()
	_pause_button.name = "PauseButton"
	_pause_button.text = "II"
	_pause_button.focus_mode = Control.FOCUS_NONE
	_pause_button.add_theme_font_size_override("font_size", 24)
	_pause_button.anchor_left = 1.0
	_pause_button.anchor_right = 1.0
	_pause_button.offset_left = -188.0
	_pause_button.offset_right = -104.0
	_pause_button.offset_top = 12.0
	_pause_button.offset_bottom = 56.0
	_pause_button.pressed.connect(_toggle_user_pause)
	$HUD.add_child(_pause_button)


# --- 디버그 튜닝 패널 ---------------------------------------------------------

func _build_debug_panel() -> void:
	_debug_panel = DebugPanel.new()
	$HUD.add_child(_debug_panel)
	_debug_panel.setup(tuning)
	_debug_panel.add_toggle("Pause", func(on: bool) -> void: _debug_paused = on)
	_debug_panel.add_button("Restart", _retry_stage)
	_debug_panel.add_button("Prev stage", _debug_prev_stage)
	_debug_panel.add_button("Next stage", func() -> void: _begin_stage(stage_index + 1))
	_debug_panel.add_button("Crate", func() -> void: _spawn_crate(_crate_id % SupplyCrate.COUNT, player.position.x, -14.0))
	_debug_panel.add_button("Weapon item", func() -> void: _drop_weapon_choice(player.position.x, -10.0))
	_debug_panel.add_button("P item", func() -> void: _drop_item(Pickup.POWER, player.position.x, -10.0))
	_debug_panel.add_button("Sub item", func() -> void: _drop_item(Pickup.HOMING if knife_level > homing_level else Pickup.KNIFE, player.position.x, -10.0))
	_debug_panel.add_button("Bomb", func() -> void: _drop_item(Pickup.BOMB, player.position.x, -10.0))
	_debug_panel.add_button("+100", func() -> void: _spawn_burst(100))
	_debug_panel.add_toggle("God", func(on: bool) -> void: _god = on, _god)
	_debug_panel.visible = _debug_open_at_start
	_debug_panel.set_group_open(_debug_group_at_start, true)

	# 터치/마우스용 열기 버튼 (화면 오른쪽 위)
	_tune_button = Button.new()
	_tune_button.text = "TUNE"
	_tune_button.focus_mode = Control.FOCUS_NONE
	_tune_button.add_theme_font_size_override("font_size", 20)
	_tune_button.anchor_left = 1.0
	_tune_button.anchor_right = 1.0
	_tune_button.offset_left = -96.0
	_tune_button.offset_right = -12.0
	_tune_button.offset_top = 12.0
	_tune_button.offset_bottom = 56.0
	_tune_button.pressed.connect(_toggle_debug_panel)
	$HUD.add_child(_tune_button)
	_tune_button.visible = not _debug_panel.visible
	_pause_button.visible = not _debug_panel.visible
	_apply_hud_layout()


## 이전 스테이지로 옮긴다. 스테이지를 시작하면 무기는 항상 처음으로 돌아간다
func _debug_prev_stage() -> void:
	_begin_stage(stage_index - 1)


func _toggle_debug_panel() -> void:
	_debug_panel.visible = not _debug_panel.visible
	_tune_button.visible = not _debug_panel.visible
	_pause_button.visible = not _debug_panel.visible
	_apply_hud_layout()
	if not _debug_panel.visible:
		var focus := get_viewport().gui_get_focus_owner()
		if focus != null:
			focus.release_focus()


## 패널이 열려 있으면 HUD를 패널 왼쪽 남은 영역에 맞춘다
func _apply_hud_layout() -> void:
	var open := _debug_panel.visible
	var free_right := -DebugPanel.PANEL_WIDTH if open else 0.0
	var screen_w := get_viewport().get_visible_rect().size.x
	# 칼로리 게이지는 맨 위 한 줄. 닫혀 있을 때는 오른쪽 일시정지 버튼과 TUNE 버튼 자리를 비운다
	_gauge.position = Vector2(20.0, 16.0)
	_gauge.size = Vector2((screen_w - DebugPanel.PANEL_WIDTH - 32.0) if open else screen_w - 220.0, 44.0)
	stats_label.offset_top = 70.0
	stats_label.offset_right = (screen_w - DebugPanel.PANEL_WIDTH - 12.0) if open else screen_w - 20.0
	stats_label.offset_bottom = 290.0 if open else 220.0
	stats_label.add_theme_font_size_override("font_size", 22 if open else 26)
	# 가운데 안내 문구(GAME OVER 등)도 패널에 가리지 않게 남은 영역 가운데로 옮긴다
	center_label.offset_right = free_right
	center_label.add_theme_font_size_override("font_size", 40 if open else 56)
	_banner_sub.offset_right = free_right
	_banner_sub.add_theme_font_size_override("font_size", 22 if open else 28)


## 포인터가 버튼이나 패널 위에 있으면 그쪽으로 이동하지 않는다
func _is_pointer_over_debug_ui() -> bool:
	var mouse := get_viewport().get_mouse_position()
	if _bomb_button.get_global_rect().has_point(mouse):
		return true
	if _pause_button.visible and _pause_button.get_global_rect().has_point(mouse):
		return true
	if _debug_panel.visible and _debug_panel.get_global_rect().has_point(mouse):
		return true
	return _tune_button.visible and _tune_button.get_global_rect().has_point(mouse)


func _input(event: InputEvent) -> void:
	# 한 손가락으로 움직이는 동안 다른 손가락으로 누른 폭탄 버튼 (첫 손가락은 마우스로 바뀌어 버튼이 직접 받는다)
	var touch := event as InputEventScreenTouch
	if touch != null and touch.pressed and touch.index > 0 and _bomb_button.get_global_rect().has_point(touch.position):
		_use_bomb()
	var key := event as InputEventKey
	if key != null and key.pressed and not key.echo \
			and (key.physical_keycode == KEY_F1 or key.physical_keycode == KEY_QUOTELEFT):
		_toggle_debug_panel()
		get_viewport().set_input_as_handled()
	elif key != null and key.pressed and not key.echo \
			and (key.physical_keycode == KEY_P or key.physical_keycode == KEY_ESCAPE) \
			and not get_viewport().gui_get_focus_owner() is LineEdit:
		_toggle_user_pause()
		get_viewport().set_input_as_handled()
	elif key != null and key.pressed and not key.echo and key.physical_keycode == KEY_M \
			and not get_viewport().gui_get_focus_owner() is LineEdit:
		_sfx.muted = not _sfx.muted
		_popups.spawn(player.position.x, tuning.player_z - 1.5, "SOUND OFF" if _sfx.muted else "SOUND ON", Color.WHITE, 1.0)


# --- 충돌 --------------------------------------------------------------------

func _cell_of(x: float) -> int:
	return clampi(int(floor((x + tuning.field_width * 0.5) / GRID_CELL)) + 1, 0, _grid_cols - 1)


func _build_grid() -> void:
	for cell in _grid:
		cell.clear()
	var exs := enemies.xs
	for e in enemies.count:
		_grid[_cell_of(exs[e])].append(e)


## 탄환마다 이번 프레임 이동 선분과 겹치는 적 중 가장 앞(플레이어 쪽)의 적을 맞힌다.
func _resolve_bullet_hits() -> void:
	_build_grid()
	var exs := enemies.xs
	var ezs := enemies.zs
	var ehps := enemies.hps
	var etypes := enemies.types
	var eids := enemies.ids
	var b := 0
	while b < bullets.count:
		var br := bullets.radii[b]
		var reach := br + EnemyTypes.MAX_RADIUS
		var bx := bullets.xs[b]
		var z_new := bullets.zs[b]
		var z_old := bullets.prev_zs[b]
		var skip_id := bullets.last_hit[b]
		var best := -1
		var best_z := -INF
		for c in range(_cell_of(bx - reach), _cell_of(bx + reach) + 1):
			for e: int in _grid[c]:
				if ehps[e] <= 0.0 or eids[e] == skip_id:
					continue
				var er: float = EnemyTypes.RADIUS[etypes[e]]
				if absf(exs[e] - bx) > br + er:
					continue
				var ez := ezs[e]
				if ez < z_new - er or ez > z_old + er:
					continue
				if ez > best_z:
					best_z = ez
					best = e
		# 건강 몬스터도 같은 방식으로 판정하고, 적보다 앞에 있으면 먼저 맞힌다
		var hit_crate: SupplyCrate = null
		for crate in _crates:
			if crate.id == skip_id or absf(crate.position.x - bx) > br + crate.half_width:
				continue
			var cz := crate.position.z
			if cz < z_new - crate.half_depth or cz > z_old + crate.half_depth:
				continue
			if cz > best_z:
				best_z = cz
				hit_crate = crate
		var target_id := 0
		if hit_crate != null:
			target_id = hit_crate.id
			if hit_crate.hit(bullets.damages[b]):
				_open_crate(hit_crate)
			else:
				_sfx.play("crate_hit")
		elif best >= 0:
			target_id = eids[best]
			_shed_crumbs(best, bullets.damages[b])
			if enemies.damage(best, bullets.damages[b]):
				_on_kill(etypes[best], exs[best], ezs[best])
			# damage()가 enemies.hps를 바꾸므로 지역 사본을 갱신한다.
			ehps = enemies.hps
		else:
			b += 1
			continue
		if bullets.pierce[b] > 0:
			bullets.consume_pierce(b, target_id)
			b += 1
		else:
			bullets.remove_at(b)
	enemies.remove_dead()


func _on_kill(t: int, x: float, z: float) -> void:
	kills += 1
	var kcal: int = EnemyTypes.KCAL[t]
	kcal_blocked += kcal
	var col: Color = EnemyTypes.COLOR[t]
	_popups.spawn(x, z, str(kcal), col.lerp(Color.WHITE, 0.35), 1.6 if t == EnemyTypes.PIZZA else 1.0)
	# 터지는 적은 폭발음이 대신한다
	if not EnemyTypes.EXPLODES[t]:
		_sfx.play("crunch" if EnemyTypes.HP[t] >= 2.0 else "pop")
	if EnemyTypes.EXPLODES[t] and tuning.blast_radius > 0.0:
		_blasts.append(Vector3(x, z, BLAST_DELAY))
	elif t == EnemyTypes.HOTDOG and _rng.randf() < tuning.power_drop_chance:
		_drop_item(Pickup.POWER, x, z)


## 처치된 뒤 터지기까지의 시간(초). 이어지는 폭발이 하나씩 보이게 한다
const BLAST_DELAY := 0.08


## 처치된 피자가 터지며 주위의 적에게 피해를 준다. 폭발로 죽은 피자도 이어서 터진다.
## 적만 맞는다. 플레이어와 건강 몬스터는 피해를 입지 않고, 폭발에 맞은 피자는 부스러기를 떨어뜨리지 않는다.
func _update_blasts(delta: float) -> void:
	for i in range(_blasts.size() - 1, -1, -1):
		var blast := _blasts[i]
		blast.z -= delta
		if blast.z > 0.0:
			_blasts[i] = blast
			continue
		_blasts.remove_at(i)
		_explode(blast.x, blast.y)


func _explode(x: float, z: float) -> void:
	_sfx.play("blast")
	var fx := BlastEffect.new()
	fx.radius = tuning.blast_radius
	fx.position = Vector3(x, 0.3, z)
	add_child(fx)
	_shake = maxf(_shake, 0.18)
	var hit := 0
	for e in enemies.count:
		if enemies.hps[e] <= 0.0:
			continue
		var reach: float = tuning.blast_radius + EnemyTypes.RADIUS[enemies.types[e]]
		var dx := enemies.xs[e] - x
		var dz := enemies.zs[e] - z
		if dx * dx + dz * dz > reach * reach:
			continue
		hit += 1
		if enemies.damage(e, tuning.blast_damage):
			_on_kill(enemies.types[e], enemies.xs[e], enemies.zs[e])
	enemies.remove_dead()
	if _log_stats:
		print("[blast] hit=%d" % hit)


## 피해를 주기 직전에 부른다. 이번 피해로 HP가 기준 아래로 떨어지는 피자만 부스러기를 2~3개 뿌린다.
## 기준을 지나는 순간은 한 번뿐이라 피자마다 한 번만 뿌린다. 그 피해로 죽으면 폭발만 하고 뿌리지 않는다.
func _shed_crumbs(e: int, amount: float) -> void:
	var most: int = EnemyTypes.CRUMBS[enemies.types[e]]
	if most == 0:
		return
	var limit := enemies.max_hps[e] * tuning.crumb_hp_ratio
	var left := enemies.hps[e] - amount
	if enemies.hps[e] <= limit or left > limit or left <= 0.0:
		return
	var x := enemies.xs[e]
	var z := enemies.zs[e]
	for i in _rng.randi_range(most - 1, most):
		var vx := _rng.randf_range(-tuning.crumb_spread, tuning.crumb_spread)
		var vz := tuning.crumb_speed * _rng.randf_range(0.8, 1.2)
		_crumbs.spawn(x + _rng.randf_range(-0.4, 0.4), z + 0.3, vx, vz)


func _update_crumbs(delta: float) -> void:
	_crumb_grace = maxf(_crumb_grace - delta, 0.0)
	var eaten := _crumbs.advance(delta, player.position.x, tuning.player_z, tuning.contact_radius,
			tuning.field_width * 0.5, tuning.defense_z)
	if eaten == 0 or _crumb_grace > 0.0 or tuning.crumb_damage <= 0:
		return
	_crumb_grace = tuning.crumb_grace
	if _log_stats:
		print("[eat] crumb")
	# 방어선을 뚫린 것보다 가벼운 피해이므로 화면은 살짝만 흔든다
	var shake := maxf(_shake, 0.1)
	_crumb_kcal += tuning.crumb_damage
	var whole := int(_crumb_kcal + 0.001)
	if whole > 0:
		_crumb_kcal -= whole
		_damage_line(whole, player.position.x, tuning.player_z - 0.8)
	else:
		_sfx.play("crumb")
		_popups.spawn(player.position.x, tuning.player_z - 0.8, "+%.2f" % tuning.crumb_damage, Color(1.0, 0.6, 0.35), 0.9)
	_shake = shake


## 방어선 통과(기획서 2.2)와 튕기는 적(도넛)의 플레이어 접촉(2.3)
func _resolve_enemy_reach() -> void:
	var px := player.position.x
	var e := enemies.count - 1
	while e >= 0:
		var t := enemies.types[e]
		var r: float = EnemyTypes.RADIUS[t]
		var z := enemies.zs[e]
		if EnemyTypes.BOUNCES[t] \
				and absf(enemies.xs[e] - px) < tuning.contact_radius + r \
				and absf(z - tuning.player_z) < r + 0.35:
			if _log_stats:
				print("[eat] contact ", EnemyTypes.NAMES[t])
			_damage_line(tuning.contact_damage, enemies.xs[e], z)
			_stun_timer = tuning.contact_stun
			_sfx.play("stun")
			enemies.remove_at(e)
		elif z >= tuning.defense_z:
			if _log_stats:
				print("[eat] ", EnemyTypes.NAMES[t])
			_damage_line(EnemyTypes.LINE_DAMAGE[t], enemies.xs[e], tuning.defense_z - 0.5)
			enemies.remove_at(e)
		e -= 1


# --- 표시 --------------------------------------------------------------------

func _update_shake(delta: float) -> void:
	_shake = maxf(_shake - delta, 0.0)
	var amp := _shake * 0.5
	camera.h_offset = _rng.randf_range(-amp, amp)
	camera.v_offset = _rng.randf_range(-amp, amp)


func _update_hud() -> void:
	# 칼로리 게이지는 먹은 양(base_hp - hp)이 차오르는 형태로 보여 준다
	_gauge.set_value(tuning.base_hp - hp, tuning.base_hp)
	var weapon_text := "%s Lv%d  P %d/%d" % [Weapons.NAMES[weapon], weapon_level, power, Weapons.P_NEED[weapon_level - 1]]
	if rush_left > 0.0:
		weapon_text = "%s Lv%d  RUSH %.0fs" % [Weapons.NAMES[weapon], weapon_level, ceilf(rush_left)]
	var values := [
		stage_index + 1, StageTable.COUNT,
		clampi(wave_index + 1, 1, _wave_count()), _wave_count(),
		kills, _fmt_int(kcal_blocked),
		weapon_text, knife_level, homing_level,
		enemies.count, bullets.count, Engine.get_frames_per_second(),
	]
	if _debug_panel != null and _debug_panel.visible:
		# 패널이 화면 오른쪽을 덮으므로 남은 왼쪽 폭에 맞게 줄을 나눈다
		stats_label.text = "Stage %d/%d\nWave %d/%d\nKills %d\nBlocked %s kcal\n%s\nKnife %d  Homing %d\nEnemies %d\nBullets %d  FPS %d" % values
	else:
		stats_label.text = "Stage %d / %d   Wave %d / %d\nKills %d   Blocked %s kcal\n%s   Knife Lv%d   Homing Lv%d\nEnemies %d  Bullets %d  FPS %d" % values
	_bomb_button.text = "BOMB x%d\n(Space)" % bombs
	_bomb_button.disabled = bombs <= 0
	var sub := ""
	match state:
		State.GAME_OVER:
			center_label.text = "TOO FULL!"
			sub = "Stage %d  -  Wave %d / %d\n\nR / Click to retry" % [stage_index + 1, wave_index + 1, _wave_count()]
		State.VICTORY:
			center_label.text = "GOAL WEIGHT!"
			sub = "All %d stages clear\n\nR / Click to play again" % StageTable.COUNT
		State.STAGE_CLEAR:
			center_label.text = "STAGE %d CLEAR!" % (stage_index + 1)
			sub = "Blocked %s kcal\nKcal %d / %d" % [_fmt_int(kcal_blocked), tuning.base_hp - hp, tuning.base_hp]
		State.WAVE_BREAK:
			if wave_index < 0:
				center_label.text = "STAGE %d\n%s" % [stage_index + 1, _stage.title]
				sub = "%s\n%d waves" % [_stage.note, _wave_count()]
				if _stage.boss:
					sub += "  -  Boss: coming soon"
				var rule_text: String = _rule("text", "")
				if rule_text != "":
					sub += "\n" + rule_text
			else:
				center_label.text = "WAVE %d / %d" % [wave_index + 2, _wave_count()]
				var next_speed := _wave_speed_mult(wave_index + 1)
				if next_speed > _wave_speed_mult(wave_index) + 0.01:
					sub = "SPEED UP!  x%.1f" % next_speed
				if _is_tsunami(wave_index + 1):
					sub = "FOOD TSUNAMI!\n" + sub
		_:
			if _debug_paused:
				center_label.text = "PAUSED"
			else:
				center_label.text = "NOM NOM!" if _stun_timer > 0.0 else ""
	# 웨이브 사이나 클리어 배너 중에 멈춰도 멈춘 것이 보이게 배너를 덮어쓴다
	if _user_paused and state != State.GAME_OVER and state != State.VICTORY:
		center_label.text = "PAUSED"
		sub = "Tap the screen or press P to resume"
	_banner_sub.text = sub


## 12345 -> "12,345"
func _fmt_int(n: int) -> String:
	var digits := str(absi(n))
	var out := ""
	while digits.length() > 3:
		out = "," + digits.substr(digits.length() - 3) + out
		digits = digits.substr(0, digits.length() - 3)
	return ("-" if n < 0 else "") + digits + out


# --- 입력과 개발 도구 --------------------------------------------------------

func _register_input() -> void:
	_add_key_action("move_left", [KEY_A, KEY_LEFT])
	_add_key_action("move_right", [KEY_D, KEY_RIGHT])
	# Space는 폭탄이라, 위급할 때 누르다 게임 오버 화면을 바로 넘기지 않게 재시작에서는 뺐다
	_add_key_action("restart", [KEY_R, KEY_ENTER])
	_add_key_action("bomb", [KEY_SPACE])
	if InputMap.action_get_events("bomb").size() < 2:
		var right := InputEventMouseButton.new()
		right.button_index = MOUSE_BUTTON_RIGHT
		InputMap.action_add_event("bomb", right)


func _add_key_action(action: StringName, keys: Array) -> void:
	if InputMap.has_action(action):
		return
	InputMap.add_action(action)
	for key: int in keys:
		var ev := InputEventKey.new()
		ev.physical_keycode = key as Key
		InputMap.action_add_event(action, ev)


func _parse_dev_args() -> void:
	for arg in OS.get_cmdline_user_args():
		var value := arg.substr(arg.find("=") + 1) if arg.contains("=") else ""
		if arg.begins_with("--stage="):
			_stage_arg = value.to_int()
		elif arg.begins_with("--wave-mult="):
			tuning.wave_size_mult = value.to_float()
		elif arg == "--autopilot":
			player.autopilot = true
		elif arg == "--one-stage":
			_one_stage = true
		elif arg == "--smart-pilot":
			player.autopilot = true
			_smart_pilot = true
		elif arg == "--god":
			_god = true
		elif arg == "--crate-now":
			_crate_now = true
		elif arg.begins_with("--weapon="):
			_weapon_arg = value.to_int()
		elif arg.begins_with("--level="):
			_level_arg = value.to_int()
		elif arg.begins_with("--knife="):
			_knife_arg = value.to_int()
		elif arg.begins_with("--homing="):
			_homing_arg = value.to_int()
		elif arg.begins_with("--bomb-at="):
			_bomb_at = value.to_float()
		elif arg == "--choice-now":
			_choice_now = true
		elif arg == "--debug-panel":
			_debug_open_at_start = true
		elif arg.begins_with("--debug-group="):
			_debug_open_at_start = true
			_debug_group_at_start = value
		elif arg == "--log-stats":
			_log_stats = true
		elif arg.begins_with("--stress="):
			_stress = value.to_int()
		elif arg.begins_with("--quit-after="):
			_quit_after = value.to_float()
		elif arg.begins_with("--screenshot="):
			_screenshot_path = value


func _update_dev(delta: float) -> void:
	if _bomb_at > 0.0 and _elapsed >= _bomb_at:
		_bomb_at = -1.0
		_use_bomb()
	if _log_stats:
		_stats_timer += delta
		if _stats_timer >= 1.0:
			_stats_timer -= 1.0
			print("[stats] t=%.1f fps=%d enemies=%d bullets=%d popups=%d hp=%d eaten=%d kills=%d stage=%d wave=%d state=%s" % [
				_elapsed, Engine.get_frames_per_second(), enemies.count, bullets.count, _popups.active,
				hp, eaten_total, kills, stage_index + 1, wave_index + 1, State.keys()[state],
			])
	if _quit_after > 0.0 and _elapsed >= _quit_after:
		_quit_after = -1.0
		if _screenshot_path != "":
			var img := get_viewport().get_texture().get_image()
			if img != null:
				img.save_png(_screenshot_path)
				print("[dev] screenshot saved: ", _screenshot_path)
		get_tree().quit()
