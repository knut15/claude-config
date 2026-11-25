---
name: product-workflow
description: The development workflow for application code, entered through the coordinator skill, which assigns workers and models - sizes the request, then runs PRD (full or short brief) → implementation plan with task breakdown → development → review, with Sentry error tracking and Clean Architecture/design checks built in. Use automatically, without being named, whenever the user asks to build, implement, add, or change a feature or make a non-trivial code change in an app repository, fix a bug larger than a small fix, set up Sentry, or resume such work. Korean triggers include 기능 구현, 기능 추가, 개발해줘, 만들어줘, PRD부터 개발과 리뷰까지, 전체 개발 워크플로우, 기획부터 구현 완료까지. A plan gate hook blocks source edits until a validated plan has a task in progress. Repair failed gates and revalidate before advancing. Do not expand a PRD-only, plan-only, or review-only request into development.
---

# PRD부터 구현·리뷰까지

기존 스킬을 **write-prd → plan-implementation → implement-plan → review-implementation** 순서로 연결한다. 각 단계의 실제 산출물과 검증 근거를 다음 단계로 전달한다. 단계별 스킬을 복제하거나 새 개발 에이전트를 만들지 않는다. 앱 저장소의 기능 개발은 모두 이 흐름으로 들어온다.

```
요청 ─ 0. 규모 판단 ─┬─ 작은 수정 ── 바로 수정 → 변경 종류에 맞는 검사(화면만 바뀌면 없음) → 보고
                     └─ 기능·큰 수정 ─ 1. PRD(큰 기능: 전체 / 작은 기능: 짧은 brief)
                                       → 2. 계획·태스크 분해(version 3: kind·touches·checks, 검증)
                                       → 3. execution.py init → 태스크 in_progress → 구현 → 그 태스크의 checks → verified
                                       → 4. 리뷰(state·architecture 태스크) → 결함은 3으로 되돌려 수정·재검증
                                       → 5. check --final, 최종 보고
Sentry 연결 요청 = 기능(위 흐름) · Sentry 이슈 조사 = 버그(규모에 따라 작은 수정 또는 위 흐름)
```

## 0. 진입과 규모 판단

- **계획 강제 장치(plan gate)**: 앱 저장소에서 소스 파일 수정은 PreToolUse 훅(`~/.claude/hooks/plan_gate.py`)이 막는다. 통과 조건은 (a) 검증된 계획의 실행 기록에 `in_progress` 태스크가 있거나, (b) git 기준 미커밋 소스 변경이 이 수정 포함 30줄·3파일 이하이고 새 파일이 아닌 작은 수정이다. 문서·PRD·계획 파일은 언제나 수정할 수 있다. 차단되면 우회하지 말고(쉘 명령으로 소스 수정, 변경을 쪼개기, 커밋으로 계수 초기화 금지) 아래 흐름을 밟는다. 사용자만 `<저장소>/.claude/plan-gate.off`로 끌 수 있다.
- **규모 판단**: 다음 중 하나라도 해당하면 큰 기능이다 — 사용자 흐름이 둘 이상의 화면·API에 걸침, 데이터 모델·스키마·마이그레이션 변경, 인증·결제·외부 서비스 연동(Sentry 연결 포함), 제품 정책이 불분명함, 태스크가 5개를 넘을 것으로 예상됨. 큰 기능은 write-prd 전체 절차로 PRD를 쓴다. 그 밖의 기능은 write-prd의 짧은 형식(문제·범위/비범위·REQ·AC·미결정만, `docs/prd/<feature>.md`)으로 brief를 쓴다. brief도 REQ/AC ID를 가져 계획 검증기가 대조한다.
- **검증 수준**: 변경 종류가 검증 수준을 정한다. 화면·디자인만 바뀌면(`ui`) 검증하지 않는다. 상태·로직이 바뀌면(`state`) 관련된 부분만 검증한다. 구조가 바뀌면(`architecture`) 아키텍처 검사까지 한다. 기준은 implement-plan의 [검증 기준](../implement-plan/references/verification.md) 하나이고, 작은 수정과 계획 태스크 모두 이 기준을 쓴다. 사용자가 확인을 요청하면 요청한 범위를 그대로 한다.
- **버그 수정**: 원인을 먼저 찾는다. 수정이 작은 수정 범위면 바로 고친다. 상태·로직 버그면 그 버그를 잡는 회귀 테스트를 함께 쓰고, 화면·디자인만의 문제면 테스트 없이 고친다. 범위를 넘으면 버그 brief(재현 조건·기대 동작을 REQ/AC로)부터 시작한다. Sentry 이슈에서 시작한 버그는 sentry-observability의 조사 절차로 원인을 찾는다.
- **에러 추적**: 저장소가 Sentry를 쓰면(`@sentry/*` 의존성) 새 기능의 예상하지 못한 실패는 `ErrorReporter` 포트로 보고하도록 계획에 넣고, 리뷰에서 개인정보가 보고 컨텍스트에 들어가지 않았는지 본다. Sentry 연결·조사 작업은 sentry-observability를 함께 적용한다.

## 1. 범위와 재개 지점 확인

- 사용자 요청, 대상 저장소 지침, 기존 문서·코드·diff·실행 기록을 확인한다. 이미 있는 PRD나 계획을 새로 덮어쓰지 않는다. 각 산출물의 최신성과 통과 근거를 확인해 처음으로 충족되지 않은 단계부터 이어간다.
- 전체 흐름이 요청되었으면 범위 내 문서 작성, 계획, 구현, 테스트, 결함 수정과 재리뷰를 연속 수행한다. 하위 스킬의 “구현은 요청된 경우만”은 이 요청에서 충족된다. 이미 받은 결정을 단계마다 재승인받지 않는다. 사용자가 중단 지점·리뷰 전용·수정 금지를 지정하면 그 범위를 우선한다.
- 대상 저장소나 핵심 제품 정책이 확인되지 않으면 필요한 정보만 질문하고 독립적으로 가능한 문서 작업을 진행한다. 작업 폴더를 임의의 제품 저장소로 간주하거나 중요한 요구사항을 만들어 구현하지 않는다.
- 아래 설치 스킬을 해당 단계에서 실제로 읽는다. 기본 위치는 `~/.claude/skills/<이름>/SKILL.md`이며, 프로젝트에서 선택한 다른 설치 위치가 있으면 그 위치를 사용한다. 이름만 언급하고 호출·적용했다고 기록하지 않는다.
- **누가 어떤 모델로 하는가**: `coordinator` 스킬이 정한다. 코디네이터(메인 세션)가 작업마다 등급(A~D)을 매기고, 등급표에서 도구(Claude Code·Codex)·모델·추론 강도를 골라 작업자에게 맡긴다. 이 스킬은 단계와 통과 조건만 정한다. 이 스킬은 코디네이터를 거쳐서만 불린다. 훅(`~/.claude/hooks/coordinator_gate.py --entry`)이 코디네이터를 부르지 않은 세션의 호출을 거부한다. 사용자가 "코디네이터 없이 직접"을 고르면 코디네이터가 이 스킬을 불러 세션 모델로 모든 단계를 혼자 한다.
- **가벼운 차선의 예외**: 코디네이터가 작은 요청을 가벼운 차선으로 진행할 때(`coordinator` 스킬 1절)는 아래 도구 질문 중 ponytail·CI·커밋 메시지를 묻지 않고 기록도 남기지 않는다. TypeScript `any` 질문(TypeScript를 쓸 때)과 FSD 질문(프런트엔드가 있을 때, Next.js면 폴더 이름 질문까지)은 가벼운 차선에서도 한다. 둘 다 나중에 바꾸면 이미 쓴 코드를 모두 고쳐야 하기 때문이다. 프로젝트 `CLAUDE.md`는 `## 0`만 적고 원문은 붙이지 않는다. 그 프로젝트가 나중에 전체 절차로 가면 건너뛴 질문을 그때 한다. brief·계획·실행 기록과 plan gate는 가벼운 차선에서도 그대로다.
- **인터뷰 묶는 법**: 아래 도구 질문(ponytail·TypeScript any·FSD·CI·커밋 메시지)과 PRD의 핵심 제품 질문을 함께 묻는다. AskUserQuestion은 한 번에 4개까지다. 기록되지 않은 도구 질문을 첫 호출에 4개까지 묻는다(any·FSD를 먼저 넣는다). 남은 도구 질문과 FSD 뒤의 Next.js 폴더 질문은 다음 호출에서 제품 질문과 함께 묻는다. 4개를 넘는 질문은 그다음 호출로 넘긴다. AskUserQuestion을 쓸 수 없는 환경(비대화형 실행 등)이면 같은 질문을 선택지와 권장안을 붙여 답변 본문에 적고 답을 기다린다. Next.js 폴더 질문은 "FSD를 고르면"이라는 조건을 붙여 함께 적는다. 이때 PRD의 정책이나 뼈대·소스를 먼저 만들지 않는다. 사용자가 "권장대로"라고 답하면 권장 선택지로 기록한다.
- **프로젝트 도구 인터뷰 — ponytail**: 저장소에서 이 흐름을 처음 시작할 때(새 프로젝트든 기존 프로젝트든) 프로젝트 `CLAUDE.md`의 `## 0`에 ponytail 결정이 없으면, PRD 인터뷰 질문과 함께 AskUserQuestion으로 한 번 묻는다. 질문에는 ponytail이 무엇인지(필요한 코드만 쓰고 기존 코드·표준 기능을 먼저 쓰는 규칙, [DietrichGebert/ponytail](https://github.com/DietrichGebert/ponytail), MIT)와 선택지 "사용(이 프로젝트에 플러그인 설치)"·"사용 안 함"을 적는다. 결정이 기록돼 있으면 다시 묻지 않는다.
  - **사용**: 저장소 루트에서 `claude plugin marketplace add DietrichGebert/ponytail --scope project` → `claude plugin install ponytail@ponytail --scope project`로 프로젝트 범위에만 설치한다(사용자 범위·전역 설치 금지). 대화형 확인이 나오면 내용을 사용자에게 보여 주고 승인받는다. 설치 후 `<repo>/.claude/settings.json`에 해당 마켓플레이스·플러그인 항목이 생겼는지 확인하고, ponytail이 `~/.claude/settings.json`의 `statusLine`을 바꾸자고 하면 사용자 확인 없이 수락하지 않는다. 플러그인 훅은 `node`가 필요하다. 설치가 실패하면 원인을 보고하고, implement-plan의 [ponytail 적용 기준](../implement-plan/references/ponytail.md)만으로 진행한다.
  - **기록**: 결과를 프로젝트 `CLAUDE.md`의 `## 0`에 한 줄로 남긴다(예: `ponytail: 사용 — 프로젝트 범위 플러그인, 2026-11-20 설치` 또는 `ponytail: 사용 안 함`). `.claude/settings.json`과 `CLAUDE.md` 변경은 문서·설정 변경으로 커밋하고, 실행 기록이 있는 저장소라면 필수 검사 전에 마친다.
- **프로젝트 도구 인터뷰 — TypeScript `any` (필수 질문)**: TypeScript를 쓰거나 쓸 예정인 저장소에서 프로젝트 `CLAUDE.md`의 `## 0`에 `typescript-any` 결정이 없으면, PRD 인터뷰에서 반드시 AskUserQuestion으로 묻는다. 건너뛰거나 기본값으로 대신 정하지 않는다. 선택지는 "차단 — any 사용 시 lint 오류(권장)"와 "허용"이다. 결정이 기록돼 있으면 다시 묻지 않는다.
  - **차단**: clean-architecture의 [any 차단 ESLint 설정](../clean-architecture/assets/eslint.no-any.mjs)을 루트에 두고 flat config에 펼쳐 넣는다. 앱 tsconfig에 `"strict": true`를 켠다. 그다음 `lint`를 실행해 오류가 실제로 나는지 확인한다. 이미 있는 any 위반은 숨기지 말고 정리 태스크로 계획에 넣는다. 그 태스크가 끝날 때까지 lint 실패는 실패로 보고한다. lint 검사가 태스크 `checks`에 들어 있는지도 확인한다.
  - **기록**: `typescript-any: 차단 — lint 오류(eslint.no-any.mjs), tsconfig strict` 또는 `typescript-any: 허용`을 프로젝트 `CLAUDE.md`의 `## 0`에 남긴다. 설정·`CLAUDE.md` 변경은 필수 검사 전에 커밋한다.
- **프로젝트 도구 인터뷰 — 프런트엔드 아키텍처 FSD (필수 질문)**: 프런트엔드(웹·React Native)가 있거나 만들 예정인 저장소에서 프로젝트 `CLAUDE.md`의 `## 0`에 `fe-architecture` 결정이 없으면, PRD 인터뷰에서 반드시 AskUserQuestion으로 묻는다. any 질문과 같은 호출에 넣고, 건너뛰거나 기본값으로 대신 정하지 않는다. 결정이 기록돼 있으면 다시 묻지 않고, 이미 FSD 구조인 저장소는 묻지 않고 그대로 기록한다.
  - **선택지**: "FSD — Feature-Sliced Design 공식 문서대로, 검사 도구 Steiger로 확인(권장)"과 "클린 아키텍처 기본 계층(`src/domain`·`application`…)"이다.
  - **기존 코드**: 기존 프런트엔드 코드가 FSD가 아니면, FSD를 고를 때 기존 코드를 옮기는 이전 작업이 따로 생긴다는 점을 질문에 적는다.
  - **Next.js 폴더 이름 (FSD를 고르면 한 번 더 묻는다)**: Next.js를 쓰거나 쓸 예정이고 `## 0`에 `fsd-nextjs` 결정이 없으면 다음 AskUserQuestion 호출에서 묻는다. 질문에는 Next.js 라우팅 폴더 `app/`·`pages/`와 FSD 레이어 `app`·`pages`의 이름이 겹친다는 점을 적는다. 선택지는 아래 둘이고, 자세한 배치는 implement-plan의 [FSD 적용 기준](../implement-plan/references/fsd.md) "Next.js" 절에 있다.
    - "FSD 레이어를 `_app`·`_pages`로 바꾸기(권장)": 공식 FSD Next.js 가이드의 방식이다. 라우팅 폴더는 루트에, FSD는 `src/`에 두고, 라우트 파일은 `src/_pages`의 페이지를 re-export만 한다.
    - "FSD 이름 유지, 루트에 빈 라우팅 폴더": `src/app`·`src/pages`를 그대로 쓰고, 쓰지 않는 라우팅 폴더(App Router면 `pages/`, Pages Router면 `app/`)를 루트에 빈 폴더로 둔다. 공식 가이드에 없는 방식이다.
  - **FSD 적용**: 뼈대·검사 연결 태스크에서 [FSD 적용 기준](../implement-plan/references/fsd.md)대로 Steiger를 devDependencies로 설치하고 `arch:check`에 연결한다. 위반 예제가 실제로 실패하는지 직접 실행해 확인한다. 기존 코드의 이전은 별도 계획으로 잡는다.
  - **기록**: `fe-architecture: FSD — 공식 문서(v2.1), Steiger(arch:check)` 또는 `fe-architecture: 클린 아키텍처 계층`을 남긴다. Next.js면 `fsd-nextjs: _app·_pages` 또는 `fsd-nextjs: 이름 유지 — 루트 빈 pages/`(Pages Router면 `app/`)도 남긴다. 설정·`CLAUDE.md` 변경은 필수 검사 전에 커밋한다.
- **프로젝트 도구 인터뷰 — CI**: 프로젝트 `CLAUDE.md`의 `## 0`에 `ci` 결정이 없으면 PRD 인터뷰에서 AskUserQuestion으로 묻는다. 선택지는 "GitHub Actions로 verify 실행(권장)"과 "설정 안 함"이다. GitHub 원격 저장소가 없으면 그 사실을 질문에 적는다. 결정이 기록돼 있으면 다시 묻지 않는다.
  - **GitHub Actions**: [CI 설정 절차](references/ci.md)를 따른다. 순서는 이렇다.
    1. `verify` 스크립트가 없으면 연결한다.
    2. 로컬에서 실행해 결과를 확인한다.
    3. [템플릿](assets/ci/github-verify.yml)을 `.github/workflows/verify.yml`로 복사한다.
    4. 커밋한다.
  - push, 원격 실행 확인, 브랜치 보호의 필수 check 지정은 외부 동작이라 따로 확인을 받는다. 원격 실행 결과를 보기 전에는 "CI 파일 작성"까지만 보고한다.
  - **기록**: `ci: GitHub Actions — .github/workflows/verify.yml (pnpm verify)` 또는 `ci: 없음`을 남긴다. 필수 check로 지정했는지도 함께 적는다.
- **프로젝트 도구 인터뷰 — 커밋 메시지 규칙**: 프로젝트 `CLAUDE.md`의 `## 0`에 `commit-msg` 결정이 없으면 PRD 인터뷰에서 AskUserQuestion으로 묻는다. 선택지는 "강제 — 규칙을 어기면 오류와 함께 커밋 거부(권장)"와 "강제 안 함"이다. 질문에 규칙 요약(`타입: 변경 내용`, 타입 `feat·fix·docs·style·refactor·test·chore`)을 적는다. 결정이 기록돼 있으면 다시 묻지 않는다.
  - **강제**: [커밋 메시지 규칙 강제 절차](references/commit-msg.md)를 따른다. 순서는 이렇다.
    1. [검사기](assets/commit-msg/commit-msg)를 `.githooks/commit-msg`로 설치한다.
    2. `core.hooksPath`를 연결한다(JS 프로젝트는 `prepare` 스크립트로).
    3. 나쁜 메시지는 거부되고 좋은 메시지는 통과하는지 직접 실행해 확인한다.
    4. CI가 있으면 PR 커밋 메시지 검사를 추가한다.
  - 이후 이 프로젝트의 모든 커밋(Claude 커밋 포함)은 이 형식을 따른다. 거부되면 `--no-verify`로 우회하지 않는다.
  - **기록**: `commit-msg: 강제 — .githooks/commit-msg (타입: 변경 내용)` 또는 `commit-msg: 강제 안 함`을 남긴다.
- **프로젝트 `CLAUDE.md`**: 새 프로젝트를 세팅하는 태스크(뼈대 생성·검사 연결)에서 저장소 루트에 짧은 `CLAUDE.md`를 만든다. 그 프로젝트에만 해당하는 사실만 적는다 — 스택과 패키지 매니저, 실제 실행·검사 명령(lint·types·test·arch·build 등), `docs/` 안의 PRD·계획·아키텍처/디자인 계약 위치, 사용자가 정한 프로젝트 고유 규칙. 형식은 Andrej Karpathy 기준을 따른다: 맨 위 `## 0. 이 프로젝트의 규칙`에 위 사실을 적고, `---` 아래에 [multica-ai/andrej-karpathy-skills](https://github.com/multica-ai/andrej-karpathy-skills)의 `CLAUDE.md` 원문(커밋 `2c60614`, 고정 주소 `https://raw.githubusercontent.com/multica-ai/andrej-karpathy-skills/2c60614/CLAUDE.md`)을 출처 한 줄과 함께 그대로 붙인다. 원문은 번역·요약·수정하지 않고, 받아올 수 없으면 그 사실을 보고한다. 전역 `~/.claude/CLAUDE.md`와 스킬에 있는 워크플로우 규칙은 복사하지 않는다. 이미 `CLAUDE.md`나 `AGENTS.md`가 있으면 덮어쓰지 않고 빠졌거나 틀린 사실만 고친다. 명령·경로가 바뀌는 태스크에서 함께 갱신하되, 작업 공간 파일이므로 필수 검사를 실행하기 전에 고친다. 실제로 확인하지 않은 명령을 적지 않는다.
- **팀 모드**: 작업자를 쓰는 진행(코디네이터의 가볍게와 전체 절차)은 [팀 모드](references/team-mode.md) 절차로 실행한다. 작업자는 코디네이터를 부른 세션에서만 띄울 수 있고, 훅이 그 전의 호출을 거부한다. 사용자가 "코디네이터 없이 직접"을 고른 경우에는 작업자를 띄우지 않는다. 메인 세션이 팀장이고, `~/.claude/agents`의 architect·designer(설계와 디자인 동시), implementer(겹치지 않는 태스크를 worktree에서 병렬 구현), reviewer(독립 리뷰)를 띄운다. 단계·통과 조건·근거 규칙은 그대로이고, 공식 근거와 병합은 팀장만 한다.
- 아키텍처는 **clean-architecture**, UI는 **design-quality**를 구현에 함께 적용한다. 토큰·컴포넌트·디자인 계약은 프로젝트별로 결정한다. 계획에 있는 검사를 실행할 수 없으면 통과로 취급하지 않고 한계를 기록한다.

## 2. 산출물과 통과 조건

[단계별 검증과 재개 절차](references/stage-gates.md)를 읽고 현재 도구의 CLI를 사용한다. 기존 파일 경로를 우선하며, 새 작업의 기본 경로는 다음과 같다.

| 단계 | 적용 스킬 | 전달 산출물 | 다음 단계로 가는 조건 |
| --- | --- | --- | --- |
| PRD | write-prd | `docs/prd/<feature>.md` | 범위·REQ/AC·실패 흐름 검토 완료, 진행할 범위의 차단 결정 해소 |
| 계획 | plan-implementation | `docs/plans/<feature>.md`, `<feature>.tasks.json` | PRD 원문·해시·Markdown·커버리지·의존성 구조 검사와 의미 검토 통과 |
| 개발 | implement-plan | 코드·테스트, `<feature>.execution.json`(로그 `.execution.logs/`는 gitignore) | 각 태스크가 그 `kind`에 맞는 검사를 통과(`ui`는 검사 없음) |
| 리뷰 | review-implementation | 수정 코드와 회귀 근거. 확인된 결함이 있을 때만 `<feature>.review.md` | `state`·`architecture` 태스크의 PRD→TASK→실제 동작 대조, 확인된 범위 내 결함 해결과 그 태스크 재검증 |

- 계획은 설치된 version 3 명세를 사용하고, 태스크마다 `kind`(변경 종류)·`touches`(고칠 경로)·`checks`(그 종류에 필요한 실제 명령)를 적는다. 전체 계획을 실행 준비 상태로 표시하기 전에 `validate_plan.py … --plan … --require-unblocked`가 통과해야 한다. 구조 검사만으로 요구사항 의미가 충족됐다고 판단하지 않는다.
- 실행 상태·명령 근거는 기존 `execution.py`로 관리하고 JSON을 손으로 작성·수정하지 않는다. 필수 명령 검사는 계획의 `tasks[].checks`가 정하고 실행 도구는 그 명령만 실행한다. 계획에 없는 검사를 더 돌리지 않는다. 잘못된 대상의 성공 명령은 근거가 아니다.
- 기록은 계획(`.md`, `.tasks.json`)과 실행 기록(`.execution.json`)이면 된다. 실행 기록은 검사마다 최신 근거 하나만 남긴다. `<feature>.execution.md`는 명령 결과로 남지 않는 내용(계획과 달라진 점, 요청받은 수동 확인, 차단)이 있을 때만, `<feature>.review.md`는 확인된 결함이 있을 때만 쓴다. 단계 연결용 문서(workflow.md)는 만들지 않는다. 재개할 때는 실행 기록의 `check` 출력과 계획을 본다.
- 구현 중 새 계획/PRD 변경이 필요하면 해당 문서를 먼저 수정·재검토하고 계획 검증, 실행 기록 `sync`, 필수 검사 대응 검토를 수행한다. 해시만 갱신해서 이전 결과를 재사용하지 않는다.

## 3. 실패 시 돌아갈 단계

| 실패 원인 | 돌아갈 단계와 처리 |
| --- | --- |
| PRD 누락·모순·중요 정책 미정 | write-prd에서 수정·재검토. 사용자 결정이 필요한 범위와 후속 작업은 차단 |
| PRD와 계획 불일치·누락·잘못된 의존성/검증 명령 | plan-implementation에서 근거에 맞게 수정·재검증 후 실행 기록 동기화 |
| 테스트·lint·타입·아키텍처·빌드 실패 | implement-plan에서 원인 수정 → 실패한 검사 재실행 → 그 수정이 닿은 태스크의 검사 |
| 리뷰에서 기능 누락·버그·약한 검증 확인 | 해당 TASK를 needs_fix로 기록 → 구현/회귀 검사 보강 → 그 TASK의 검사 → 고친 부분만 재리뷰 |
| 필수 도구·환경·권한·외부 결정 부재 | 영향받는 TASK와 REQ/AC를 blocked/unverified로 기록하고 필요한 행동을 보고 |

- 수정 없이 같은 검사를 반복해 우연히 통과시키지 않는다. skip/only, 규칙 해제, assertion 약화, 무조건적 snapshot 교체, 요구사항 삭제로 실패를 숨기지 않는다.
- 실패 후 수정이 있었으면 그 수정이 닿은 태스크의 근거만 다시 만든다. 실행 도구는 태스크의 `touches` 범위 파일이 바뀐 경우에만 근거를 낡았다고 본다(`touches`가 없는 태스크와 다른 태스크가 의존하지 않는 마지막 태스크(전체 테스트·빌드)는 작업 공간 전체). 낡지 않은 태스크의 검사를 다시 돌리지 않는다.
- 계획에 있는 검사가 테스트 0개, 미종료 프로세스, skip/flaky로 끝나면 완료가 아니다. 반대로 계획에 없는 검사를 더 돌려 채우지 않는다. 검증하지 않은 것(`ui` 태스크 등)은 검증하지 않았다고 보고한다.
- 외부 요인 없이는 진전할 수 없으면 근거와 다음 행동을 남기고 그 분기를 멈춘다. 가능한 독립 작업은 계속한다. blocked가 남은 전체 흐름을 완료라고 보고하지 않는다.

## 4. 최종 판정과 전달

1. 리뷰 수정까지 끝난 코드 상태에서 계획 검증과 `execution.py check <기록> --final`을 통과시킨다. 전체 흐름에서는 `--scope`로 미완료 태스크를 숨기지 않는다. 사용자 지정 부분 범위라면 그 범위와 남은 태스크를 명시한다.
2. 범위 내 REQ/AC가 실제 도달 가능한 코드에 연결됐는지, 사용자가 요청한 확인이 끝났는지, 확인된 결함이 해결됐는지 확인한다. 실행 JSON의 성공은 이 내용 검토를 대신하지 않는다.
3. 최종 검사 후 제품 코드·테스트·설정이 바뀌면 그 변경이 닿은 태스크만 다시 검증한다. 문서만 바뀌었으면 다시 검증하지 않는다.
4. 최종 답변에 완료 범위, 산출물, 실제 주요 검증과 남은 제한을 짧게 전달한다. 중단/차단이면 현재 단계와 정확한 재개 지점을 남긴다.

**재검증 범위와 커밋**: 기능 하나를 바꾸면 그 변경이 닿은 태스크의 검사만 실행한다. 전체 테스트는 기능이 끝날 때 한 번이다. 같은 내용에서 이미 통과한 명령은 `execution.py`가 다시 실행하지 않는다. 태스크가 verified가 되면 그 태스크의 파일만 커밋한다(메시지에 기능 이름과 TASK ID). 다른 끝난 기능의 기록은 그 기능의 `touches` 파일이 바뀔 때만 낡는다. 낡은 기록은 하루 작업을 마칠 때 `execution.py sweep` 한 번으로 재검증하고 결과를 커밋한다. 보고에서는 sweep이 남아 있으면 그렇다고 적는다.

Stop 훅은 보조 장치다. 현재 훅은 차단 횟수 제한 후 종료를 허용하며 모든 pending 태스크의 완료를 검사하지 않는다. 훅이 종료를 허용했다는 사실은 최종 통과가 아니다. 스킬 설치, 로컬 검증, 원격 CI, 운영 배포를 구분한다. 커밋·푸시·PR 게시·알림·배포는 해당 동작에 대한 기존 사용자 권한 범위에서만 수행한다.
