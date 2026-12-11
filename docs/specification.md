# agentic-factorio-lab 스펙

| 항목 | 값 |
| --- | --- |
| 문서명 | agentic-factorio-lab specification |
| 작성자 | hwanyu365 + Claude Code |
| 작성일 / 최종 수정일 | 2026-12-05 / 2026-12-07 |

- **프로젝트:** Factorio Space Age 메가시티 설계 도우미 — AI agent와 함께 설계하고, AI agent로 개발 (Spec-Driven + TDD agentic workflow)
- **목적 (Why):**
  - 목표는 Factorio Space Age 에서 메가시티를 지으며 업적 88개(기본 59 + Space Age 29)를 모두 따는 것이다.
  - 메가시티 작업량의 대부분은 반복되는 블록 설계·배치·철도 연결이다 → 이 반복을 모드가 맡으면 플레이어는 무엇을 얼마나 만들지만 정하면 된다.
  - 시간·제작 제한 업적(There is no spoon, Lazy bastard 등)은 메가시티와 양립하지 않는다 → 챌린지 회차와 메가시티 회차로 나누고, 이 모드는 메가시티 회차를 돕는다.
  - 범위는 나우비스 게임 첫 시작(손 채굴)부터 메가시티까지의 진행이다 → 어떻게 발전해 갈지 모르는 것이 가장 큰 어려움이라, 평소 안내는 모드가 판정하고 갈림길 상담은 Claude 가 한다 (저장소 소유자, 2026-12-07). 다른 행성은 그 뒤다.
  - 모드를 켠 세이브의 업적은 Steam 이 아니라 게임 내(모드) 업적 목록에 기록된다 → 저장소 소유자가 받아들인 전제다.

## 유스케이스

| UC | 목표 | 우선순위 | 근거 | 스펙 |
| --- | --- | --- | --- | --- |
| UC1 | 격자를 정하고 블록 테두리 철도를 깐다 | P1 | 시티블록 확장의 뼈대다. 이것만으로도 손 설계 블록을 끼워 넣을 수 있다 | `spec_build.md` |
| UC2 | 레시피·목표량으로 채굴·생산 블록 청사진을 만들어 배치한다 | P1 | 설계 부담을 없애는 핵심 가치다 | `spec_build.md` |
| UC3 | 건설 로봇 전에 유령과 재료 목록으로 손 배치한다 | P2 | 초반에도 UC2 를 쓰게 한다 | `spec_build.md` |
| UC4 | 기술 해금 뒤 기존 블록 업그레이드를 제안받는다 | P2 | 블록을 다시 설계하지 않게 한다 | `spec_build.md` |
| UC5 | 다른 행성(불카누스·풀고라·글레바)에서 행성 제약이 반영된 블록을 받는다. 아킬로와 글레바의 상하는 품목은 #5 | P2 | 행성 4곳의 Space Age 업적 진행에 필요하다 | `spec_build.md` |
| UC7 | 목표 MW 로 행성 낮밤에 맞춘 태양광·축전지 전력 블록과 열차로 연료·물을 받는 원자력 블록을 배치한다 | P2 | 생산 블록이 쓰는 전력을 같은 격자에서 채운다 | `spec_power.md` |
| UC6 | Claude 가 공장 상태로 만든 작업 지시서를 허용 동작으로만 실행한다 | P3 | UC1~UC5 의 동작을 외부 판단으로 묶는다. UC1~UC5 없이는 실행할 동작이 없다 | `spec_directive.md` |
| UC8 | 나우비스 진행 단계와 다음 목표(연구·생산량)를 모드 창에서 본다 | P1 | 처음부터 어떻게 발전할지 안내하는 핵심 가치다 | `spec_progress.md` |
| UC9 | 갈림길에서 지난번 뒤 달라진 것만 내보내 Claude 에게 적은 토큰으로 상담한다 | P1 | 평소 안내(UC8)가 답하지 못하는 설계 판단을 돕는다 | `spec_consult.md`, `guide_consult.md` |
| UC10 | 게임 시작 직후 자원·목표량으로 버너 채굴·제련 청사진을 받아 광맥 위에 놓는다 | P1 | 손 채굴 다음 첫 배치를 계산 없이 하게 한다 (UC8 1단계) | `spec_early.md` |
| UC11 | 목표 MW 로 해양 펌프·보일러·증기 기관 청사진을 받아 물가에 놓는다 | P1 | 첫 전력을 비율 계산 없이 짓게 한다 (UC8 1·2단계) | `spec_steam.md` |
| UC12 | 분당 운반량과 거리로 물류 로봇·로보포트 수를 계산한다 | P1 | 물류 로봇망을 감이 아닌 수로 키우게 한다 (UC8 5단계 이후) | `spec_robots.md` |
| UC13 | 과학 팩 목표로 메인버스 재료량·벨트 수·생산 라인 기계 수를 계산한다 | P1 | 메인버스를 감이 아닌 수로 설계하게 한다 (UC8 3단계) | `spec_bus.md` |
| UC14 | 화학 과학 팩 목표로 정유소·화학 공장 수와 원유·물 양을 계산한다 | P1 | 첫 정유 설비를 설계하게 한다 (UC8 4단계) | `spec_bus.md` |
| UC15 | 과학 팩 5종 목표로 레시피별 분당 양·기계 수를 보고 그 줄에서 블록 탭 양식을 채운다 | P1 | 메가시티에 지을 블록을 감이 아닌 수로 고르게 한다 (UC8 7·8단계) | `spec_bus.md` |
| UC16 | 단계마다 공개 청사진을 지형에 맞춰 놓아 전초기지 → 성벽 두른 고가 도시 → 생산 구역으로 키운다 | P1 | 같은 도시를 반복하지 않고 처음 시작부터 메가시티까지 키우게 한다 (UC8 6~8단계) | `spec_city.md` |

## 작업 기준 색인

| 작업 | 스펙 위치 |
| --- | --- |
| 격자 크기·원점을 바꾼다 | `spec_build.md` §3 FR#1, §6.1 |
| 메가시티 창·선택 도구 용도·블록 비우기를 바꾼다 | `spec_build.md` §3 FR#21·FR#22, §5, §6.7 |
| 선택 도구 끌기 중 미리 보기를 바꾼다 | `spec_build.md` §3 FR#48, §6.1 미리 보기 모델, D#176·D#177·D#179 |
| 철도·교차로·신호 생성을 고친다 | `spec_build.md` §3 FR#3, §6.2 |
| 생산량 계산·진척 판정을 고친다 | `spec_build.md` §3 FR#4·FR#5, §6.3 |
| 블록 내부 생성 틀을 바꾼다 | `spec_build.md` §4.2, §6.4 |
| 정거장 이름·열차 일정을 바꾼다 | `spec_build.md` §3 FR#7, §6.5 |
| 행성별 규칙을 바꾼다 | `spec_build.md` §3 FR#12·FR#13, §6.4 행성별 예약, §6.6 |
| 상태 내보내기·지시서 형식을 바꾼다 | `spec_directive.md` §4 |
| 전력 블록 계산·틀을 바꾼다 | `spec_power.md` §3 FR#23·FR#24·FR#41·FR#42, §6 |
| 진행 단계·목표·안내 문구를 바꾼다 | `spec_progress.md` §4.1, §6 |
| 상담 파일·상담 절차를 바꾼다 | `spec_consult.md` §4·§6, `guide_consult.md` |
| 초반 버너 채굴·제련 계산·배치를 바꾼다 | `spec_early.md` §3 FR#29·FR#30, §6 |
| 증기 전력 계산·배치를 바꾼다 | `spec_steam.md` §3 FR#31·FR#32, §4.1, §6 |
| 물류 로봇 계획 계산을 바꾼다 | `spec_robots.md` §3 FR#33·FR#34, §4.1, §6 |
| 메인버스 계획 계산을 바꾼다 | `spec_bus.md` §3 FR#35·FR#36, §4, §6 |
| 공개 청사진 목록·조각 정보를 바꾼다 | `spec_city.md` §3 FR#52, §4, §6.1 |
| 석유 계획 계산을 바꾼다 | `spec_bus.md` §3 FR#37·FR#38, §4, §6 |
| 메가시티 계획 계산·화면을 바꾼다 | `spec_bus.md` §3 FR#43·FR#44, §4, §5 |
| 지시서 허용 동작·승인 규칙을 바꾼다 | `spec_directive.md` §3 FR#19·FR#20, §6.1 |

## 공통 제약

여러 기능에 걸친 제약과 기능 사이 모순은 여기에 모은다.

- `NFR#1` 세이브 독립 — 모드는 배치되는 건물·타일과 인벤토리에 남는 아이템을 정의하지 않는다. 배치물은 모두 기본 게임과 Space Age 의 것이다 [요구사항]
  - 근거: 모드를 끄고 세이브를 불러와도 공장이 그대로 남아야 한다.
  - 예외: 블록 선택용 `selection-tool` 은 `only-in-cursor`·`spawnable` 플래그를 가진 커서 전용으로만 정의한다 → 단축 버튼이나 모드 창 버튼으로 커서에만 생기고 인벤토리·공장에 남지 않는다.
  - 모드 상태(`storage`)는 모드를 끄면 사라져도 되는 계획 정보만 담는다.
- `NFR#2` 업적 비차단 — 모드는 콘솔 명령·치트 모드처럼 업적을 막는 경로를 쓰지 않는다 [요구사항]
  - 근거: 콘솔 명령과 치트는 그 세이브의 업적을 영구히 막는다. 되돌릴 수 없다.
  - 검사는 허용 목록이다.
    - 모드 코드(`mod/`)가 읽는 전역은 아래 두 목록뿐이다. 목록 밖 전역은 luacheck 가 막는다 → `.luacheckrc` 의 `mod/` 설정이 이 목록과 같아야 한다.
      - Lua 표준: `assert`, `collectgarbage`, `error`, `getmetatable`, `ipairs`, `math`, `next`, `pairs`, `pcall`, `require`, `select`, `setmetatable`, `string`, `table`, `tonumber`, `tostring`, `type`, `xpcall`
      - 게임: `data`, `defines`, `game`, `helpers`, `localised_print`, `log`, `mods`, `prototypes`, `rendering`, `script`, `serpent`, `settings`, `storage`, `table_size`
      - `commands`(콘솔 명령 등록), `rcon`, `remote` 는 목록에 없다.
      - 전역 테이블에 닿는 표준 전역(`_G`, `_ENV`, `package`, `debug`, `load`, `loadstring`, `dofile`, `loadfile`, `rawget`, `rawset`)도 목록에 없다 → `_ENV.commands`, `package.loaded._G.remote` 처럼 목록을 우회하지 못한다.
    - `require` 는 `mod/` 안 모듈 파일을 가리키는 문자열 리터럴로만 부른다 (`require("core.block")` → `mod/core/block.lua`) → `require("_G")` 나 `require` 를 값으로 넘기는 우회를 막는다.
    - `game`·`helpers` 는 멤버 접근(`game.x`, `game:x`)으로만 쓰고, 그 멤버는 아래 목록 안에 있어야 한다 → 별칭(`local g = game`)·인자 전달·`game[name]` 으로 목록을 우회하지 못한다.
      - `game`: `get_player`, `get_surface`, `players`, `surfaces`, `forces`, `tick`, `create_inventory`, `train_manager`
        - `train_manager` 는 정거장 조회(`get_train_stops`)에 쓴다 (`spec_build.md` FR#7 적재 정거장 닫기). 메서드는 열차·정거장 조회와 경로 질의뿐이고, 2.1.25 `runtime-api.json` 의 설명에 업적·치트 관련 서술이 없다.
        - `create_inventory` 는 유령 배치에 쓸 청사진을 담는 스크립트 인벤토리를 만든다 (`spec_build.md` FR#8 (a)). 콘솔 명령·치트·에디터 경로가 아니고, 2.1.25 `runtime-api.json` 의 설명에 업적·치트 관련 서술이 없다.
      - `helpers`: `write_file`, `recv_udp`, `json_to_table`, `table_to_json`, `create_profiler`
    - 목록을 늘릴 때는 그 전역·멤버가 업적을 막지 않는지 API 문서로 확인하고 이 목록을 고친다.
      - `collectgarbage` 는 배치 작업 틱의 GC 단계에 쓴다 (`spec_build.md` D#173). 2.1.25 문서(`auxiliary/libraries.html`)가 막는 표준 모듈(`loadfile`·`dofile`·`coroutine`·`io`·`os`)에 없고, Lua 메모리 관리라 콘솔 명령·치트 경로가 아니다.
  - 막지 못하는 범위: 다른 객체의 멤버(`LuaControl.cheat_mode`, `game.players[1]` 이 돌려준 객체의 멤버 등)와 이벤트 핸들러가 받은 객체는 이 검사가 보지 못한다 → 리뷰에서 본다.
  - 모드가 요구하는 게임 실행 옵션도 이 제약을 따른다 → `spec_directive.md` NFR#8.
- `NFR#3` 대상 버전 — Factorio 2.1.25 + Space Age(`space-age`, `quality`, `elevated-rails`) 를 대상으로 한다 [요구사항]
  - 근거: 저장소 소유자의 설치본이 2.1.25(build 88022, win64, steam, space-age)다. API 확인은 그 설치본에 들어 있는 `doc-html/runtime-api.json`·`prototype-api.json`(application_version 2.1.25)으로 한다.
  - `mod/info.json` 의 `factorio_version` 은 `2.1`, 의존성은 `space-age` 다.
  - 모드 목록의 이름·설명은 en·ko `[mod-name]`·`[mod-description]` 로 두고, `info.json` 의 `title`·`description` 은 en 값과 같다 → 로캘이 없는 언어는 info.json 값을 보인다 (TC#552).
- `NFR#18` 게임 이름 — 한국어 화면 문구의 설비·품목·유체 이름은 지역화 참조(`__ENTITY__`·`__ITEM__`·`__FLUID__`)로 쓰고, 기술 이름은 작은따옴표 안에 게임 기술 이름 그대로 쓴다 [요구사항]
  - 근거: 글자로 쓴 이름은 게임 이름과 어긋난다(`연구실` ↔ 게임 `연구소`). 참조는 게임이 언어마다 채운다. 기술 이름에는 참조 매크로가 없다.
  - 검사: 게임 2.1.25 ko 이름 목록(`test/fixtures/game_names_ko.lua`, 설치본 `data/*/locale/ko/*.cfg` 에서 뽑음)과 대조한다. 참조 매크로와 작은따옴표 안을 뺀 글자에 설비·품목·유체 이름이 없어야 하고, 작은따옴표 안은 기술 이름이나 참조 하나여야 한다.
  - 대조에서 빼는 이름: 한 글자 이름(`물`·`돌`·`벽`·`황` 등)과 일반 낱말로 쓰이는 `과학`·`철도`·`증기`·`절벽`·`매립`·`타일`·`용암`·`나무`·`다리`·`선택 도구`·`청사진` → 단계 이름·안내의 일반 낱말과 겹친다.
  - 막지 못하는 범위: 게임 이름이 아닌 낱말로 쓴 설비 이름(`연구실` 처럼 목록에 없는 말), 영어 문구(소문자 일반명사·복수형으로 문장에 섞여 낱말 대조가 일반 낱말과 겹친다), 작은따옴표 밖에 쓴 기술 이름, 위 제외 이름 → 리뷰에서 본다. 게임 버전이 바뀌면 목록을 다시 뽑는다.

## 제외 범위

- 업적 지킴이·진행판 (R1·R2) → 별도 스펙
- 우주 플랫폼 설계 → 행성이 아니라 격자 개념이 맞지 않는다
- 열차·차량 자체의 생산·투입 → 플레이어가 직접 배치한다
- 멀티플레이 → 1인 플레이만 검증한다
- 태양광·축전지·원자력 밖의 전력 블록(지열·번개)과 풀고라·아킬로 전력 블록 → 행성 전용이거나 피뢰침이 필요해 블록 틀이 다르다. 태양광·축전지·원자력 블록은 `spec_power.md`
- 모듈·비컨 → 모듈 넣기 경로가 건물 업그레이드(`order_upgrade`)와 달라 별도 스펙으로 다룬다
- 유체 재료 1종 + 고체 재료 0종·1종 → 고체, 유체 1종 → 유체 1종, 유체 2종 → 고체·유체 1종, 고체 2종 + 유체 1종 → 고체·유체 1종 밖의 유체 레시피 블록(정유·고급 정유·암모니아 용액 분리 등) → 그 밖의 유체 결과·유체 재료 2종 + 고체 재료는 #102, 주조기 등 유체 모서리 기계가 아닌 기계는 #107 로 다룬다(유체 변 기계의 유체 재료 1종 → 고체 1종은 `spec_build.md` D#71, 유체 변 출력 기계의 고체 재료 1·2종 → 유체 1종(용해)은 D#72, 유체 변 넣는 기계의 고체 1종 + 유체 1종 → 고체 1종은 D#73). 유체 재료 1종 + 고체 재료 0종·1종 → 고체, 유체 1종 → 유체 1종, 유체 2종 → 고체·유체 1종, 고체 2종 + 유체 1종 → 고체·유체 1종 화학 공장 블록은 `spec_build.md` D#64·D#65·D#66·D#67·D#68·D#69·D#70
