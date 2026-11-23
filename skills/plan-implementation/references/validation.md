# 추적 명세와 구조 검증

JSON 명세는 작업 간 연결과 구조를 검증하기 위한 자료다. Markdown의 기술적 설명과 함께 유지하며, 양쪽의 ID·의존성·완료 조건이 일치하는지 내용 검토에서 확인한다. 검증기는 제품 동작이나 설계의 적절성을 판단하지 않는다.

## 필드

- `version`: 3. 새 명세는 3으로 작성한다. 2는 `checks`가 없어 implement-plan이 태스크를 verified로 만들 수 없다는 경고가 붙고, 1은 PRD ID 대조도 하지 않는다.
- `prd.path`: 이 JSON 파일 기준의 PRD 상대 경로 또는 실제 절대 경로.
- `prd.sha256`: 실제 PRD 파일 바이트의 SHA-256. 문서가 바뀌면 의미 변경을 검토한 후 갱신한다.
- `prd.id_prefixes`: PRD가 쓰는 ID 접두어. write-prd 양식은 `["REQ", "AC"]`다. 검증기는 PRD 원문에서 `<접두어>-<영숫자>` 형태의 ID를 모두 찾아 계획과 대조한다. PRD에 ID가 전혀 없을 때만 `[]`로 두며, 이때는 대조를 건너뛰고 경고가 붙는다.
- `prd.out_of_scope`: PRD에 있지만 이번 계획에서 의도적으로 제외한 ID. 비범위·후속 후보 요구사항과 그 수용 기준, 변경 이력에만 남은 삭제된 ID를 적는다. 제외 이유는 Markdown 계획의 범위 항목에 적는다.
- `requirements`: 이번 범위의 요구사항 목록. 각 항목은 `id`와 비어 있지 않은 `acceptance_criteria` ID 배열이다. ID는 기존 PRD 것을 유지하고, 없을 때만 원문 위치를 대응시킨 계획용 ID를 부여한다.
- `tasks`: `id`, `title`, `requirements`, `acceptance_criteria`, `depends_on`, `completion_criteria`, `verification`을 갖는다. version 3은 `checks`도 갖고, 선택 필드 `kind`, `grade`, `touches`를 둘 수 있다. requirements, completion_criteria, verification은 비어 있으면 안 된다. checks는 `kind`가 `ui`일 때만 비어 있을 수 있다.
- `tasks[].kind` (version 3 선택): 그 태스크의 변경 종류다. 검증 수준을 정한다. 기준은 implement-plan의 references/verification.md다.
  - `ui`: 화면·디자인만 바뀐다. `checks`가 비어 있어도 되고, 실행 도구는 근거 없이 verified를 허용한다.
  - `state`: 상태·로직이 바뀐다. 바뀌는 모듈의 테스트 파일과 타입 검사를 적는다.
  - `architecture`: 계층·포트·의존성·스키마가 바뀐다. 아키텍처 검사·lint·타입 검사·관련 테스트를 적는다.
  - 적지 않으면 `architecture`처럼 다룬다. 다른 값은 오류다.
- `tasks[].grade` (version 3 선택): 그 태스크의 구현을 맡길 모델 등급이다. `A`·`B`·`C`·`D` 중 하나이고, `coordinator` 스킬의 등급표가 이 등급을 도구·모델·추론 강도로 바꾼다. 범위와 완료 조건이 정해진 구현은 `C`다. 적지 않으면 `C`로 본다. 등급은 누가 하느냐만 정하므로 바꿔도 검증 근거는 그대로다.
- `tasks[].checks` (version 3 필수): 그 태스크를 verified로 만들기 위해 반드시 통과해야 하는 명령 검사 목록이다. 각 항목은 `label`(소문자·숫자·`.`·`_`·`-`, 태스크 안에서 중복 불가)과 `command`(작업 공간 루트에서 `bash -o pipefail -c`로 실행할 실제 명령)를 갖고, 선택적으로 `cwd`(루트 기준 상대 경로, `..` 불가), `timeout`(1~86400초, 기본 1800), `require_output`(로그에 반드시 나와야 하는 정규식, 예: 테스트 실행 개수)을 둔다. `require_output`에 테스트 개수를 고정하지 않는다(`228 passed` 대신 `[1-9][0-9]* passed`). 고정하면 나중에 테스트가 늘 때 통과한 검사가 실패로 바뀌므로 경고가 붙는다. 실패할 수 없는 명령(`true`, `echo …`, `exit 0` 등)과 실패를 숨기는 명령(`|| true`, `set +e`, `--passWithNoTests` 등)은 오류다. implement-plan의 execution.py는 이 목록만 실행·판정하므로, 검사를 줄이거나 바꾸려면 계획을 고치고 다시 검증한 뒤 sync해야 한다. 전체 테스트와 빌드는 마지막 태스크 하나에만 둔다. 명령이 아닌 확인은 `verification`에 적는다.
- `tasks[].touches` (version 3 선택이지만 항상 적는다): 그 태스크가 만들거나 고칠 작업 공간 기준 경로·glob 목록이다(예: `["src/coupon/**", "test/coupon.test.ts"]`). 비어 있으면 안 되고, `/`로 시작하거나 `..`가 있으면 오류다. 두 가지에 쓰인다.
  - **다시 검증할 범위**: execution.py는 이 범위의 파일 내용이 바뀌었을 때만 그 태스크의 근거를 낡았다고 본다. 그 태스크의 테스트 파일도 넣는다. `touches`가 없으면 작업 공간 어디가 바뀌어도 낡고, 검증기가 경고한다. 마지막 태스크(검사가 있는 다른 태스크가 의존하지 않는 태스크. 전체 테스트·빌드를 여기에 둔다)는 `touches`가 있어도 작업 공간 전체 기준으로 낡는다. 그래서 검증기는 마지막 태스크와 검사가 없는 태스크에는 `touches` 누락을 경고하지 않는다. 전체 테스트·빌드 태스크에는 검사가 있는 다른 태스크를 의존시키지 않는다. 의존시키면 전체 테스트가 범위 판정으로 돌아가, 공용 파일이 바뀌어도 다시 돌지 않을 수 있다(검사가 없는 화면 태스크가 의존하는 것은 괜찮다).
  - **팀 모드의 병렬 구현 판단**: 범위가 겹치지 않는 태스크만 동시에 구현한다. 공용 파일(라우터·의존성 조립·공용 타입·설정·lockfile)을 빠뜨리지 않는다. 모르면 넓게 적는다.
  - 실행 도구가 편집 범위를 강제하지는 않는다. 팀 모드에서는 팀장이 병합 전에 diff로 확인한다.
- 기반/조사 태스크는 기여하는 요구사항에 연결하고 `acceptance_criteria`를 빈 배열로 둘 수 있다. 그 작업 자체의 완료 기준과 검증은 반드시 기록한다. 제품의 AC는 다른 작업이나 통합 작업에 연결되어야 한다.
- 여러 REQ가 하나의 AC를 공유할 수 있다. 해당 AC를 담당하는 작업은 그 AC의 REQ 중 하나 이상과 연결되어야 하며, 모든 범위 내 REQ는 각각 AC를 담당하는 작업으로 커버되어야 한다.
- `blockers`: 없으면 빈 배열. 각 항목은 `id`, `question`, `tasks`(직접 차단하는 TASK ID 배열)다. 검증기는 후속 의존 작업까지 차단 영향을 계산한다. 비차단 질문은 Markdown의 미결정 항목에 적는다.

알 수 없는 필드, 중복 ID·중복 배열 항목, 없는 참조, 누락된 REQ/AC 커버리지, 순환 의존성은 오류다.

version 2 이상에서는 PRD 원문 대조도 오류로 처리한다.

- PRD에 있지만 계획(`requirements`와 그 수용 기준)에도 `out_of_scope`에도 없는 ID.
- 계획에 있지만 PRD에 없는 ID(접두어가 일치하는 경우).
- `out_of_scope`에 있지만 PRD에 없거나, 계획에도 들어간 ID.

제목·완료 조건·검증 항목·차단 질문이 양식 문구(`Replace with`, `REPLACE_WITH`), `TODO`·`TBD`·`FIXME`, `done`·`완료`·`테스트` 같은 무의미한 값이거나 너무 짧으면 오류다. 검증 항목에는 실제 명령·절차와 기대 결과를 적는다. 담당자·기한·실행 상태 등 추가 관리 정보는 기존 프로젝트 도구나 Markdown에 기록한다. 스키마를 임의 확장해 검증을 우회하지 않는다.

## 실행

Claude 개인 스킬의 기본 설치 위치에서 다음처럼 실행한다. 파일 경로에 공백이 있으면 따옴표로 감싼다.

```sh
python3 ~/.claude/skills/plan-implementation/scripts/validate_plan.py docs/plans/feature.tasks.json --plan docs/plans/feature.md
python3 ~/.claude/skills/plan-implementation/scripts/validate_plan.py docs/plans/feature.tasks.json --plan docs/plans/feature.md --require-unblocked
```

출력의 `parallel_groups`는 병렬 구현 후보다. 같은 의존 깊이에 있고, 서로 선행 관계가 없고, 차단되지 않았고, 모두 `touches`를 적었고, 그 범위가 겹치지 않는 태스크 묶음이다. 겹침 판정은 보수적이다. 경로 접두어와 glob 앞부분을 비교하고, `./`·중복 `/`·대소문자 차이는 같은 경로로 본다. `.`이나 앞부분이 없는 glob(`*.ts`, `**`)은 작업 공간 전체와 겹친다. 실제 실행 가능 여부는 implement-plan의 `next_available_tasks`와 함께 본다.

`--plan`을 주면 Markdown 계획과 JSON을 대조한다. JSON의 모든 태스크가 `### TASK-001 — 이름` 형태의 제목으로 Markdown에 있어야 하고, Markdown의 TASK 제목은 모두 JSON에 있어야 한다. 각 태스크 섹션 본문에는 그 태스크의 REQ/AC ID와 선행 태스크 ID가 적혀 있어야 한다. 계획 Markdown이 있으면 항상 `--plan`과 함께 실행한다.

스킬을 다른 위치에서 읽었다면 그 스킬 폴더의 scripts/validate_plan.py를 사용한다. Python 3 표준 라이브러리만 사용하며 파일을 수정하거나 검증 명령을 실행하지 않는다. `checks`의 명령이 실제로 존재하고 올바른 대상을 검사하는지는 저장소에서 직접 확인한다.

- 종료 코드 0: 구조 검사 통과. `warnings`는 건너뛴 대조나 재검증을 늘리는 설정(`touches` 누락, 테스트 개수를 고정한 `require_output`)을 알리므로 고치거나 보고에 적는다. 내용 검토·사용자 승인·실제 테스트 통과를 뜻하지 않는다.
- 종료 코드 1: 파일/형식/해시/참조/그래프/커버리지/PRD 대조/Markdown 대조/빈 내용 오류.
- 종료 코드 2: 구조는 유효하지만 `--require-unblocked` 모드에서 차단 작업이 존재함.

기본 모드는 미결정을 가진 초안도 구조가 유효한지 확인한다. 출력의 `blocked_tasks`와 `currently_available_tasks`는 명세가 모두 미실행이라는 가정하의 정보다. 실행 중인 작업 상태를 자동 추적하지 않으며, 병렬 실행의 안전성을 보장하지 않는다.

검증기 통과를 위해 원문의 요구사항이나 수용 기준을 JSON에서 빼지 않는다. 원문에 없는 ID를 만들어 의미 없는 커버리지를 채우지 않는다. PRD 파일 해시는 파일 변경을 감지할 뿐이고, ID 대조는 ID의 존재만 확인한다. 요구사항의 의미가 태스크에 충실하게 반영되었는지는 직접 검토해야 한다.
