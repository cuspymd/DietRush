class_name EnemyTypes
extends RefCounted
## 음식 몬스터 종류별 데이터 표. 인덱스가 곧 종류 ID다.
## 이동 속도는 기준값이며 실제로는 GameTuning.enemy_speed_mult(기본 2.0)와 스테이지 배율이 곱해진다.

enum { JELLY, DONUT, PIZZA, HOTDOG, FRIES, POPCORN, KERNEL }

const COUNT := 7
const NAMES := ["jelly", "donut", "pizza", "hotdog", "fries", "popcorn", "kernel"]
## 이름으로 종류 ID 찾기 (스테이지 표에서 사용)
const BY_NAME := {"jelly": JELLY, "donut": DONUT, "pizza": PIZZA, "hotdog": HOTDOG,
		"fries": FRIES, "popcorn": POPCORN, "kernel": KERNEL}
const HP := [1.0, 1.0, 5.0, 2.0, 2.0, 5.0, 1.0]
## 기준 전진 속도 (m/s). 기본 배율 2.0을 곱하면 젤리는 30m를 약 7.5초에, 핫도그는 약 3초에 주파한다.
const MOVE_SPEED := [2.0, 3.2, 1.4, 5.0, 2.2, 1.6, 2.4]
const RADIUS := [0.35, 0.3, 0.55, 0.32, 0.3, 0.5, 0.2]
const MAX_RADIUS := 0.55
## 메시 중심의 높이
const HEIGHT := [0.28, 0.12, 0.45, 0.22, 0.4, 0.4, 0.16]
## 웨이브 몫을 셀 때 한 마리를 몇 마리분으로 치는지 (main.gd _spawn_pattern, 떼). 튼튼한 적일수록 크다.
## 팝콘 통은 갈라지는 알 4개를 포함해 5마리분이다
const QUOTA := [1, 1, 3, 1, 2, 5, 1]
## 방어선 통과 피해 (기획서 2.2)
const LINE_DAMAGE := [1, 1, 2, 2, 1, 2, 1]
## 처치 시 떠오르는 칼로리 숫자 (연출용, 게임 규칙에는 영향 없음)
const KCAL := [80, 250, 800, 300, 320, 400, 30]
## 처음 정해진 좌우 방향으로 비스듬히 움직이며 벽에 튕기는지. 플레이어에게 닿으면 기절시킨다 (기획서 2.3)
const BOUNCES := [false, true, false, false, false, false, false]
## 좌우로 지그재그하는 속도 (m/s, 0이면 직진). 기본 속도 배율은 곱하지 않는다.
const ZIGZAG := [0.0, 0.0, 0.0, 0.0, 3.2, 0.0, 0.0]
## 등장 직후 제자리에서 번쩍이며 기다리는 시간(초). 돌격형이 달려오기 전 예고.
const WINDUP := [0.0, 0.0, 0.0, 0.7, 0.0, 0.0, 0.0]
## 처치되면 이 종류로 갈라진다 (-1이면 없음)와 그 수
const SPLIT_INTO := [-1, -1, -1, -1, -1, KERNEL, -1]
const SPLIT_COUNT := [0, 0, 0, 0, 0, 4, 0]
## HP가 GameTuning.crumb_hp_ratio 아래로 떨어지는 순간 한 번만 뿌리는 부스러기의 최대 수 (최소는 하나 적다, crumb_pool.gd).
## 맞을수록 몸도 작아진다
const CRUMBS := [0, 0, 3, 0, 0, 0, 0]
## 처치되면 폭탄처럼 터져 주위의 적에게 피해를 주는지 (GameTuning.blast_radius, blast_damage)
const EXPLODES := [false, false, true, false, false, false, false]
## 젤리: 포도색, 도넛: 분홍 글레이즈, 피자: 구운 치즈 주황, 핫도그: 케첩 빨강,
## 감자튀김: 노랑, 팝콘 통: 하늘색 줄무늬 통, 팝콘 알: 크림색
const COLOR := [
	Color(0.62, 0.4, 0.95), Color(1.0, 0.5, 0.72), Color(1.0, 0.6, 0.12), Color(0.92, 0.2, 0.15),
	Color(1.0, 0.88, 0.2), Color(0.35, 0.75, 1.0), Color(1.0, 0.96, 0.78),
]
