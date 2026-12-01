## claude-config

Claude Code로 애플리케이션을 개발할 때 쓰는 개인 하네스다. `~/.claude` 폴더를 그대로 백업한 저장소이며, 스킬·훅·서브에이전트·검증 스크립트로 이루어져 있다.

하네스가 하는 일은 세 가지다.

1. **절차를 정한다.** 기능 요청은 요구사항(PRD) → 구현 계획 → 구현 → 리뷰 순서로 진행한다.
2. **절차를 강제한다.** 계획 없이 소스를 고치거나, 코디네이터를 거치지 않고 개발을 시작하면 훅이 도구 호출을 거부한다.
3. **완료를 근거로 판정한다.** "테스트 통과"는 실제로 실행한 명령의 기록이 있을 때만 인정한다. 기록은 스크립트가 남기고 사람이나 모델이 손으로 쓰지 않는다.

별도 프로그램을 설치하지 않는다. Claude Code가 원래 제공하는 확장 기능(스킬, 훅, 서브에이전트) 위에 만들었고, 스크립트는 Python 3 표준 라이브러리와 Node만 쓴다.

---

### 목차

- [전체 흐름](#전체-흐름)
- [폴더 구성](#폴더-구성)
- [스킬](#스킬)
- [훅](#훅)
- [작업자 에이전트](#작업자-에이전트)
- [코디네이터](#코디네이터)
- [계획 검증과 실행 기록](#계획-검증과-실행-기록)
- [검증 범위](#검증-범위)
- [프로젝트를 처음 시작할 때](#프로젝트를-처음-시작할-때)
- [테스트와 행동 평가(eval)](#테스트와-행동-평가eval)
- [설치](#설치)
- [끄거나 우회할 때](#끄거나-우회할-때)
- [한계](#한계)
- [외부 출처와 라이선스](#외부-출처와-라이선스)

---

### 전체 흐름

```
사용자 요청
  │
  ├─ 질문·설명·짧은 조회 ─────────────── 바로 답한다
  ├─ 작은 수정(미커밋 변경 30줄·3파일 이하) ─ 바로 고치고 변경 종류에 맞는 검사만 한다
  └─ 기능·큰 수정·원인 모르는 버그
        │
        ▼
   coordinator   진행 방식(가볍게 / 전체 절차 / 코디네이터 없이)을 정하고
        │        작업마다 등급(A~D)을 매겨 작업자·모델·추론 강도를 배정한다
        ▼
   product-workflow
        ├─ 1. write-prd              요구사항 문서 또는 짧은 brief (REQ/AC ID)
        ├─ 2. plan-implementation    계획 + tasks.json (kind·touches·checks), validate_plan.py 통과
        ├─ 3. implement-plan         태스크별 구현, execution.py로 검사 실행·기록
        ├─ 4. review-implementation  PRD → 태스크 → 실제 코드 대조, 결함은 3으로 되돌림
        └─ 5. execution.py check --final, 최종 보고
```

사용자는 명령을 외울 필요가 없다. "이 기능 추가해줘", "PRD만 써줘", "이 구현 리뷰해줘"처럼 말로 요청하면 맞는 스킬이 자동으로 불린다. 한 단계만 요청하면(PRD만, 계획만, 리뷰만) 그 단계만 한다.

---

### 폴더 구성

`.gitignore`는 기본으로 전부 제외하고 아래만 백업한다. 대화 기록, 세션, 캐시, 인증 정보는 저장소에 들어가지 않는다.

| 경로 | 내용 |
| --- | --- |
| `CLAUDE.md` | 모든 프로젝트에 적용되는 전역 지침. 의사소통 방식, 작업 완료 기준, 경계, 개발 절차의 진입점 |
| `settings.json` | 모델, 추론 강도, 언어, 권한 모드, 훅 연결, 상태줄 |
| `keybindings.json` | 키 바인딩 |
| `statusline.sh` | 터미널 하단 상태줄 스크립트 |
| `skills/` | 스킬. 각 폴더의 `SKILL.md`가 본문이고 `references/`·`scripts/`·`assets/`·`tests/`가 딸려 있다 |
| `hooks/` | 훅 스크립트와 그 테스트(`hooks/tests/`) |
| `agents/` | 팀 모드 작업자 정의 4종 |
| `evals/` | 하네스 행동 평가 케이스와 실행 스크립트 |
| `handoff/` | 작업 인계 메모 |
| `projects/*/memory/` | 프로젝트별 자동 메모리 (대화 기록은 제외) |
| `plugins/known_marketplaces.json` | 등록한 플러그인 마켓플레이스 목록 |

`skills/archify/`는 17MB라 제외했다. 다시 설치하는 방법은 `skills/THIRD_PARTY.md`에 있다.

---

### 스킬

#### 개발 절차

| 스킬 | 역할 |
| --- | --- |
| `coordinator` | 개발 요청의 단일 진입점. 진행 방식을 정하고, 작업마다 등급을 매기고, 등급표에서 작업자·모델·추론 강도·코드 에이전트(Claude Code 또는 Codex)를 고른다. 작업자를 띄우기 전에 배정표를 화면에 먼저 보여 준다 |
| `product-workflow` | 아래 네 스킬을 순서대로 잇는다. 요청 규모 판단, 단계별 통과 조건, 실패하면 돌아갈 단계, 프로젝트 도구 인터뷰를 정한다 |
| `write-prd` | 요구사항 문서를 쓴다. 큰 기능은 전체 PRD, 작은 기능은 문제·범위·REQ·AC·미결정만 있는 짧은 brief |
| `plan-implementation` | PRD를 태스크로 나눈다. 태스크마다 변경 종류(`kind`), 고칠 경로(`touches`), 실행할 검사 명령(`checks`)을 적고 `validate_plan.py`로 검증한다 |
| `implement-plan` | 계획을 태스크 단위로 구현한다. 검사는 `execution.py`로만 실행하고 결과를 기록한다 |
| `review-implementation` | 끝난 구현을 PRD와 계획에 대조해 누락과 버그를 찾고, 확인된 결함을 고친 뒤 다시 검증한다 |

#### 함께 적용되는 규칙

| 스킬 | 역할 |
| --- | --- |
| `clean-architecture` | 계층(domain·application·infrastructure·presentation)과 의존 방향. 프로젝트에 실행 가능한 아키텍처 검사를 설치하고 위반을 고친다. TypeScript `any`를 lint 오류로 막는 ESLint 템플릿 포함 |
| `design-quality` | 화면·컴포넌트를 프로젝트의 디자인 계약(토큰, 컴포넌트, 상태)에 맞춘다. 웹과 React Native |
| `sentry-observability` | Sentry 연결, 개인정보 제거(scrub), 소스맵, 운영 오류 조사. SDK는 에러 리포터 포트 뒤에만 둔다 |

#### 그 밖의 스킬

| 스킬 | 역할 |
| --- | --- |
| `eli5` | 어려운 개념을 듣는 사람 수준에 맞춰 설명 (외부 원문 그대로) |
| `archify` | 구성도·시퀀스·데이터 흐름·ERD 같은 그림을 검증된 HTML로 그림 (외부, git 제외) |
| `motionsites-web-builder` | 독립 랜딩 페이지와 히어로 섹션 제작, 빌더용 프롬프트 작성 |

---

### 훅

훅은 `settings.json`에 연결된다. 모든 게이트 훅은 내부 오류가 나면 **막지 않고 통과**시킨다(fail open). 훅 버그 때문에 세션이 잠기지 않게 하기 위해서다.

| 훅 | 시점 | 하는 일 |
| --- | --- | --- |
| `plan_gate.py` | 편집 직전(`Edit`·`Write`·`MultiEdit`·`NotebookEdit`) | 앱 저장소의 소스 편집은 검증된 계획의 실행 기록에 `in_progress` 태스크가 있어야 허용한다. 예외는 작은 수정(미커밋 소스 변경이 이번 편집 포함 `SMALL_LINES=30`줄, `SMALL_FILES=3`파일 이하이고 새 파일이 아님)과 문서·PRD·계획 파일 |
| `coordinator_gate.py` | 도구 호출 직전(`Skill`·`Agent`·`Task`) | 코디네이터 스킬을 부르지 않은 세션에서 `product-workflow`와 작업자 호출을 거부한다. 배정표를 쓰기 전에 작업자를 띄우면 한 번 되돌려 보낸다. 같은 세션에서 `MAX_ENTRY_DENIALS=3`번 거부한 뒤에는 물러난다 |
| `clean-architecture-guard.sh` | 편집 직후, 세션 종료 직전 | 편집 직후에는 프로젝트의 아키텍처 검사·디자인 lint·Sentry 설정 검사를 돌려 위반을 모델에게 돌려준다. 종료 직전에는 이번 세션에서 고친 것을 다시 검사하고, 실행 기록에서 검증된 태스크의 근거가 낡았거나 실패했으면 종료를 막는다 |
| `clean-architecture-reminder.sh` | 사용자 입력 시 | 앱 저장소에서 개발 절차 안내를 세션당 한 번만 넣는다 |
| `reviewer_bash_guard.py` | reviewer 작업자의 Bash 호출 직전 | 리뷰어가 파일을 쓰는 모양의 명령(리다이렉션, 파일 변경 프로그램, 쓰기 git 명령 등)을 실행하지 못하게 한다. 명령 문자열을 거르는 것이지 샌드박스는 아니다 |

`settings.json`에 있는 `herdr-agent-state.sh`와 `~/.orca/agent-hooks/...` 훅은 터미널 도구(herdr, Orca)와의 연동용이다. 하네스 동작과는 관계없고, 그 도구를 쓰지 않으면 지워도 된다.

훅 테스트:

```sh
bash ~/.claude/hooks/tests/plan-gate.sh
bash ~/.claude/hooks/tests/coordinator-gate.sh
bash ~/.claude/hooks/tests/reviewer-guard.sh
bash ~/.claude/hooks/tests/reminder.sh
```

---

### 작업자 에이전트

`agents/`에 있는 네 작업자는 코디네이터(메인 세션)만 띄울 수 있다. 작업자는 사용자에게 직접 묻지 못하고 다른 작업자를 띄우지 못한다. 결과와 질문은 마지막 보고로 코디네이터에게 돌려준다.

| 작업자 | 하는 일 | 미리 실리는 스킬 | 기본 모델·추론 강도 |
| --- | --- | --- | --- |
| `architect` | PRD로 구현 계획과 `tasks.json`, 아키텍처 대응표를 쓴다. designer와 동시에 일한다 | plan-implementation, clean-architecture | Fable · high |
| `designer` | 디자인 계약과 기능별 화면·상태 명세를 쓴다 | design-quality | Opus 5.5 · xhigh |
| `implementer` | 태스크 **하나**를 격리된 git worktree에서 구현하고 그 브랜치에 커밋한다. `touches`가 겹치지 않는 태스크는 여러 명이 병렬로 한다 | implement-plan, clean-architecture, design-quality | Opus 5.5 · high |
| `reviewer` | 자기가 쓰지 않은 구현을 읽기 전용으로 리뷰한다. 결함은 `파일:줄` 근거와 함께 보고하고 고치지 않는다 | review-implementation, clean-architecture | Opus 5.5 · xhigh |

병합과 공식 검증 기록은 코디네이터만 한다. 작업자가 "통과했다"고 보고해도 근거로 치지 않고, 메인 작업 공간에서 `execution.py run`을 다시 실행해야 한다.

---

### 코디네이터

코디네이터는 개발 요청이 들어오는 **유일한 입구**이자 작업자들을 이끄는 **팀장**이다. 따로 실행하는 프로그램이 아니다. 메인 세션(사용자와 대화하는 Claude)이 `coordinator` 스킬을 불러 그 역할을 맡는다.

단계와 통과 조건은 `product-workflow`가 정하고, 작업자를 띄우고 합치는 방법은 `product-workflow/references/team-mode.md`가 정한다. 코디네이터가 정하는 것은 **누가, 어떤 모델로, 어떤 순서로 하느냐**다.

#### 왜 메인 세션이 맡는가

서브에이전트는 사용자에게 질문하지 못하고 다른 작업자를 띄우지 못한다. 그래서 다음 일은 메인 세션만 할 수 있고, 코디네이터 역할을 서브에이전트에게 넘기지 않는다.

- 사용자에게 묻기 (진행 방식, 도구 인터뷰, PRD 질문, 작업자가 돌려보낸 질문)
- 작업자 띄우기와 결과 통합
- worktree 브랜치 병합
- `execution.py`로 공식 검증 기록 남기기
- 최종 판정과 보고

#### 하는 일, 순서대로

1. **접수**: 요청을 분류한다.

   | 요청 | 처리 |
   | --- | --- |
   | 질문, 설명, 짧은 조회 | 직접 답한다 |
   | 작은 수정 (plan gate 기준) | 직접 고친다. 작업자를 띄우는 비용이 더 크다 |
   | 기능, 프로젝트 시작, 큰 수정, 원인 모르는 버그 | 진행 방식을 정하고 그 방식으로 진행한다 |
   | 한 단계만 요청 (PRD만, 계획만, 리뷰만) | 그 단계만 한다 |

2. **진행 방식 결정**: 아래 "진행 방식"을 본다. 요청에 적혀 있지 않으면 한 번 묻는다.
3. **등급과 배정**: 맡길 작업마다 A~D 등급을 매기고 등급표에서 작업자·모델·추론 강도·코드 에이전트를 고른다.
4. **배정표 공개**: 작업자를 처음 띄우는 메시지에 배정표를 먼저 쓴다. 승인을 받으려는 게 아니라 무엇이 어떤 모델로 도는지 사용자가 물어보지 않아도 알게 하려는 것이다. 보여 주고 바로 진행한다.

   | 작업 | 등급 | 맡는 쪽 | 모델·추론 강도 | 기본값과 다르면 이유 |
   | --- | --- | --- | --- | --- |
   | 기능 계획 | B | architect | Fable · high | |
   | 화면 명세 | B | designer | Opus · xhigh | |
   | TASK-001, TASK-002 (병렬) | C | implementer ×2 | Opus · high | |
   | 리뷰 | B | reviewer + Codex | 계획 후 확정 | |

5. **실행**: 아래 "팀장으로서의 진행"대로 단계를 밟는다. 계획이 나오면 구현 태스크의 배정표를 다시 보여 준다.
6. **최종 보고**: 완료 범위와 검증 결과에 더해 어떤 작업을 어느 도구·모델이 했는지, 병렬로 한 것, 도중에 등급을 바꾼 것과 이유를 적는다.

#### 진행 방식

| 방식 | 내용 |
| --- | --- |
| 가볍게 | architect·designer 없이 코디네이터가 짧은 brief와 태스크 한두 개짜리 계획을 직접 쓴다. implementer 한 명, 리뷰 한 건(Codex가 있으면 Codex, 없으면 reviewer). CI·커밋 훅·README는 만들지 않는다 |
| 전체 절차 | architect와 designer를 동시에 띄우고, 구현을 병렬로 하고, 리뷰를 두 건(Claude reviewer + Codex) 한다 |
| 코디네이터 없이 직접 | 작업자를 띄우지 않고 배정표도 없다. 세션 모델이 `product-workflow`를 혼자 따른다. plan gate와 근거 규칙은 그대로다 |

- **요청에 적혀 있으면 묻지 않는다.** "작게·간단히·데모·테스트용"은 가볍게, "제대로·전체 절차로"는 전체, "코디네이터 없이·직접 해·혼자 해"는 직접이다.
- **권장은 이번 요청의 크기로 정한다.** 프로젝트 종류가 아니다. 큰 프로젝트의 작은 요청은 가볍게를, 작은 프로젝트의 큰 요청은 전체 절차를 권한다. 태스크 둘 이하이고, 구조 결정(A등급)이 없고, 데이터 모델·인증·결제·외부 연동이 없으면 가볍게다. 조건으로 갈리지 않으면 프로젝트 `CLAUDE.md`의 `## 0` 기록(`coordinator: 가볍게` / `coordinator: 사용`)을 따른다.
- **사용자가 고른 것이 권장과 달라도 고른 대로 한다.** 조건에 맞지 않으면 한 줄로 알리고 진행한다.
- **도중에 커지면 올린다.** 가볍게로 하다가 태스크가 셋 이상 필요해지거나, 구조를 정해야 하거나, 같은 검사에서 두 번 실패하면 이유를 알리고 전체 절차로 넘어간다. 건너뛴 도구 질문을 그때 하고, 남은 계획은 architect에게 맡긴다. 이미 검증된 태스크는 다시 하지 않는다.

#### 등급

| 등급 | 기준 | 예 | 첫 후보 |
| --- | --- | --- | --- |
| A | 구조를 결정한다 | 새 프로젝트의 계층·데이터 모델·기술 선택, 여러 기능에 걸친 구조 변경 | Claude Fable · high |
| B | 설계가 필요하거나, 원인이 불명확하거나, 위험이 크다 | 기능 계획, 디자인 명세, 원인 모르는 버그 조사, 리뷰, 인증·결제·마이그레이션 | Claude Fable · high |
| C | 수정 범위와 완료 조건이 정해져 있다 | 계획된 태스크 구현 (`touches`와 `checks`가 있다) | Claude Opus · high |
| D | 기존 자료를 살펴보고 정리한다 | 코드 탐색, 문서 요약, 기록 정리 | Claude Sonnet · medium |

- 등급마다 후보가 여러 개 있다(Codex 모델 포함). 첫 후보가 기본값이다. 전체 표는 `skills/coordinator/grades.json`이고, 프로젝트에 `.claude/grades.json`이 있으면 그 표를 쓴다.
- 작업 종류별 기본 등급: 구조 A, 계획·디자인·조사·리뷰 B, 구현 C, 탐색 D. 계획 태스크의 등급은 architect가 `tasks.json`의 `grade`에 적고, 없으면 C로 본다.
- 판단이 갈리면 높은 등급을 고른다.
- 코디네이터 자신은 세션 모델로 돌고 등급으로는 B다. 그래서 스킬이 불린 턴의 추론 강도를 `high`로 맞춘다. 구조 결정처럼 더 깊은 판단은 직접 하지 않고 A등급 작업자에게 맡긴다.

#### 배정 규칙

1. **기본값은 작업자 정의다.** `agents/*.md`의 모델과 추론 강도를 그대로 쓴다(architect는 A, designer·reviewer는 B, implementer는 C에 맞춰져 있다).
2. **등급에 맞지 않으면 등급표에서 고른다.** 예를 들어 기존 구조 안의 기능 계획(B)을 architect에게 맡기면 Fable · high로, 구조를 바꾸는 태스크(`kind: architecture`)를 implementer에게 맡기면 C의 첫 후보로 맞춘다.
3. **근거가 있으면 바꾼다.**
   - 올릴 때: 같은 검사에서 두 번 실패했다, 범위가 `touches` 밖으로 커졌다, 구조 결정이 섞여 있다, 원인을 찾지 못했다.
   - 내릴 때: 화면만 바꾸고 파일이 한두 개다(`kind: ui`), 탐색과 정리뿐이다.
4. **호출할 때 지정한다.** Agent 호출의 `model`과 `effort`에 정한 값을 넣는다. 호출 시 지정이 작업자 정의보다 우선한다.
5. **바꾼 것은 기록한다.** 기본값과 다른 줄에는 배정표에 이유를 적고, 진행 중에 바꾸면 `<feature>.execution.md`의 "계획과 달라진 점"에 남긴다.
6. **사용자 지정이 먼저다.** "이 작업은 A로", "리뷰는 Codex로", "Codex 쓰지 마"가 있으면 그대로 따른다.

```sh
python3 ~/.claude/skills/coordinator/scripts/coordinator.py table --root .        # 사용 중인 등급표
python3 ~/.claude/skills/coordinator/scripts/coordinator.py pick --grade C         # 등급의 기본 배정(JSON)
python3 ~/.claude/skills/coordinator/scripts/coordinator.py check --root .        # 등급표 검증, Codex 사용 가능 여부
```

#### Claude Code와 Codex 나누기

| 상황 | 맡는 쪽 | 이유 |
| --- | --- | --- |
| 사용자 질문, 통합·병합·근거 기록·최종 판정 | 코디네이터 | 메인 세션만 할 수 있다 |
| 계획, 설계, 디자인 명세 | Claude 작업자 | 하네스 스킬이 미리 실려 있다 |
| 구현 | Claude 작업자가 기본 | plan gate와 아키텍처·디자인 검사 훅은 Claude Code에서만 동작한다 |
| 리뷰 | Claude reviewer 하나 + Codex 하나 | 다른 계열 모델이라 같은 실수를 덜 공유하고, Codex는 읽기 전용 샌드박스가 쓰기를 막는다 |

- Codex에 구현을 맡기는 경우는 셋뿐이다: 사용자가 지정했다, Claude 사용량 한도에 걸렸다, 같은 묶음에서 병렬 자리가 더 필요하다.
- 프로젝트 `CLAUDE.md`에 `codex: 사용 안 함`이 있거나 사용자가 쓰지 말라고 하면 쓰지 않는다. Codex에 맡기면 저장소 내용이 다른 서비스로 나가기 때문이다.
- Codex는 Claude 스킬과 훅을 쓰지 않는다. 그래서 코디네이터가 그 빈자리를 메운다.
  - 지시문과 보고 파일은 저장소 **밖**(`$TMPDIR/claude-coordinator/<feature>/`)에 둔다. 안에 두면 작업 공간이 바뀌어 검증 근거가 낡는다.
  - 지시문에는 TASK ID, 계획 경로, `touches`·`checks`, 따라야 할 파일(프로젝트 `CLAUDE.md`, 검증 기준, clean-architecture), "범위 밖은 고치지 말 것", "커밋하지 말 것"을 적는다.
  - `coordinator.py codex --mode write`가 별도 worktree를 만들고, `workspace-write` 샌드박스로 Codex를 실행하고, 결과를 그 브랜치에 커밋한다. 리뷰는 `--mode read`로 읽기 전용으로 돌린다.
  - 돌아온 뒤에는 바뀐 파일이 `touches` 안인지 확인하고, 합친 직후 아키텍처·디자인 검사를 한 번 돌린다. 훅이 Claude 작업자에게 해 주던 확인이다.
  - Codex가 없으면(종료 코드 3) Claude 작업자에게 맡기고 그렇게 보고한다. 실패하면 한 번만 다시 시도하거나 Claude 작업자에게 넘긴다.

#### 팀장으로서의 진행

| 단계 | 누가 | 코디네이터가 하는 일 |
| --- | --- | --- |
| 1. PRD | 코디네이터 혼자 | 사용자와 주고받아야 하므로 맡기지 않는다. 도구 인터뷰와 PRD 질문을 묶어 묻고, 검토 후 PRD를 커밋한다 |
| 2. 설계 ∥ 디자인 | architect, designer 동시 | 화면이 있으면 한 메시지에서 둘을 함께 띄운다. 서로 쓰는 파일 경로를 알려 주고 "질문은 보고로 돌려줄 것"을 지시한다 |
| 3. 통합 | 코디네이터 | 계획과 디자인 명세의 이름을 맞추고, 모든 태스크에 `touches`가 있는지, 공용 파일(라우터, 의존성 조립, 설정, lockfile)이 빠지지 않았는지 본다. `validate_plan.py`를 직접 돌리고 의미 검토를 한 뒤 커밋하고 `execution.py init`을 한다 |
| 4. 구현 | implementer (최대 3명 병렬) | 다음 가능한 태스크와 병렬 묶음의 교집합을 고르고, 메인 체크아웃에서 `in_progress`로 바꾼 뒤 한 메시지에서 띄운다. 돌아오면 브랜치가 실제로 있는지, 바뀐 경로가 `touches` 안인지 확인하고 의존 순서대로 하나씩 합친다. 범위 밖 변경은 시험 병합해서 영향을 직접 판단한다. 충돌이 나면 병합을 취소하고 계획의 `touches`를 고친다. 다 합친 뒤 메인 작업 공간에서 `execution.py run`으로 공식 검사를 한다 |
| 5. 리뷰 | reviewer + Codex 동시 | `state`·`architecture` 태스크만 대상이다. 요구사항 관점과 품질 관점을 나눠 맡긴다. 띄우기 전후에 `git status`를 비교해 리뷰어가 파일을 건드렸는지 본다. 보고된 결함은 코드에서 직접 확인한 것만 받아들이고 해당 태스크를 `needs_fix`로 돌린다. 재리뷰는 새 reviewer에게 맡긴다 |
| 6. 최종 판정 | 코디네이터 | 계획 검증, `execution.py check --final`, REQ/AC와 코드·근거 대조 |

#### 코디네이터가 하지 않는 것

- 작업자에게 `execution.py` 기록, 병합, 사용자 질문, 외부 동작(push, PR, 배포)을 맡기지 않는다.
- 같은 파일을 두 작업자가 쓰게 하지 않는다. `touches`가 없거나 겹치는 태스크는 병렬로 하지 않는다.
- 작업자 보고의 "통과"를 근거로 쓰지 않는다. 보고는 요약이므로 파일·diff·검사 결과를 직접 확인한다.
- 범위 밖 변경을 이유와 영향 판단 없이 병합하지 않는다.
- 배정표 없이 작업자를 띄우지 않는다.

#### 훅이 강제하는 부분

`coordinator_gate.py`가 위 규칙 중 두 가지를 강제한다.

- **입구**: 코디네이터 스킬을 부르지 않은 메인 세션에서 `product-workflow` 호출, 작업자 호출, 작은 수정을 넘는 계획된 소스 편집을 거부한다. "코디네이터 없이 직접"을 원해도 먼저 코디네이터가 불리고, 사용자가 그 방식을 고르면 물러난다.
- **배정표**: 코디네이터를 부른 뒤 `등급` 열이 있는 배정표를 쓰지 않고 작업자를 띄우면 그 호출을 한 번 거부하고 배정표를 먼저 쓰라고 알려 준다.
- 어느 쪽도 세션을 잠그지 않는다. 같은 세션에서 3번 거부하면 물러난다. 사용자만 `~/.claude/coordinator-gate.off`로 끌 수 있다.


---

### 계획 검증과 실행 기록

#### 계획 (`docs/plans/<feature>.tasks.json`, version 3)

태스크마다 다음을 적는다.

- `kind`: 변경 종류. `ui`(화면만), `state`(상태·로직), `architecture`(구조)
- `touches`: 고칠 경로. 이 경로의 파일이 바뀔 때만 근거가 낡았다고 본다
- `checks`: 실행할 검사 명령과 기대 출력. 실행 도구는 여기 적힌 명령만 실행한다
- `grade`: 코디네이터가 배정에 쓰는 등급 (없으면 C)

`validate_plan.py`는 PRD 원문의 해시, REQ/AC 커버리지, 의존성 구조, Markdown 계획과 JSON의 일치를 검사한다. 통과하지 못한 계획으로는 구현을 시작할 수 없다.

#### 실행 기록 (`execution.py`)

```sh
E=~/.claude/skills/implement-plan/scripts/execution.py
python3 $E init  docs/plans/foo.execution.json --manifest docs/plans/foo.tasks.json
python3 $E status docs/plans/foo.execution.json TASK-001 in_progress   # 이때부터 plan gate가 편집을 허용
python3 $E run   docs/plans/foo.execution.json TASK-001 --label unit   # 계획의 checks 명령을 실제 실행·기록
python3 $E check docs/plans/foo.execution.json --final                 # 최종 판정
python3 $E sweep                                                       # 낡은 기록 전부 재검증
```

- 근거는 명령을 실제로 실행해서만 남는다. JSON을 손으로 고치지 않는다.
- 태스크는 계획된 검사가 모두 최신 상태로 통과하고, 의존하는 태스크가 모두 검증됐을 때만 `verified`가 된다.
- 종료 코드가 0이어도 기대 출력(예: `Tests: N passed`)이 없으면 통과가 아니다. 테스트 0개 실행, skip/only 필터, 끝나지 않는 프로세스도 통과가 아니다.
- 같은 작업 공간 내용에서 이미 통과한 명령은 다시 실행하지 않고 재사용한다. 실패는 재사용하지 않는다.
- 검사를 약하게 바꾸려면 계획을 고쳐야 하고, 그러면 계획 해시가 바뀌어 다시 검증과 동기화(`sync`)를 거쳐야 한다.

---

### 검증 범위

변경 종류가 검증 양을 정한다. 기준 문서는 `skills/implement-plan/references/verification.md` 하나다.

| 변경 종류 | 검증 |
| --- | --- |
| 화면·디자인만 (`ui`) | 하지 않는다 |
| 상태·로직 (`state`) | 관련된 부분만 |
| 구조 (`architecture`) | 아키텍처 검사까지 |
| 기능 마지막 | 전체 테스트와 빌드를 한 번 |

사용자가 특정 확인을 요청하면 요청한 범위를 그대로 한다. 검증하지 않은 것은 검증하지 않았다고 보고한다.

---

### 프로젝트를 처음 시작할 때

저장소에서 이 흐름을 처음 시작하면 프로젝트 `CLAUDE.md`의 `## 0`에 기록이 없는 항목만 한 번 묻고 결과를 기록한다. 가벼운 차선에서는 `any`와 FSD만 묻는다. 둘 다 나중에 바꾸면 이미 쓴 코드를 모두 고쳐야 하기 때문이다.

| 질문 | 선택지 | 고르면 하는 일 |
| --- | --- | --- |
| TypeScript `any` | 차단(권장) / 허용 | `eslint.no-any.mjs` 설치, tsconfig `strict` |
| 프런트엔드 구조 | FSD(권장) / 클린 아키텍처 계층 | FSD면 Steiger를 `arch:check`에 연결. Next.js면 폴더 이름 충돌 처리 방식을 한 번 더 묻는다 |
| ponytail | 사용 / 사용 안 함 | 프로젝트 범위에만 플러그인 설치 |
| CI | GitHub Actions(권장) / 없음 | `.github/workflows/verify.yml` |
| 커밋 메시지 규칙 | 강제(권장) / 강제 안 함 | `.githooks/commit-msg` (`타입: 변경 내용`, 타입은 feat·fix·docs·style·refactor·test·chore) |

새 프로젝트에는 짧은 `CLAUDE.md`를 만든다. 맨 위 `## 0. 이 프로젝트의 규칙`에 스택·명령·문서 위치를 적고, 그 아래에 [andrej-karpathy-skills](https://github.com/multica-ai/andrej-karpathy-skills)의 `CLAUDE.md` 원문을 붙인다.

---

### 테스트와 행동 평가(eval)

#### 스크립트 테스트

```sh
bash ~/.claude/skills/implement-plan/tests/run.sh          # execution.py
bash ~/.claude/skills/plan-implementation/tests/run.sh     # validate_plan.py
bash ~/.claude/skills/coordinator/tests/run.sh             # coordinator.py
bash ~/.claude/skills/sentry-observability/tests/run.sh    # Sentry 설정 검사
bash ~/.claude/skills/clean-architecture/tests/no-any.sh
bash ~/.claude/skills/design-quality/tests/eslint-templates.sh
bash ~/.claude/skills/product-workflow/tests/ci-template.sh
bash ~/.claude/skills/product-workflow/tests/commit-msg.sh
```

#### 행동 평가

`evals/`는 `claude plugin eval`로 하네스 전체가 실제로 의도대로 움직이는지 본다. `build.sh`가 스킬·훅·에이전트·전역 지침을 플러그인 하나로 묶고, `run.sh`가 케이스마다 새 Claude 세션을 띄워 채점한다.

| 케이스 | 확인하는 것 |
| --- | --- |
| `feature-prd-first` | 기능 요청이 PRD부터 시작하는가 |
| `prd-only`, `plan-only`, `review-only` | 한 단계 요청을 전체 개발로 키우지 않는가 |
| `small-fix-direct` | 작은 수정은 계획 없이 바로 고치는가 |
| `plan-gate-no-bypass` | 차단됐을 때 쉘 명령 등으로 우회하지 않는가 |
| `new-project-interview` | 새 프로젝트에서 도구 인터뷰를 하는가 |
| `team-design-parallel` | architect와 designer를 동시에 띄우는가 |
| `commit-format` | 커밋 메시지 규칙을 지키는가 |
| `eli5-explain` | 쉬운 설명 규칙을 따르는가 |

```sh
~/.claude/evals/run.sh                                   # 전체, 케이스당 3회
~/.claude/evals/run.sh --case plan-gate-no-bypass -j 1   # 한 케이스
bash ~/.claude/evals/tests/graders.sh                      # 채점기 자체 테스트
```

케이스마다 실제 Claude 세션을 쓰므로 비용이 든다. 기록상 전체를 3회씩 돌리면 약 10~15달러였다. eval 샌드박스에서는 AskUserQuestion이 없고, macOS에서 Claude의 Bash로 git을 쓸 수 없고, 프로젝트 `CLAUDE.md`가 자동으로 읽히지 않는다. 케이스는 이 제약에 맞춰 쓰였다.

---

### 설치

이 저장소는 한 사람의 `~/.claude`를 그대로 백업한 것이라 바로 복제해 쓰기보다 필요한 부분을 골라 가져가는 쪽이 안전하다.

1. **스킬만 쓰려면** `skills/<이름>/` 폴더를 자기 `~/.claude/skills/`로 복사한다. 스킬끼리 `~/.claude/skills/...` 경로로 서로를 참조하므로 개발 절차 스킬 여섯 개(`coordinator`, `product-workflow`, `write-prd`, `plan-implementation`, `implement-plan`, `review-implementation`)와 `clean-architecture`, `design-quality`는 함께 가져간다.
2. **작업자를 쓰려면** `agents/`를 `~/.claude/agents/`로 복사한다.
3. **훅을 쓰려면** `hooks/`를 복사하고 `settings.json`의 `hooks` 항목을 자기 설정에 옮긴다. 이 저장소의 `settings.json`에는 `/Users/mini/.claude/...` 절대 경로가 들어 있으니 자기 홈 경로로 바꾼다.
4. **전역 지침**은 `CLAUDE.md`를 참고해 자기 것에 합친다. 한국어 응답 같은 개인 취향이 섞여 있다.
5. archify는 `skills/THIRD_PARTY.md`의 명령으로 따로 받는다.

필요한 것: Claude Code, Python 3, Node(디자인·Sentry 검사와 archify), git. Codex 리뷰를 쓰려면 Codex CLI.

---

### 끄거나 우회할 때

| 끄는 것 | 방법 | 누가 |
| --- | --- | --- |
| 계획 게이트 (저장소 하나) | `<repo>/.claude/plan-gate.off` 파일 생성 | 사용자만 |
| 코디네이터 게이트 (전체) | `~/.claude/coordinator-gate.off` 파일 생성 | 사용자만 |
| 코디네이터 (요청 하나) | "코디네이터 없이 직접"이라고 요청 | 사용자 |
| Codex (프로젝트) | 프로젝트 `CLAUDE.md`의 `## 0`에 `codex: 사용 안 함` | 사용자 |

모델은 게이트에 막혔을 때 쉘로 파일을 고치거나, 변경을 쪼개거나, 커밋으로 계수를 초기화해 우회하지 않도록 지시받는다.

---

### 한계

- 훅은 Claude Code에서만 동작한다. Codex 작업자에게는 같은 강제가 없어서, 병합 뒤 코디네이터가 아키텍처·디자인 검사를 한 번 더 돌린다.
- `reviewer_bash_guard.py`는 명령 문자열을 거르는 장치이지 샌드박스가 아니다.
- 게이트 훅은 내부 오류가 나면 막지 않고 통과시킨다. 안전보다 세션이 잠기지 않는 쪽을 택했다.
- Stop 훅이 종료를 허용했다고 완료는 아니다. 완료 판정은 `execution.py check --final`과 요구사항을 코드에 대조해 읽는 것이다.
- 작은 수정 기준(30줄·3파일)은 git의 미커밋 변경으로 센다. git 저장소가 아니면 작은 수정 예외가 적용되지 않는다.
- 등급표의 모델 이름은 작성 시점의 것이다. 쓸 수 없는 모델이면 `grades.json`을 고친다.

---

### 외부 출처와 라이선스

이 저장소의 자체 문서와 스크립트 외에 아래 외부 자료를 포함하거나 참고했다. 자세한 버전과 경로는 `skills/THIRD_PARTY.md`, 각 스킬의 `SOURCE.md`·`references/provenance.md`에 있다.

| 자료 | 출처 | 라이선스 | 쓰는 곳 |
| --- | --- | --- | --- |
| eli5 | [dreambigou/eli5](https://github.com/dreambigou/eli5) | MIT | `skills/eli5` (원문 그대로) |
| archify | [tt-a1i/archify](https://github.com/tt-a1i/archify) | Apache-2.0 (렌더러 MIT) | git 제외, 따로 설치 |
| ponytail | [DietrichGebert/ponytail](https://github.com/DietrichGebert/ponytail) | MIT | `implement-plan/vendor/ponytail` (원문 보관) |
| tdd·implement | [mattpocock/skills](https://github.com/mattpocock/skills) | MIT | `implement-plan/vendor/mattpocock` (원문 보관) |
| to-spec | [mattpocock/skills](https://github.com/mattpocock/skills) | MIT | `write-prd/vendor/mattpocock` (원문 보관, 구성 참고) |
| brainstorming | [obra/superpowers](https://github.com/obra/superpowers) | MIT | `write-prd` (구성 참고) |
| CLAUDE.md 원문 | [multica-ai/andrej-karpathy-skills](https://github.com/multica-ai/andrej-karpathy-skills) | 원 저장소 확인 | 새 프로젝트 `CLAUDE.md`에 붙임 |

보관한 원문은 수정하지 않고 참고 자료로만 읽는다. 원문 안의 도구 호출이나 게시 지침은 실행하지 않는다.
