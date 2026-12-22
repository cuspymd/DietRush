extends SceneTree
## 스테이지 진행, 칼로리 게이지, 처치 숫자, 탄환 궤적 자동 테스트.
## 실행: Godot --headless --path . -s res://tests/stage_test.gd

var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(cond: bool, what: String) -> void:
	if cond:
		print("  ok   ", what)
	else:
		_failures += 1
		print("  FAIL ", what)


## 현재 웨이브를 끝낸 것으로 만들고 한 프레임 진행
func _finish_wave(main: Node) -> void:
	main.to_spawn = 0
	main.enemies.clear()
	await process_frame


func _run() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	var tuning: GameTuning = main.tuning

	print("[stage table]")
	_check(StageTable.STAGES.size() == StageTable.COUNT and StageTable.COUNT == 10, "10 stages")
	var ok_growth := true
	var prev_total := 0
	var prev_speed := 0.0
	for i in StageTable.COUNT:
		var st: Dictionary = StageTable.get_stage(i)
		var total := 0
		for w: int in st.waves:
			total += w
		if float(st.speed) < prev_speed:
			ok_growth = false
		prev_total = total
		prev_speed = st.speed
		print("       stage %d: %d enemies, %d waves, speed x%.2f" % [i + 1, total, (st.waves as Array).size(), st.speed])
	_check(ok_growth, "speed never drops stage by stage")
	var first_total := 0
	for w: int in StageTable.get_stage(0).waves:
		first_total += w
	_check(prev_total > first_total, "stage 10 has more enemies than stage 1")
	_check((StageTable.get_stage(0).mix as Dictionary).keys() == ["jelly"], "stage 1 mixes jelly only")
	var names_ok := true
	var all_differ := true
	var prev_patterns: Array = []
	for i in StageTable.COUNT:
		var pats: Array = (StageTable.get_stage(i).patterns as Dictionary).keys()
		pats.sort()
		for pn: String in pats:
			if not StageTable.PATTERNS.has(pn):
				names_ok = false
		for kn: String in StageTable.get_stage(i).mix:
			if not EnemyTypes.BY_NAME.has(kn):
				names_ok = false
		for ts in [false, true]:
			for kn: String in StageTable.horde_group(StageTable.get_stage(i), ts):
				if not EnemyTypes.BY_NAME.has(kn):
					names_ok = false
		if pats == prev_patterns:
			all_differ = false
		prev_patterns = pats
	_check(names_ok, "stage tables only use known patterns and enemy names")
	_check(all_differ, "each stage uses a different pattern set than the one before")

	print("[stage flow]")
	_check(main.stage_index == 0 and main.state == main.State.WAVE_BREAK and main.wave_index == -1, "game starts on the stage 1 banner")
	main._update_hud()
	_check((main.center_label as Label).text.contains("STAGE 1"), "banner shows STAGE 1")
	main._break_timer = 0.0
	await process_frame
	_check(main.state == main.State.PLAYING and main.wave_index == 0, "banner leads into wave 1")
	_check(main.to_spawn > 0 and main.to_spawn <= 60, "wave 1 size comes from the stage table")
	var waves: int = main._wave_count()
	for w in waves:
		await _finish_wave(main)
		if main.state == main.State.WAVE_BREAK:
			main._break_timer = 0.0
			await process_frame
	_check(main.state == main.State.STAGE_CLEAR, "last wave cleared -> STAGE_CLEAR")
	main._update_hud()
	_check((main.center_label as Label).text.contains("CLEAR"), "clear banner is shown")
	main.weapon = Weapons.LASER
	main.weapon_level = 3
	main.hp = 3
	main._break_timer = 0.0
	await process_frame
	_check(main.stage_index == 1 and main.wave_index == -1, "stage 2 starts after the clear banner")
	_check(main.hp == tuning.base_hp, "kcal gauge resets per stage")
	_check(main.weapon == Weapons.SPREAD and main.weapon_level == 1 and main.knife_level == 0, "weapons reset at every stage start")

	print("[game over -> retry]")
	main._break_timer = 0.0
	await process_frame
	main.weapon = Weapons.LASER
	main.weapon_level = 5
	main._damage_line(999, 0.0, 0.0)
	_check(main.state == main.State.GAME_OVER, "full gauge -> GAME_OVER")
	main._restart_after_end()
	_check(main.stage_index == 1 and main.hp == tuning.base_hp, "retry restarts the same stage")
	_check(main.weapon == Weapons.SPREAD and main.weapon_level == 1, "retry starts from SPREAD Lv1")

	print("[victory]")
	main._begin_stage(StageTable.COUNT - 1)
	main._break_timer = 0.0
	await process_frame
	for w in main._wave_count():
		await _finish_wave(main)
		if main.state == main.State.WAVE_BREAK:
			main._break_timer = 0.0
			await process_frame
	_check(main.state == main.State.VICTORY, "clearing stage 10 -> VICTORY")
	tuning.start_stage = 3
	main._restart_after_end()
	_check(main.stage_index == 2, "new game after victory starts at start_stage")
	_check(main.weapon == Weapons.SPREAD and main.weapon_level == 1, "new game starts with SPREAD Lv1")
	tuning.start_stage = 1

	print("[stage parameters]")
	main._begin_stage(9)
	_check(is_equal_approx(tuning.enemy_speed_mult, 2.0), "default enemy speed is x2.0")
	_check(is_equal_approx(main._speed_mult(), 2.0 * 1.25), "stage 10 speed multiplier stacks on the default")
	tuning.enemy_speed_mult = 2.0
	_check(is_equal_approx(main._speed_mult(), 2.5), "global enemy_speed_mult stacks on stage speed")
	tuning.enemy_speed_mult = 2.0
	main._begin_stage(0)
	var ramp: Array[float] = []
	for i in 5:
		main.wave_index = i
		ramp.append(main._speed_mult())
	_check(is_equal_approx(ramp[0], 2.0) and is_equal_approx(ramp[1], 2.0), "waves 1-2 keep the base speed")
	_check(ramp[2] > ramp[1] and ramp[3] > ramp[2], "speed steps up from wave 3")
	_check(is_equal_approx(ramp[4], tuning.final_speed_mult), "wave 5 reaches x%.1f" % tuning.final_speed_mult)
	main._begin_stage(6)
	main.wave_index = main._wave_count() - 1
	_check(is_equal_approx(main._wave_speed_mult(main.wave_index), tuning.final_speed_mult), "6-wave stages also end at the final speed")
	main._begin_stage(9)
	tuning.wave_size_mult = 0.5
	_check(main._wave_size(0) == 40, "wave_size_mult scales wave size (80 -> 40)")
	tuning.wave_size_mult = 1.0
	tuning.crate_count_add = 2
	main._begin_stage(0)
	_check(main._crate_thresholds.size() == int(StageTable.get_stage(0).crates) + 2, "crate_count_add adds crates (+2)")
	tuning.crate_count_add = 0

	print("[first salad]")
	main._begin_stage(0)
	main.wave_index = 0
	main._begin_wave()
	_check(main._crates.is_empty(), "wave 1 does not open with a salad right away")
	main._update_crates(tuning.first_salad_delay - 0.1)
	_check(main._crates.is_empty(), "it waits a beat")
	main._update_crates(0.2)
	_check(main._crates.size() == 1 and main._crates[0].kind == SupplyCrate.SALAD, "then a salad comes early in wave 1")
	main._spawn_crate_turn()
	_check(main._crates.size() == 2 and main._crates[1].kind != SupplyCrate.SALAD and main._late_crates.size() == 1, "broccoli and carrot still come at their usual turn")
	main._reset_crates()
	main.wave_index = 1
	main._begin_wave()
	_check(main._late_crates.is_empty(), "only the first wave has the extra salad")

	print("[horde]")
	var extra := []
	for w in main._wave_count():
		main.enemies.clear()
		main._horde_debt = 0.0
		main._hotdog_queue = 0
		main.wave_index = w
		for i in 10:
			main._update_horde(10)
		var in_field := true
		var by_type := [0, 0]
		for e in main.enemies.count:
			in_field = in_field and absf(main.enemies.xs[e]) <= tuning.field_width * 0.5
			by_type[1 if main.enemies.types[e] == EnemyTypes.PIZZA else 0] += 1
		_check(in_field, "wave %d: hordes stay on the field" % (w + 1))
		extra.append([by_type[0], by_type[1], main._hotdog_queue])
	_check(extra[0] == [0, 0, 0] and extra[2] == [0, 0, 0], "no horde before wave 4")
	_check(extra[3].min() > 0, "wave 4 hordes mix jelly, pizza and hot dogs %s" % str(extra[3]))
	_check(extra[4][0] > extra[3][0] * 1.8 and extra[4][1] > extra[3][1] and extra[4][2] > extra[3][2], "wave 5 is a tsunami %s" % str(extra[4]))
	main.enemies.clear()
	main._hotdog_queue = 0

	print("[stage hordes]")
	# 스테이지마다 떼와 쓰나미가 그 스테이지의 대표 적으로 채워지고, 덤의 양(웨이브 몫)은 구성과 상관없이 같다
	var themed_ok := true
	var amount_ok := true
	var themes := {2: EnemyTypes.DONUT, 3: EnemyTypes.FRIES, 5: EnemyTypes.POPCORN, 1: EnemyTypes.PIZZA}
	for si in StageTable.COUNT:
		main._begin_stage(si)
		main.wave_index = main._wave_count() - 1
		main.enemies.clear()
		main._horde_debt = 0.0
		main._hotdog_queue = 0
		for i in 10:
			main._update_horde(10)
		var group := StageTable.horde_group(main._stage, true)
		var cost := StageTable.group_quota(group)
		var stage_mult := lerpf(1.0, tuning.horde_last_stage_mult, float(si) / float(StageTable.COUNT - 1))
		var owed := 100.0 * stage_mult * tuning.tsunami_ratio
		var made: int = main._hotdog_queue
		var seen := {}
		for e in main.enemies.count:
			var t: int = main.enemies.types[e]
			made += int(EnemyTypes.QUOTA[t])
			seen[t] = true
		if float(made) > owed or float(made) <= owed - float(cost):
			amount_ok = false
			print("       stage %d tsunami made %d of %.0f (group %d)" % [si + 1, made, owed, cost])
		if themes.has(si) and not seen.has(themes[si]):
			themed_ok = false
			print("       stage %d tsunami lacks its main enemy" % (si + 1))
	_check(themed_ok, "tsunamis carry each stage's main enemy (pizza, donut, fries, popcorn)")
	_check(amount_ok, "tsunami amount follows the wave quota whatever the group")
	main.enemies.clear()
	main._hotdog_queue = 0
	main._begin_stage(0)

	print("[stage rules and themes]")
	var table_ok := true
	for si in StageTable.COUNT:
		var st: Dictionary = StageTable.get_stage(si)
		for rk: String in st.get("rule", {}):
			if not StageTable.RULES.has(rk):
				table_ok = false
		for kn: String in (st.get("rule", {}) as Dictionary).get("type_speed", {}):
			if not EnemyTypes.BY_NAME.has(kn):
				table_ok = false
		for tk: String in st.get("theme", {}):
			if not StageTable.DEFAULT_THEME.has(tk):
				table_ok = false
	_check(table_ok, "stage rules and themes only use known names")
	# 2스테이지: 첫 샐러드는 LASER 하나만, 두 번째부터는 다시 고르기
	main._begin_stage(1)
	main._clear_pickups()
	main._spawn_crate(SupplyCrate.SALAD, 0.0, -20.0)
	main._open_crate(main._crates[-1])
	_check(main._pickups.size() == 1 and main._pickups[0].weapon == Weapons.LASER, "stage 2: the first salad gives LASER only")
	main._clear_pickups()
	main._spawn_crate(SupplyCrate.SALAD, 0.0, -20.0)
	main._open_crate(main._crates[-1])
	_check(main._pickups.size() == 2, "stage 2: later salads are a choice again")
	main._clear_pickups()
	# 3스테이지: 도넛이 1.3배 빠르게 튕긴다
	main._begin_stage(2)
	await process_frame
	_check(is_equal_approx(main.enemies.bounce_speed, tuning.donut_bounce_speed * 1.3), "stage 3: donuts bounce 1.3x faster")
	main._begin_stage(0)
	await process_frame
	_check(is_equal_approx(main.enemies.bounce_speed, tuning.donut_bounce_speed), "stage 1: donuts bounce at the tuned speed")
	# 4스테이지: 보조 무기 차례에 브로콜리가 늘 먼저 나온다
	main._begin_stage(3)
	var broccoli_first := true
	for trial in 12:
		main._reset_crates()
		main._crates_spawned = 0
		main._spawn_crate_turn()
		broccoli_first = broccoli_first and main._crates.size() == 1 and main._crates[0].kind == SupplyCrate.BROCCOLI
	_check(broccoli_first, "stage 4: broccoli (knife) always comes first")
	main._reset_crates()
	# 6스테이지: 팝콘 알만 1.3배 빠르다
	main._begin_stage(5)
	_check(is_equal_approx(main.enemies.type_speed[EnemyTypes.KERNEL], 1.3) and is_equal_approx(main.enemies.type_speed[EnemyTypes.JELLY], 1.0), "stage 6: kernels move 1.3x faster")
	main._begin_stage(0)
	var all_one := true
	for t in EnemyTypes.COUNT:
		all_one = all_one and is_equal_approx(main.enemies.type_speed[t], 1.0)
	_check(all_one, "stage 1: every type keeps its base speed")
	# 9스테이지: 웨이브 사이 휴식이 1.5초
	main._begin_stage(8)
	main._break_timer = 0.0
	await process_frame
	await _finish_wave(main)
	_check(main.state == main.State.WAVE_BREAK and main._break_timer <= 1.5 and main._break_timer > 1.0, "stage 9: waves have a 1.5 s break (%.2f)" % main._break_timer)
	# 10스테이지: 시작하자마자 무기 고르기
	main._begin_stage(9)
	_check(main._pickups.size() == 2 and main._pickups[0].group != 0 and main._pickups[0].group == main._pickups[1].group, "stage 10: a weapon choice falls at the start")
	main._clear_pickups()
	main._update_hud()
	_check(main._banner_sub.text.contains("Rule:"), "the start banner shows the stage rule")
	# 스테이지마다 분위기가 바뀐다 (7스테이지는 어두운 밤)
	main._begin_stage(6)
	var env: Environment = main._world_env.environment
	_check(is_equal_approx(env.ambient_light_energy, 0.45) and is_equal_approx(main._sun.light_energy, 0.45), "stage 7 is a dark night")
	main._begin_stage(0)
	var ground_mat := (main._ground.mesh as PrimitiveMesh).material as StandardMaterial3D
	_check(ground_mat.albedo_color.is_equal_approx(StageTable.DEFAULT_THEME.ground) and is_equal_approx(env.ambient_light_energy, 0.7), "stage 1 keeps the default look")

	print("[hot dog pace]")
	main._begin_stage(0)
	var gaps := []
	for w in main._wave_count():
		main.wave_index = w
		main.to_spawn = main._wave_size(w)
		gaps.append(main._hotdog_interval())
	var every0 := float(main._stage.hotdog_every)
	var shrinking := true
	for w in range(1, gaps.size()):
		shrinking = shrinking and gaps[w] < gaps[w - 1]
	_check(is_equal_approx(gaps[0], every0) and shrinking and is_equal_approx(gaps[-1], every0 * tuning.hotdog_last_wave_mult), "hot dogs come more often wave by wave %s" % str(gaps))
	main.to_spawn = int(main._wave_size(main.wave_index) * 0.4)
	_check(is_equal_approx(main._hotdog_interval(), gaps[-1] * tuning.hotdog_late_mult), "and more often in the second half of a wave")

	print("[pizza crumbs]")
	main._begin_stage(0)
	main.enemies.clear()
	main.bullets.clear()
	main.enemies.spawn(EnemyTypes.PIZZA, 0.0, -5.0)
	main.enemies.spawn(EnemyTypes.JELLY, 3.0, -5.0)
	main.bullets.spawn(BulletPool.FORK, 0.0, -4.0, 0.0, -30.0, 1.0, 0, 0.3)
	main.bullets.spawn(BulletPool.FORK, 3.0, -4.0, 0.0, -30.0, 1.0, 0, 0.3)
	main.bullets.advance(0.1, -40.0)
	main._resolve_bullet_hits()
	_check(main.enemies.count == 1 and main._crumbs.count == 0, "a lightly hit pizza drops no crumbs")
	var shed := []
	for i in 4:
		var before: int = main._crumbs.count
		main.bullets.clear()
		main.bullets.spawn(BulletPool.FORK, 0.0, -4.0, 0.0, -30.0, 1.0, 0, 0.3)
		main.bullets.advance(0.1, -40.0)
		main._resolve_bullet_hits()
		shed.append(main._crumbs.count - before)
	_check(shed[0] == 0 and shed[1] in [2, 3] and shed[2] == 0 and shed[3] == 0, "a pizza drops 2-3 crumbs once, when its HP falls below half %s" % str(shed))
	_check(main.enemies.count == 0, "the pizza still dies after 5 hits")
	main._blasts.clear()
	main._crumbs.clear()
	main.enemies.spawn(EnemyTypes.PIZZA, 0.0, -5.0)
	main._shed_crumbs(0, 99.0)
	_check(main._crumbs.count == 0, "a pizza killed in one blow only explodes")
	main.enemies.clear()
	_check(is_equal_approx(tuning.crumb_damage, 1.0), "a crumb is worth one kcal by default")
	main._crumb_grace = 0.0
	main._crumb_kcal = 0.0
	main.player.position.x = 0.0
	main.hp = 20
	main._crumbs.clear()
	main._crumbs.spawn(0.0, -0.1, 0.0, 5.0)
	main._update_crumbs(1.0 / 60.0)
	_check(main.hp == 19, "one crumb fills one kcal")
	# 소수점 피해도 쌓인다
	tuning.crumb_damage = 0.25
	main._crumbs.clear()
	main.player.position.x = 0.0
	main.hp = 20
	main._crumb_grace = 0.0
	main._crumb_kcal = 0.0
	for i in 3:
		main._crumbs.spawn(0.0, -1.0, 0.0, 5.0)
	for i in 30:
		main._update_crumbs(1.0 / 60.0)
	_check(is_equal_approx(main._crumb_kcal, 0.25) and main.hp == 20, "a clump of crumbs counts once, for 0.25 kcal")
	for n in 3:
		main._crumb_grace = 0.0
		main._crumbs.spawn(0.0, -0.1, 0.0, 5.0)
		main._update_crumbs(1.0 / 60.0)
	_check(main.hp == 19, "four crumbs fill one kcal")
	for i in 60:
		main._update_crumbs(1.0 / 60.0)
	main._crumbs.spawn(3.0, -1.0, 0.0, 5.0)
	for i in 60:
		main._update_crumbs(1.0 / 60.0)
	_check(main.hp == 19 and main._crumbs.count == 0, "dodged crumbs disappear without harm")
	tuning.crumb_damage = 1.0
	_check(main._stun_timer == 0.0, "crumbs do not stop the player from shooting")
	main._crumbs.spawn(3.0, -1.0, 0.0, 5.0)
	main._begin_stage(0)
	_check(main._crumbs.count == 0, "crumbs are cleared with the stage")

	print("[sfx]")
	var sfx: Sfx = main._sfx
	var missing := []
	for key: String in Sfx.SOUNDS:
		if not sfx.has_sound(key):
			missing.append(key)
	_check(missing.is_empty(), "every sound has a WAV (missing: %s)" % str(missing))
	var used := RegEx.create_from_string("_sfx\\.play\\(([^\\n]*)\\)")
	var quoted := RegEx.create_from_string("\"([a-z_]+)\"")
	var names := {}
	for m in used.search_all(FileAccess.get_file_as_string("res://scripts/main.gd")):
		for q in quoted.search_all(m.get_string(1)):
			names[q.get_string(1)] = true
	var unknown := names.keys().filter(func(k: String) -> bool: return not Sfx.SOUNDS.has(k))
	_check(unknown.is_empty() and names.size() == Sfx.SOUNDS.size(), "main.gd plays every sound and no unknown one (%d/%d)" % [names.size(), Sfx.SOUNDS.size()])
	var playing := func() -> int:
		return sfx._voices.filter(func(v: AudioStreamPlayer) -> bool: return v.playing).size()
	sfx.muted = true
	sfx.play("bomb")
	_check(playing.call() == 0, "muted means silent")
	sfx.muted = false
	sfx._last.clear()
	sfx.play("bomb")
	sfx.play("bomb")
	_check(playing.call() == 1, "the same sound does not pile up")
	sfx.muted = true
	for v in sfx._voices:
		v.stop()

	print("[pizza blast]")
	main._begin_stage(0)
	main.enemies.clear()
	main.to_spawn = 0
	main.player.position.x = 0.0
	main.hp = 20
	var blast_z: float = tuning.player_z - 0.5
	main.enemies.spawn(EnemyTypes.PIZZA, 0.0, blast_z)
	main.enemies.spawn(EnemyTypes.JELLY, 1.5, blast_z)
	main.enemies.spawn(EnemyTypes.JELLY, 4.5, blast_z)
	main._spawn_crate(SupplyCrate.SALAD, 1.0, blast_z)
	var salad_hits: int = main._crates[0].hits_left
	main.enemies.damage(0, 99.0)
	main._on_kill(EnemyTypes.PIZZA, 0.0, blast_z)
	main.enemies.remove_dead()
	main._update_blasts(0.01)
	_check(main.enemies.count == 2, "the blast waits a moment")
	main._update_blasts(0.1)
	_check(main.enemies.count == 1 and main.enemies.xs[0] > 4.0, "a dying pizza takes nearby enemies with it")
	_check(main.hp == 20 and main._stun_timer == 0.0 and main._crumbs.count == 0, "the blast does not hurt the player")
	_check(main._crates[0].hits_left == salad_hits, "the blast leaves healthy food alone")
	main.enemies.clear()
	main.enemies.spawn(EnemyTypes.PIZZA, 1.0, -10.0)
	main.enemies.spawn(EnemyTypes.JELLY, 3.2, -10.0)
	main.enemies.damage(0, 3.0)
	main._on_kill(EnemyTypes.PIZZA, -1.0, -10.0)
	for i in 30:
		main._update_blasts(1.0 / 60.0)
	_check(main.enemies.count == 0 and main._blasts.is_empty(), "a weakened pizza chains into the next blast")
	main._begin_stage(0)

	print("[crate timing]")
	var timing_ok := true
	var every_wave := true
	for si in StageTable.COUNT:
		main._begin_stage(si)
		var start := 0
		for wi in main._wave_count():
			var size: int = main._wave_size(wi)
			var found := 0
			for at: int in main._crate_thresholds:
				if at > start and at <= start + size:
					found += 1
					var f := float(at - start) / float(size)
					if f < 0.2 or f > 0.8:
						timing_ok = false
			if found == 0:
				every_wave = false
			start += size
	_check(every_wave, "every wave of every stage has a crate")
	_check(timing_ok, "crates come in the middle of a wave (20-80%)")
	main._begin_stage(0)
	_check(main._crates_per_wave(7) == PackedInt32Array([1, 1, 1, 2, 2]), "extra crates go to the later waves")
	_check(main._crates_per_wave(2) == PackedInt32Array([1, 1, 0, 0, 0]), "few crates go to the first waves")
	_check(main._crates_per_wave(0) == PackedInt32Array([0, 0, 0, 0, 0]), "zero crates is fine")
	main.wave_index = 2
	main._begin_wave()
	_check(main._spawned_total == 140, "spawn count is realigned at every wave")
	main.to_spawn = 10
	main._spawn_crate(SupplyCrate.SALAD, 0.0, -20.0)
	main._update_crates(1.0)
	_check(is_equal_approx(main._crates[0].position.z, -20.0 + tuning.crate_speed), "healthy food keeps its own speed during the fight")
	main.to_spawn = 0
	main.enemies.clear()
	main._update_crates(1.0)
	_check(is_equal_approx(main._crates[0].position.z, -20.0 + tuning.crate_speed + tuning.crate_clear_speed), "healthy food comes down faster once the field is clear")

	print("[kcal gauge]")
	main._begin_stage(0)
	main._damage_line(5, 0.0, 1.0)
	main._update_hud()
	var gauge: KcalGauge = main._gauge
	_check(gauge.eaten == 5 and gauge.max_value == 20, "gauge shows eaten kcal (5 / 20)")
	_check(gauge._bump > 0.0, "damage bumps the gauge")
	_check(gauge.fill_color(0.0).g > gauge.fill_color(1.0).g, "gauge turns from green to red")

	print("[kill popups]")
	main._begin_stage(0)
	main._break_timer = 0.0
	await process_frame
	main.enemies.clear()
	main.to_spawn = 0
	main.enemies.spawn(EnemyTypes.PIZZA, 0.0, -5.0)
	main.enemies.hps[0] = 0.5
	main.bullets.clear()
	main.bullets.spawn(BulletPool.FORK, 0.0, -4.0, 0.0, -30.0, 1.0, 0, 0.3)
	main.bullets.advance(0.1, -40.0)
	main._resolve_bullet_hits()
	_check(main.kills == 1 and main.kcal_blocked == 800, "pizza kill adds 800 kcal blocked")
	main._popups.update(0.01)
	_check(main._popups.active >= 1, "kill spawns a floating number")
	for i in 100:
		main._popups.spawn(0.0, 0.0, "x", Color.WHITE)
	main._popups.update(0.01)
	_check(main._popups.active <= KcalPopups.CAPACITY, "popup pool never grows past capacity")
	main._popups.update(1.0)
	_check(main._popups.active == 0, "popups fade out")
	_check(main._fmt_int(1234567) == "1,234,567" and main._fmt_int(80) == "80", "kcal numbers get thousands separators")

	print("[bullet trails]")
	main.bullets.clear()
	main.bullets.spawn(BulletPool.FORK, 1.0, -0.6, 0.0, -30.0, 1.0, 0, 0.3)
	main.bullets.advance(0.5, -40.0)
	main.bullets.render()
	var tbuf: PackedFloat32Array = main.bullets._trail_buffer
	_check(main.bullets._trail_mm.visible_instance_count == 1, "one trail per bullet")
	_check(is_equal_approx(main.bullets.trail_length(0), BulletPool.TRAIL_LENGTH), "trail length is capped")
	_check(is_equal_approx(tbuf[3], 1.0) and tbuf[11] > main.bullets.zs[0], "trail sits behind the bullet")
	main.bullets.clear()
	main.bullets.spawn(BulletPool.FORK, 0.0, 0.0, 3.0, -4.0, 1.0, 0, 0.3)
	main.bullets.advance(0.1, -40.0)
	main.bullets.render()
	_check(tbuf[3] < main.bullets.xs[0] and tbuf[11] > main.bullets.zs[0], "angled trail points back along the path")

	print("[hot dogs]")
	main._begin_stage(0)
	main._break_timer = 0.0
	await process_frame
	main.enemies.clear()
	main._hotdog_timer = 0.0
	main._update_hotdogs(0.016)
	main._update_hotdogs(0.016)
	var dog := -1
	for e in main.enemies.count:
		if main.enemies.types[e] == EnemyTypes.HOTDOG:
			dog = e
	_check(dog >= 0, "stage 1 already sends hot dogs")
	var z0: float = main.enemies.zs[dog]
	main.enemies.advance(0.3, 2.5)
	_check(is_equal_approx(main.enemies.zs[dog], z0), "hot dog waits during its wind-up")
	main.enemies.advance(0.5, 2.5)
	main.enemies.advance(1.0, 2.5)
	_check(main.enemies.zs[dog] - z0 >= 10.0, "then charges fast (%.1f m in 1 s)" % (main.enemies.zs[dog] - z0))

	print("[hot dog stagger]")
	main._begin_stage(6)
	main._break_timer = 0.0
	await process_frame
	main.enemies.clear()
	main._stage = main._stage.duplicate()
	main._stage.hotdog_group = 3
	main._hotdog_queue = 0
	main._hotdog_timer = 0.0
	main._update_hotdogs(0.016)
	main._update_hotdogs(0.016)
	var count_dogs := func() -> Array:
		var xs := []
		for e in main.enemies.count:
			if main.enemies.types[e] == EnemyTypes.HOTDOG:
				xs.append(main.enemies.xs[e])
		return xs
	_check((count_dogs.call() as Array).size() == 1, "a group of 3 starts with only one hot dog")
	main._update_hotdogs(tuning.hotdog_stagger * 0.5)
	_check((count_dogs.call() as Array).size() == 1, "the next one waits for the stagger time")
	main._update_hotdogs(tuning.hotdog_stagger * 0.6)
	main._update_hotdogs(tuning.hotdog_stagger + 0.01)
	var dog_xs: Array = count_dogs.call()
	_check(dog_xs.size() == 3, "all 3 arrive one by one")
	_check(absf(dog_xs[0] - dog_xs[1]) >= 1.9 and absf(dog_xs[1] - dog_xs[2]) >= 1.9, "consecutive hot dogs use different lanes")

	print("[patterns]")
	main._begin_stage(0)
	for pn: String in StageTable.PATTERNS:
		main.enemies.clear()
		var made: int = main._spawn_pattern(pn)
		_check(made > 0 and main.enemies.count > 0, "pattern %s spawns enemies (%d)" % [pn, main.enemies.count])
	# 종대와 무리에 섞여 나온 튼튼한 적도 웨이브 몫을 여러 마리분으로 센다 (4스테이지 감자튀김, 10스테이지 피자)
	var quota_ok := true
	for si in [3, 9]:
		main._begin_stage(si)
		for pn: String in ["column", "cluster"]:
			for k in 20:
				main.enemies.clear()
				var counted: int = main._spawn_pattern(pn)
				var expected := 0
				for e in main.enemies.count:
					expected += int(EnemyTypes.QUOTA[main.enemies.types[e]])
				if counted != expected:
					quota_ok = false
	_check(quota_ok, "column and cluster count mixed-in fries and pizzas by their quota")
	main.enemies.clear()
	main._begin_stage(0)
	var has_type := func(t: int) -> bool:
		for e in main.enemies.count:
			if main.enemies.types[e] == t:
				return true
		return false
	main.enemies.clear()
	main._spawn_pattern("wall")
	_check(has_type.call(EnemyTypes.PIZZA) and has_type.call(EnemyTypes.JELLY), "wall = pizzas with jelly behind")
	main.enemies.clear()
	main._spawn_pattern("scatter")
	var sc_min_x := INF
	var sc_max_x := -INF
	var sc_zs := {}
	for e in main.enemies.count:
		sc_min_x = minf(sc_min_x, main.enemies.xs[e])
		sc_max_x = maxf(sc_max_x, main.enemies.xs[e])
		sc_zs[snappedf(main.enemies.zs[e], 0.5)] = true
	_check(main.enemies.count >= 6 and main.enemies.count <= 8, "scatter sends 6-8 jellies")
	_check(sc_max_x - sc_min_x < 7.0 and sc_zs.size() >= 3, "scatter leaves gaps and is not one straight row")
	main.enemies.clear()
	main._spawn_pattern("fries_line")
	var fx: float = main.enemies.xs[0]
	main.enemies.advance(0.3, 1.0)
	_check(has_type.call(EnemyTypes.FRIES) and not is_equal_approx(main.enemies.xs[0], fx), "fries weave sideways")
	main.enemies.clear()
	main.enemies.spawn(EnemyTypes.POPCORN, 0.0, -10.0)
	main.enemies.hps[0] = 0.0
	main.enemies.remove_dead()
	_check(main.enemies.count == 4 and main.enemies.types[0] == EnemyTypes.KERNEL, "popcorn bursts into 4 kernels")

	print("[debug prev stage]")
	main._begin_stage(4)
	main.weapon = Weapons.LASER
	main.weapon_level = 4
	main._debug_prev_stage()
	_check(main.stage_index == 3 and main.weapon == Weapons.SPREAD and main.weapon_level == 1, "Prev stage resets the weapon to SPREAD Lv1")

	print("[weapons]")
	main._begin_stage(0)
	main.bullets.clear()
	main.weapon = Weapons.SPREAD
	main.weapon_level = 3
	main._fire_volley()
	_check(main.bullets.count == 3, "SPREAD Lv3 fires 3 bullets")
	var spread_ok: bool = main.bullets.vxs[0] < 0.0 and main.bullets.vxs[2] > 0.0
	_check(spread_ok, "SPREAD fans out left and right")
	main.bullets.clear()
	main.weapon = Weapons.LASER
	main.weapon_level = 5
	main._fire_volley()
	_check(main.bullets.count == 2 and main.bullets.pierce[0] == 3, "LASER Lv5 fires 2 lines that pierce 3")
	main.bullets.clear()
	main.homing_level = 1
	main.enemies.clear()
	main.enemies.spawn(EnemyTypes.JELLY, 1.8, -10.0)
	main.player.position.x = 0.0
	main._fire_homing()
	var vx0: float = main.bullets.vxs[0]
	for i in 30:
		main._steer_homing(0.05)
		main.bullets.advance(0.05, -40.0)
	_check(main.bullets.count == 1 and main.bullets.xs[0] > 1.0, "HOMING missile curves toward a target in its lock width (x=%.1f)" % main.bullets.xs[0])
	_check(main.bullets.kinds[0] == BulletPool.CARROT and vx0 != 0.0, "missile launches at an angle")
	main.bullets.clear()
	main.enemies.clear()
	main.enemies.spawn(EnemyTypes.JELLY, 4.5, -10.0)
	main._fire_homing()
	var mx: float = main.bullets.xs[0]
	main._steer_homing(0.05)
	main._steer_homing(0.05)
	_check(main.bullets.targets[0] == 0, "HOMING ignores enemies outside its lock width")

	main.bullets.clear()
	main.enemies.clear()
	main.enemies.spawn(EnemyTypes.JELLY, -0.5, -10.0)
	main.enemies.spawn(EnemyTypes.JELLY, 0.5, -12.0)
	main.homing_level = 3
	main._fire_homing()
	main._steer_homing(0.01)
	_check(main.bullets.count == 2 and main.bullets.targets[0] != main.bullets.targets[1], "HOMING missiles split up over different enemies")

	main.bullets.clear()
	main.homing_level = 1
	main._homing_timer = 0.0
	main._update_homing(0.016)
	main._update_homing(0.016)
	_check(main.bullets.count == 1, "HOMING fires on its own interval")
	main.homing_level = 0
	main._homing_timer = 0.0
	main._update_homing(0.016)
	_check(main.bullets.count == 1, "HOMING does not fire before it is picked up")
	main.bullets.clear()

	print("[bomb]")
	main._begin_stage(0)
	_check(main.bombs == tuning.bomb_start and main._bomb_thresholds.size() == tuning.bomb_per_stage, "a stage starts with a bomb and schedules more")
	main._break_timer = 0.0
	await process_frame
	main.enemies.clear()
	main._use_bomb()
	_check(main.bombs == tuning.bomb_start, "no bomb is wasted on an empty field")
	main.to_spawn = 0
	for z in [-2.0, -15.0, -28.0]:
		main.enemies.spawn(EnemyTypes.PIZZA, 0.0, z)
	main.enemies.spawn(EnemyTypes.POPCORN, 3.0, -10.0)
	main._crumbs.spawn(2.0, -1.0, 0.0, 0.1)
	var before_kills: int = main.kills
	main._use_bomb()
	main._update_bomb(0.1)
	_check(main.enemies.count > 1 and main.enemies.count < 4 and main._crumbs.count == 0, "the wave sweeps from the player upward")
	for i in 60:
		main._update_bomb(1.0 / 60.0)
	_check(main.enemies.count == 0 and main.kills == before_kills + 8, "the bomb clears the field, popcorn kernels included")
	_check(main.bombs == tuning.bomb_start - 1 and not main._bomb_wave.active, "it costs one bomb")
	main.bombs = 0
	main.enemies.spawn(EnemyTypes.JELLY, 0.0, -10.0)
	main._use_bomb()
	_check(not main._bomb_wave.active, "no bomb, no blast")
	for i in 5:
		main._collect(main._drop_item(Pickup.BOMB, 0.0, -10.0))
	_check(main.bombs == tuning.bomb_max, "bomb items stack up to the limit")
	main._clear_pickups()
	main._debug_paused = true
	var key := InputEventKey.new()
	key.physical_keycode = KEY_SPACE
	_check(key.is_action("bomb") and not key.is_action("restart"), "Space is the bomb key and no longer restarts")
	main._debug_paused = false
	main.enemies.clear()

	print("[bouncing donuts]")
	main.enemies.clear()
	var dirs := {}
	for i in 40:
		main.enemies.spawn(EnemyTypes.DONUT, 0.0, -30.0)
		dirs[signf(main.enemies.vxs[i])] = true
	_check(dirs.has(-1.0) and dirs.has(1.0), "donuts pick a random first direction")
	main.enemies.clear()
	main.enemies.spawn(EnemyTypes.DONUT, main.enemies.half_width - 0.1, -30.0)
	main.enemies.vxs[0] = 4.0
	main.enemies.advance(0.1, 1.0)
	_check(main.enemies.vxs[0] == -4.0 and main.enemies.xs[0] <= main.enemies.half_width, "donuts bounce off the wall")
	main.enemies.clear()

	print("[knife aura]")
	main._begin_stage(0)
	main.enemies.clear()
	main.player.position.x = 0.0
	main.knife_level = 1
	main._apply_knife_level()
	var pz := tuning.player_z
	main.enemies.spawn(EnemyTypes.JELLY, 1.0, pz - 0.5)
	main.enemies.spawn(EnemyTypes.JELLY, 0.0, pz - 6.0)
	main.enemies.spawn(EnemyTypes.JELLY, 0.5, pz + 1.0)
	var kills_before: int = main.kills
	main._knife_timer = 0.0
	main._update_knife(0.016)
	_check(main.kills == kills_before + 1 and main.enemies.count == 2, "knife aura cuts food in its front half circle only")
	_check(main._knife_aura.visible and main._knife_aura.level == 1, "knife aura is shown once owned")
	main.enemies.clear()
	main._crumbs.clear()
	main.enemies.spawn(EnemyTypes.PIZZA, 0.0, pz - 1.5)
	main.enemies.spawn(EnemyTypes.PIZZA, 0.0, pz - 8.0)
	main._knife_timer = 0.0
	main._update_knife(0.016)
	_check(main.enemies.count == 2 and is_equal_approx(main.enemies.hps[0], EnemyTypes.HP[EnemyTypes.PIZZA] - Weapons.KNIFE_DAMAGE[0]), "a sturdy enemy survives one cut")
	for i in 10:
		main.enemies.advance(0.02, 0.0)
	_check(absf(main.enemies.zs[0] - (pz - 1.5 - tuning.knife_knockback)) < 0.01 and is_equal_approx(main.enemies.zs[1], pz - 8.0), "a surviving enemy is knocked back, others are not")
	main.enemies.advance(0.1, 1.0)
	_check(main.enemies.zs[0] > pz - 1.5 - tuning.knife_knockback, "it walks on after the knockback")
	main._crumbs.spawn(0.5, pz - 0.8, 0.0, 5.0)
	main._crumbs.spawn(4.5, pz - 0.8, 0.0, 5.0)
	main._knife_timer = 5.0
	main._update_knife(0.016)
	_check(main._crumbs.count == 1 and main._crumbs.xs[0] > 4.0, "crumbs in knife range are cut at once, between swings too")
	main._crumbs.clear()
	for lv in range(1, Weapons.KNIFE_MAX):
		_check(Weapons.KNIFE_RADIUS[lv] > Weapons.KNIFE_RADIUS[lv - 1] and Weapons.KNIFE_INTERVAL[lv] < Weapons.KNIFE_INTERVAL[lv - 1], "knife Lv%d is wider and faster" % (lv + 1))
	main.enemies.clear()
	var k := Pickup.new()
	k.setup(Pickup.KNIFE)
	main._collect(k)
	k.free()
	_check(main.knife_level == 2 and is_equal_approx(main._knife_aura.radius, Weapons.KNIFE_RADIUS[1]), "knife item levels the aura and grows its radius")

	print("[healthy food]")
	main._begin_stage(0)
	main.knife_level = 0
	main.homing_level = 0
	var crate_kinds := func() -> Array:
		return main._crates.map(func(c: SupplyCrate) -> int: return c.kind)
	main._spawn_crate_turn()
	_check(main._crates.size() == 1 and main._late_crates.size() == 1, "broccoli and carrot do not come at the same time")
	# 브로콜리는 흔들려 가운데를 넘을 수 있으므로 나오는 자리끼리 비교한다
	_check(signf(main._crates[0].position.x) != signf(main._late_crates[0].y), "they come down on different sides")
	main._update_crates(1.0)
	_check(main._crates.size() == 1, "the second one waits")
	main._update_crates(tuning.crate_pair_delay)
	var pair: Array = crate_kinds.call()
	pair.sort()
	_check(pair == [SupplyCrate.BROCCOLI, SupplyCrate.CARROT] and main._late_crates.is_empty(), "broccoli and carrot come as separate monsters")
	main._reset_crates()
	main._crates_spawned = 1
	main._spawn_crate_turn()
	_check(crate_kinds.call() == [SupplyCrate.SALAD] and main._late_crates.is_empty(), "salad has its own turn")
	main._reset_crates()
	main.knife_level = Weapons.KNIFE_MAX
	main._spawn_crate_turn()
	_check(crate_kinds.call() == [SupplyCrate.CARROT] and main._late_crates.is_empty(), "no broccoli once the knife is maxed")
	main._reset_crates()
	main.homing_level = Weapons.HOMING_MAX
	main._crates_spawned = 0
	main._spawn_crate_turn()
	_check(crate_kinds.call() == [SupplyCrate.SALAD], "salad instead once both sub weapons are maxed")
	main._reset_crates()
	main.knife_level = 0
	main.homing_level = 0
	main._spawn_crate(SupplyCrate.MELON, 0.0, -10.0)
	_check(main._crates[0].hits_left < tuning.crate_hits, "melon is easier to break")
	main._open_crate(main._crates[0])
	_check(main._pickups.size() == 1 and main._pickups[0].kind == Pickup.BOMB and main._crates.is_empty(), "melon drops a bomb")
	main._clear_pickups()
	main.hp = 10
	main._spawn_crate(SupplyCrate.SALAD, 0.0, tuning.defense_z - 0.1)
	main._update_crates(0.2)
	_check(main.hp == 10 + tuning.crate_heal and main._crates.is_empty() and main._pickups.is_empty(), "unbroken healthy food lowers the kcal gauge at the line")
	main.hp = tuning.base_hp
	main._spawn_crate(SupplyCrate.SALAD, 0.0, tuning.defense_z - 0.1)
	main._update_crates(0.2)
	_check(main.hp == tuning.base_hp, "the gauge never goes below empty")
	main._spawn_crate(SupplyCrate.BROCCOLI, 0.0, -20.0)
	main._update_crates(0.5)
	_check(absf(main._crates[0].position.x) > 0.3, "broccoli sways sideways")
	main._open_crate(main._crates[0])
	main._spawn_crate(SupplyCrate.CARROT, 0.0, -20.0)
	_check(main._crates[0].hits_left == 3, "carrot breaks in 3 hits")
	main._open_crate(main._crates[0])
	main._spawn_crate(SupplyCrate.SALAD, 0.0, -20.0)
	main._open_crate(main._crates[0])
	var kinds := []
	for it: Pickup in main._pickups:
		kinds.append(it.kind)
	_check(kinds == [Pickup.KNIFE, Pickup.HOMING, Pickup.WEAPON, Pickup.WEAPON], "broccoli drops a knife, carrot drops homing, salad drops main weapons")
	_check(main._pickups[0].group == 0 and main._pickups[1].group == 0, "sub weapons are not a pick-one choice")
	_check(main._pickups[2].group != 0 and main._pickups[2].group == main._pickups[3].group, "main weapons are a pick-one choice")
	for i in 2:
		main._pickups[0].position = Vector3(main.player.position.x, 0.0, tuning.player_z)
		main._update_pickups(0.0)
	_check(main.knife_level == 1 and main.homing_level == 1, "both sub weapons can be picked up and add up")
	main.weapon = Weapons.SPREAD
	for it: Pickup in main._pickups:
		if it.weapon == Weapons.LASER:
			it.position = Vector3(main.player.position.x, 0.0, tuning.player_z)
	main._update_pickups(0.0)
	_check(main.weapon == Weapons.LASER and main.knife_level == 1 and main.homing_level == 1, "switching the main weapon keeps the sub weapons")
	for lv in range(1, Weapons.HOMING_MAX + 1):
		main.homing_level = lv
		main.bullets.clear()
		main._fire_homing()
		_check(main.bullets.count == Weapons.HOMING_DRONES[lv - 1] and main._drones.count == main.bullets.count, "HOMING Lv%d: one missile per side drone" % lv)
	main.player.position.x = 4.0
	for i in 120:
		main._drones.follow(1.0 / 60.0, 4.0, tuning.player_z, main._drone_limit())
	_check(absf(main._drones.drone_position(1).x - 3.05) < 0.05 and main._drones.drone_position(0).x <= tuning.field_width * 0.5, "drones follow the player and stay on the field")
	main.homing_level = 0
	main._place_drones()
	_check(main._drones.count == 0, "drones leave when HOMING resets")
	main.player.position.x = 0.0
	main.bullets.clear()
	main._clear_pickups()
	main.knife_level = 0
	main.homing_level = 0

	print("[weapon choice]")
	main._begin_stage(0)
	main.player.position.x = 0.0
	var vxs := {}
	var colors := {}
	for trial in 3:
		main._clear_pickups()
		main._drop_weapon_choice(0.0, -20.0)
		for it: Pickup in main._pickups:
			colors[it.weapon] = true
			vxs[signf(it.vx)] = true
	_check(main._pickups.size() == 2 and colors.size() == 2, "a weapon choice drops red and blue")
	_check(vxs.has(-1.0) and vxs.has(1.0), "the two items fly left and right")
	main._clear_pickups()
	main._drop_weapon_choice(0.0, tuning.player_z - 3.0)
	var laser_item: Pickup = null
	for it: Pickup in main._pickups:
		it.vx = 0.0
		it.position.x = float(it.weapon - 1) * 2.5
		if it.weapon == Weapons.LASER:
			laser_item = it
	main.player.position.x = laser_item.position.x
	for i in 20:
		main._update_pickups(0.05)
	_check(main.weapon == Weapons.LASER and main._pickups.is_empty(), "taking one choice removes the others")
	main._begin_stage(1)
	_check(main.weapon == Weapons.SPREAD and main.weapon_level == 1, "the next stage starts with SPREAD Lv1 again")

	print("[items]")
	main._begin_stage(0)
	main.weapon = Weapons.SPREAD
	main.weapon_level = 1
	main._drop_item(Pickup.WEAPON, 0.0, -10.0)
	var item: Pickup = main._pickups[0]
	item.weapon = Weapons.SPREAD
	main._collect(item)
	_check(main.weapon == Weapons.SPREAD and main.weapon_level == 2, "same-color weapon item levels up")
	item.weapon = Weapons.LASER
	main._collect(item)
	_check(main.weapon == Weapons.LASER and main.weapon_level == 2, "other color switches weapon and keeps level")
	var p := Pickup.new()
	p.setup(Pickup.POWER)
	main.weapon_level = 2
	main.power = 0
	main._collect(p)
	_check(main.weapon_level == 2 and main.power == 1, "one P only fills a slot at Lv2")
	main._collect(p)
	_check(main.weapon_level == 3 and main.power == 0, "full P slots level the weapon up")
	for i in 7:
		main._collect(p)
	_check(main.weapon_level == Weapons.MAX_LEVEL and main.rush_left == 0.0, "P items reach Lv%d" % Weapons.MAX_LEVEL)
	var blocked: int = main.kcal_blocked
	for i in 4:
		main._collect(p)
	_check(main.weapon_level == Weapons.MAX_LEVEL and is_equal_approx(main.rush_left, tuning.rush_time) and main.kcal_blocked == blocked,
			"full P slots at max level start RUSH instead of giving score")
	main.bullets.clear()
	main.weapon = Weapons.LASER
	main._fire_timer = 0.0
	for i in 60:
		main._update_firing(1.0 / 60.0)
	var rush_shots: int = main.bullets.count
	main.bullets.clear()
	main.rush_left = 0.0
	main._fire_timer = 0.0
	for i in 60:
		main._update_firing(1.0 / 60.0)
	_check(rush_shots > main.bullets.count * 1.3, "RUSH fires faster (%d vs %d)" % [rush_shots, main.bullets.count])
	main.bullets.clear()
	p.free()
	var w0 := item.weapon
	item.update(3.0)
	_check(item.weapon == w0, "weapon items keep their color")
	main.hp = 10
	var water := Pickup.new()
	water.setup(Pickup.WATER)
	main._collect(water)
	water.free()
	_check(main.hp == 10 + tuning.water_heal, "water lowers the kcal gauge")
	main._clear_pickups()
	main.player.position.x = 2.0
	main._drop_item(Pickup.POWER, 2.0, -3.0)
	main._pickups[0].vx = 0.0
	var lv_before: int = main.weapon_level
	main.weapon_level = 1
	for i in 60:
		main._update_pickups(1.0 / 60.0)
	_check(main._pickups.is_empty() and main.weapon_level == 2, "falling item is collected on touch")
	main._drop_item(Pickup.POWER, -4.0, -3.0)
	main._pickups[0].vx = 0.0
	for i in 120:
		main._update_pickups(1.0 / 60.0)
	_check(main._pickups.is_empty() and main.weapon_level == 2, "missed item falls off the field")
	main.weapon_level = lv_before
	main._begin_stage(0)
	_check(main._water_thresholds.size() == tuning.water_per_stage, "water bottles are scheduled per stage")

	print("[render buffers]")
	main.enemies.clear()
	for i in 100:
		main.enemies.spawn(EnemyTypes.JELLY, 0.0, -20.0)
	main.enemies.spawn(EnemyTypes.PIZZA, 1.0, -20.0)
	main.enemies.render(0.0)
	var jelly_mm: MultiMesh = main.enemies._multimeshes[EnemyTypes.JELLY]
	_check(jelly_mm.visible_instance_count == 100 and jelly_mm.instance_count >= 100 \
			and jelly_mm.instance_count < EnemySwarm.CAPACITY, "the jelly buffer grows only as far as needed")
	_check(main.enemies._multimeshes[EnemyTypes.PIZZA].visible_instance_count == 1, "each type draws only its own enemies")
	main.enemies.clear()
	_check(jelly_mm.instance_count == EnemySwarm.MIN_INSTANCES, "buffers shrink back when the field is cleared")

	print("[healthy food takes bullet damage]")
	main._begin_stage(0)
	main._spawn_crate(SupplyCrate.SALAD, 0.0, -10.0)
	var salad: SupplyCrate = main._crates[0]
	var full_hits: int = salad.hits_left
	_check(not salad.hit(1.0) and salad.hits_left == full_hits - 1, "a 1-damage bullet takes one hit off")
	salad.hit(2.0)
	_check(salad.hits_left == full_hits - 3, "a 2-damage carrot missile takes two")
	salad.hit(0.5)
	_check(salad.hits_left == full_hits - 3, "partial damage still shows the hits left rounded up")
	_check(salad.hit(99.0), "enough damage breaks it")
	main._reset_crates()

	print("[pause]")
	main._begin_stage(0)
	main._break_timer = 0.0
	await process_frame
	main.enemies.clear()
	main.enemies.spawn(EnemyTypes.JELLY, 0.0, -20.0)
	main._toggle_user_pause()
	var paused_z: float = main.enemies.zs[0]
	for i in 5:
		await process_frame
	_check(main._user_paused and is_equal_approx(main.enemies.zs[0], paused_z), "the pause button stops the game")
	main._update_hud()
	_check((main.center_label as Label).text == "PAUSED", "the screen says PAUSED")
	main._toggle_user_pause()
	await process_frame
	await process_frame
	_check(not main._user_paused and main.enemies.zs[0] > paused_z, "pressing it again resumes")
	main._toggle_user_pause()
	main._begin_stage(0)
	_check(not main._user_paused, "a new stage starts unpaused")
	main._damage_line(999, 0.0, 0.0)
	main._toggle_user_pause()
	_check(not main._user_paused, "the game over screen is not paused")

	print("RESULT: %s (%d failures)" % ["PASS" if _failures == 0 else "FAIL", _failures])
	quit(1 if _failures > 0 else 0)
