class_name StageTable
extends RefCounted
## 스테이지 데이터 표 (기획서 2.5, 6장). 인덱스 0이 스테이지 1이다.
##
## 스테이지마다 나오는 출현 패턴(대열)과 적 조합 자체가 다르다. 뒤로 갈수록 패턴이 섞이고
## 적의 수, 속도가 오른다. 적 HP는 올리지 않는다 (젤리 HP 1이라 조금만 올려도 2발이 필요해진다).
##
## 필드:
##   title, note   스테이지 시작 배너 문구
##   waves         웨이브별 적 수. 어느 스테이지나 무기 레벨 1로 시작하므로 첫 웨이브는 60~80으로 적게 둔다 (GameTuning.wave_size_mult가 곱해진다)
##   interval      적 4마리분 스폰 간격(초). 큰 패턴은 그만큼 다음 패턴까지 오래 기다린다.
##                 (GameTuning.spawn_interval_mult가 곱해진다)
##   patterns      출현 패턴 이름 -> 가중치 (main.gd의 _spawn_pattern 참고)
##                   cluster     mix 비율로 뽑은 2~6마리 무리
##                   scatter     필드 절반 남짓한 폭에 듬성듬성 흩어진 젤리 떼
##                   wall        나란히 선 피자 벽과 그 뒤에 숨은 젤리
##                   column      한 레인에 앞뒤로 늘어선 줄 (mix 비율)
##                   donut_pack  도넛(벽에 튕김) 무리
##                   fries_line  흩어져 지그재그하는 감자튀김 3~4개
##                   popcorn     처치하면 팝콘 알 4개로 갈라지는 팝콘 통
##   mix           cluster, column에서 뽑는 적 종류 -> 가중치
##   speed         전진 속도 배율 (GameTuning.enemy_speed_mult가 곱해진다)
##   crates        건강 몬스터 등장 차례 수. 보조 무기(브로콜리와 당근)와 메인 무기(샐러드) 차례가 번갈아 온다 (GameTuning.crate_count_add가 더해진다)
##   hotdog_every  웨이브 스폰 중 핫도그(돌격형) 무리가 나오는 간격(초). 첫 웨이브 기준이고 뒤로 갈수록 짧아진다 (main.gd _hotdog_interval)
##   hotdog_group  한 무리의 핫도그 수. 한 마리씩 시차를 두고 다른 레인에 나온다.
##   boss          보스 자리 (아직 보스가 없어 표시만 한다)
##   horde, tsunami  (선택) 4웨이브의 덤 떼와 5웨이브부터의 쓰나미 한 무리 구성. 적 이름 -> 수.
##                 없으면 DEFAULT_HORDE, DEFAULT_TSUNAMI를 쓴다. 덤의 전체 양은 구성과 상관없이
##                 웨이브 몫(EnemyTypes.QUOTA로 셈)의 비율로 정해지므로, 구성을 바꿔도 양은 그대로다.
##                 핫도그는 다른 핫도그와 같은 대기열로 시차를 두고 나오니 무리마다 2마리 이하로 둔다.
##   rule          (선택) 스테이지 규칙. 스테이지 시작 배너에 text가 한 줄 더 뜬다 (main.gd _rule).
##                   first_weapon  그 스테이지에서 처음 부순 샐러드가 고르기 대신 이 무기("SPREAD", "LASER")만 준다
##                   bounce_mult   도넛이 좌우로 튕기는 속도 배율 (GameTuning.donut_bounce_speed에 곱한다)
##                   knife_first   보조 무기 차례에 브로콜리(칼)가 늘 당근보다 먼저 나온다
##                   type_speed    적 이름 -> 전진 속도 배율 (EnemySwarm.set_type_speeds)
##                   wave_break    웨이브 사이 휴식(초). GameTuning.wave_break 대신 쓴다
##                   start_choice  스테이지를 시작하자마자 메인 무기 고르기 아이템을 떨어뜨린다
##   theme         (선택) 바닥색(ground), 배경색(background), 환경광 색과 세기(ambient, ambient_energy),
##                 해 밝기(sun). 없는 값은 DEFAULT_THEME을 쓴다 (main.gd _apply_theme)

const STAGES := [
	{
		"title": "Snack Attack", "note": "Jelly crowds, and hot dogs charging in!",
		"waves": [60, 80, 100, 120, 150], "interval": 0.62,
		"patterns": {"cluster": 3, "scatter": 1}, "mix": {"jelly": 1.0},
		"speed": 1.0, "crates": 7, "hotdog_every": 4.0, "hotdog_group": 1, "boss": false,
	},
	{
		"title": "Pizza Night", "note": "Shot pizzas drop crumbs. Dodge them!",
		"waves": [65, 90, 110, 140, 170], "interval": 0.62,
		"patterns": {"cluster": 1, "wall": 3}, "mix": {"jelly": 1.0},
		"speed": 1.03, "crates": 7, "hotdog_every": 3.8, "hotdog_group": 1, "boss": false,
		"horde": {"jelly": 7, "pizza": 2, "hotdog": 1},
		"tsunami": {"jelly": 12, "pizza": 5, "hotdog": 2},
		"rule": {"first_weapon": "LASER", "text": "Rule: your first salad gives LASER. Pierce the walls!"},
		"theme": {"ground": Color(0.32, 0.2, 0.16), "background": Color(0.12, 0.07, 0.06), "ambient": Color(0.88, 0.7, 0.58), "sun": 1.0},
	},
	{
		"title": "Donut Rush", "note": "Donuts bounce off the walls. Dodge them!",
		"waves": [70, 100, 130, 160, 190], "interval": 0.64,
		"patterns": {"cluster": 2, "donut_pack": 3, "scatter": 1}, "mix": {"jelly": 0.5, "donut": 0.5},
		"speed": 1.05, "crates": 8, "hotdog_every": 3.5, "hotdog_group": 1, "boss": false,
		"horde": {"donut": 5, "jelly": 5, "hotdog": 1},
		"tsunami": {"donut": 8, "jelly": 10, "hotdog": 2},
		"rule": {"bounce_mult": 1.3, "text": "Rule: donuts bounce 30% faster"},
		"theme": {"ground": Color(0.36, 0.24, 0.3), "background": Color(0.14, 0.08, 0.13), "ambient": Color(0.92, 0.72, 0.86)},
	},
	{
		"title": "Fry Lane", "note": "Fries weave side to side. Lines march in single file.",
		"waves": [70, 120, 150, 180, 210], "interval": 0.64,
		"patterns": {"fries_line": 3, "column": 2}, "mix": {"jelly": 0.75, "fries": 0.25},
		"speed": 1.07, "crates": 8, "hotdog_every": 3.2, "hotdog_group": 2, "boss": false,
		"horde": {"fries": 3, "jelly": 7, "hotdog": 1},
		"tsunami": {"fries": 6, "jelly": 13, "hotdog": 2},
		"rule": {"knife_first": true, "text": "Rule: broccoli (knife) always comes first"},
		"theme": {"ground": Color(0.24, 0.23, 0.18), "background": Color(0.1, 0.09, 0.05), "ambient": Color(0.92, 0.86, 0.6)},
	},
	{
		"title": "Buffet", "note": "A taste of everything so far.",
		"waves": [75, 130, 160, 200, 240], "interval": 0.66,
		"patterns": {"cluster": 2, "wall": 1, "donut_pack": 1, "fries_line": 1, "scatter": 1},
		"mix": {"jelly": 0.7, "donut": 0.15, "pizza": 0.15},
		"speed": 1.1, "crates": 8, "hotdog_every": 3.2, "hotdog_group": 2, "boss": true,
		"horde": {"jelly": 7, "donut": 2, "pizza": 1, "hotdog": 1},
		"tsunami": {"jelly": 12, "donut": 3, "pizza": 2, "fries": 2, "hotdog": 2},
		"theme": {"ground": Color(0.3, 0.22, 0.14), "background": Color(0.1, 0.08, 0.06), "ambient": Color(0.88, 0.8, 0.66), "sun": 1.2},
	},
	{
		"title": "Popcorn Party", "note": "Popcorn buckets burst into kernels.",
		"waves": [65, 105, 135, 165, 195], "interval": 0.72,
		"patterns": {"popcorn": 3, "scatter": 2, "cluster": 1}, "mix": {"jelly": 1.0},
		"speed": 1.12, "crates": 8, "hotdog_every": 3.2, "hotdog_group": 2, "boss": false,
		"horde": {"popcorn": 2, "jelly": 3, "hotdog": 1},
		"tsunami": {"popcorn": 4, "jelly": 6, "hotdog": 2},
		"rule": {"type_speed": {"kernel": 1.3}, "text": "Rule: popcorn kernels fly 30% faster"},
		"theme": {"ground": Color(0.16, 0.18, 0.3), "background": Color(0.05, 0.06, 0.14), "ambient": Color(0.66, 0.74, 1.0)},
	},
	{
		"title": "Midnight Cravings", "note": "Hot dog stampede! Stay on your toes.",
		"waves": [60, 90, 115, 135, 160, 180], "interval": 0.75,
		"patterns": {"column": 2, "cluster": 2}, "mix": {"jelly": 0.7, "donut": 0.15, "hotdog": 0.15},
		"speed": 1.15, "crates": 9, "hotdog_every": 2.4, "hotdog_group": 2, "boss": false,
		"tsunami": {"jelly": 18, "donut": 4, "hotdog": 2},
		"theme": {"ground": Color(0.1, 0.11, 0.17), "background": Color(0.02, 0.02, 0.05), "ambient": Color(0.42, 0.46, 0.72), "ambient_energy": 0.45, "sun": 0.45},
	},
	{
		"title": "Fast Food Lane", "note": "Fries behind pizza walls.",
		"waves": [75, 120, 150, 180, 210, 240], "interval": 0.72,
		"patterns": {"fries_line": 2, "wall": 2, "cluster": 1}, "mix": {"jelly": 0.8, "donut": 0.2},
		"speed": 1.18, "crates": 9, "hotdog_every": 3.0, "hotdog_group": 2, "boss": false,
		"horde": {"jelly": 5, "pizza": 1, "fries": 2, "hotdog": 1},
		"tsunami": {"jelly": 10, "pizza": 3, "fries": 3, "hotdog": 2},
		"theme": {"ground": Color(0.22, 0.14, 0.14), "background": Color(0.1, 0.04, 0.04), "ambient": Color(1.0, 0.72, 0.6)},
	},
	{
		"title": "Dessert Storm", "note": "Donuts and popcorn, everywhere.",
		"waves": [75, 130, 160, 195, 225, 255], "interval": 0.72,
		"patterns": {"donut_pack": 2, "popcorn": 2, "wall": 1}, "mix": {"jelly": 1.0},
		"speed": 1.2, "crates": 9, "hotdog_every": 3.0, "hotdog_group": 2, "boss": false,
		"horde": {"donut": 3, "popcorn": 1, "jelly": 4, "hotdog": 1},
		"tsunami": {"donut": 6, "popcorn": 2, "jelly": 6, "hotdog": 2},
		"rule": {"wave_break": 1.5, "text": "Rule: short breaks between waves"},
		"theme": {"ground": Color(0.2, 0.3, 0.28), "background": Color(0.05, 0.1, 0.1), "ambient": Color(0.76, 0.95, 0.9)},
	},
	{
		"title": "Final Feast", "note": "The last stand before your goal weight.",
		"waves": [80, 140, 170, 210, 250, 285], "interval": 0.70,
		"patterns": {"cluster": 1, "scatter": 1, "wall": 1, "column": 1, "donut_pack": 1, "fries_line": 1, "popcorn": 1},
		"mix": {"jelly": 0.7, "donut": 0.15, "pizza": 0.15},
		"speed": 1.25, "crates": 9, "hotdog_every": 2.6, "hotdog_group": 2, "boss": true,
		"tsunami": {"jelly": 10, "donut": 3, "pizza": 2, "fries": 2, "popcorn": 1, "hotdog": 2},
		"rule": {"start_choice": true, "text": "Rule: pick your main weapon at the start"},
		"theme": {"ground": Color(0.25, 0.18, 0.3), "background": Color(0.09, 0.05, 0.12), "ambient": Color(0.95, 0.8, 0.72), "sun": 1.2},
	},
]

const COUNT := 10
## 스테이지 표에 horde, tsunami가 없을 때 쓰는 한 무리 구성 (main.gd _spawn_horde)
const DEFAULT_HORDE := {"jelly": 10, "pizza": 1, "hotdog": 1}
const DEFAULT_TSUNAMI := {"jelly": 18, "pizza": 3, "hotdog": 2}
## theme이 없는 값에 쓰는 기본 분위기 (main.tscn의 처음 값과 같다)
const DEFAULT_THEME := {"ground": Color(0.2, 0.25, 0.21), "background": Color(0.08, 0.09, 0.15),
		"ambient": Color(0.62, 0.66, 0.82), "ambient_energy": 0.7, "sun": 1.1}
## rule에 쓸 수 있는 이름 (테스트에서 표 검증용)
const RULES := ["first_weapon", "bounce_mult", "knife_first", "type_speed", "wave_break", "start_choice", "text"]
## main.gd가 아는 패턴 이름 (테스트에서 표 검증용)
const PATTERNS := ["cluster", "scatter", "wall", "column", "donut_pack", "fries_line", "popcorn"]


static func get_stage(index: int) -> Dictionary:
	return STAGES[clampi(index, 0, STAGES.size() - 1)]


## 가중치 사전에서 하나를 뽑는다
static func pick(weights: Dictionary, r: float) -> String:
	var total := 0.0
	for k: String in weights:
		total += float(weights[k])
	var x := r * total
	for k: String in weights:
		x -= float(weights[k])
		if x <= 0.0:
			return k
	return weights.keys()[0]


## 스테이지의 덤 떼(tsunami가 false) 또는 쓰나미 한 무리 구성. 적 이름 -> 수
static func horde_group(stage: Dictionary, tsunami: bool) -> Dictionary:
	if tsunami:
		return stage.get("tsunami", DEFAULT_TSUNAMI)
	return stage.get("horde", DEFAULT_HORDE)


## 무리 하나가 웨이브 몫으로 몇 마리분인지 (EnemyTypes.QUOTA)
static func group_quota(group: Dictionary) -> int:
	var total := 0
	for k: String in group:
		total += int(group[k]) * int(EnemyTypes.QUOTA[EnemyTypes.BY_NAME[k]])
	return total


## 스테이지 분위기의 한 값. 스테이지 theme에 없으면 DEFAULT_THEME 값
static func theme_value(stage: Dictionary, key: String) -> Variant:
	return (stage.get("theme", {}) as Dictionary).get(key, DEFAULT_THEME[key])
