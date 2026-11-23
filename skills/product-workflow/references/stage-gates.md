# 단계 검증과 재개 절차

하위 스킬의 현재 파일과 프로젝트 계약이 상세 기준이다. 이 문서는 산출물을 넘기는 방법과 검증 실패 후의 연결만 정의한다.

## PRD → 계획

write-prd의 문서 검토를 수행한다. 안정적인 REQ/AC, 범위/비범위, 확인된 사실과 가정, 결정되지 않은 정책과 영향 범위를 확인한다. 문서 검토를 이해관계자의 승인으로 기록하지 않는다. 기존 문서를 사용해도 최신 요청과 맞는지 검토한다.

plan-implementation에서 실제 저장소를 조사해 계획 Markdown과 version 3 태스크 명세를 작성한다. 태스크마다 `kind`와 `touches`를 적고, 그 종류에 필요한 실제 저장소 명령만 `checks`에 적는다(`ui`는 비운다). 비범위 ID에는 실제 제외 이유가 필요하다. 프로젝트 경로·명령·완료 조건·의존성을 구체화한다. 검증기의 warnings는 고치거나 보고에 적는다.

프로젝트 루트에서 아래 경로를 실제 feature 이름으로 바꾸어 실행한다.

```sh
python3 "$HOME/.claude/skills/plan-implementation/scripts/validate_plan.py" \
  docs/plans/feature.tasks.json --plan docs/plans/feature.md --require-unblocked
```

차단 결정이 남아 있으면 전체 준비 완료가 아니다. 기본 모드로 구조를 확인하고 `blocked_tasks` 및 후속 영향 밖의 확정된 독립 작업만 진행할 수 있다. 최종 전체 완료에는 모든 범위 내 차단 해소와 위 검사가 필요하다. 현재 실행 대기열은 계획 검증기의 `currently_available_tasks`가 아니라 실행 기록과 의존성으로 판단한다.

## 계획 → 실행

implement-plan의 [실행 도구 문서](../../implement-plan/references/execution.md)를 읽는다. 명령은 프로젝트 루트에서 실행한다. 처음 기록을 만들 때만 init을 사용한다.

```sh
execution() { python3 "$HOME/.claude/skills/implement-plan/scripts/execution.py" "$@"; }
execution_file=docs/plans/feature.execution.json
execution init "$execution_file" --manifest docs/plans/feature.tasks.json --root .
```

자동 제외는 기록 JSON·그 임시 파일·전용 로그 디렉터리·별도 해시 대조 대상인 태스크 JSON과 같은 이름의 execution.md·review.md·workflow.md다. 소스·테스트·설정·PRD·계획 Markdown은 제외하지 않는다. 생성 리포트나 캡처 때문에 검사 중 해시가 바뀌면 해당 파일만 init의 `--exclude`에 추가한다. 폴더는 제외할 수 없다. 기존 기록의 제외 설정 변경이 필요하면 필요한 도구 보완을 먼저 하고 JSON을 손으로 조작하지 않는다.

태스크의 필수 명령 검사는 계획 단계에서 `kind`에 맞춰 `checks`로 정해 둔다. `ui` 태스크는 검사가 없다. 문서 작업에 의미 없는 테스트를 만들지 않는다.

```sh
execution status "$execution_file" TASK-001 in_progress
execution run "$execution_file" TASK-001 --label unit
```

`run <기록> <TASK> --label <계획의 라벨>`로 각 검사를 실행한다. 명령은 계획에서 오며 직접 붙일 수 없다. 같은 내용에서 이미 통과한 명령은 다시 실행되지 않고 재사용된다. `require_output`을 쓸 경우 실제 테스트 요약에 맞추고 0개를 차단하는지 확인하되, 개수를 고정하지 않는다. 임의의 “passed” 출력이나 단순 종료 코드로 테스트 실행을 증명하지 않는다.

실패는 재현·원인 수정·같은 검사 순으로 해결한다. 계획의 라벨 전부에 최신 통과 근거가 있으면 verified 처리한다(`ui` 태스크는 검사 없이). 근거는 그 태스크의 `touches` 파일이 바뀔 때만 낡는다. 다른 태스크가 의존하지 않는 마지막 태스크(전체 테스트·빌드)는 작업 공간 어디가 바뀌어도 낡는다. 후속 태스크가 선행 태스크의 파일을 고쳤으면 `check`가 알려 주는 그 선행 태스크만 다시 실행한다.

```sh
execution status "$execution_file" TASK-001 verified
execution check "$execution_file"
```

## 구현 → 리뷰 → 최종 판정

개발 단계의 요구사항과 계획의 검사가 통과하면 review-implementation을 읽어 리뷰한다. 리뷰 대상은 `state`·`architecture` 태스크다. `ui` 태스크만 있는 기능은 리뷰하지 않는다. PRD 원문에서 시작해 REQ/AC가 실제 진입점·동작에 연결되는지 확인한다. 확인된 버그의 수정·회귀 검사는 execution.py로 기록한다. 확인된 결함이 있을 때만 리뷰용 Markdown에 발견사항과 해결 상태를 남긴다.

리뷰 수정 때문에 코드가 바뀌면 관련 기록을 needs_fix/needs_reverification으로 바꾸고 새 코드에서 검사를 수행한다. 필수 검사 목록을 바꿔야 하면 계획의 `checks`를 고치고 이유를 계획 Markdown에 적은 뒤 다시 검증하고 `sync`한다. 태스크 정의가 바뀌므로 이전 근거는 무효가 되고 필요한 검사를 새로 실행한다. 새 문제를 발견하면 같은 수정·재검증·재리뷰 절차를 반복한다.

최종 코드가 안정되면 남은 태스크의 검사를 마치고 의존 순서로 verified 처리한다. 전체 완료 전에:

```sh
python3 "$HOME/.claude/skills/plan-implementation/scripts/validate_plan.py" \
  docs/plans/feature.tasks.json --plan docs/plans/feature.md --require-unblocked
execution check "$execution_file" --final
```

두 명령의 통과, 의미 검토, 확인된 결함의 수정이 모두 필요하다. 다른 버전의 도구라면 현재 `--help`와 문서를 확인한다. 필수 도구가 없거나 깨졌으면 도구 복구 또는 검증 불가 상태를 명확히 남기며 통과를 꾸미지 않는다.

## 중단 후 재개 및 변경 전파

- 현재 단계는 실행 기록의 `check` 출력(상태 개수, 낡은 태스크, 다음 가능 태스크)과 실제 PRD·계획·코드를 대조해 정한다. 단계 연결용 문서를 따로 만들지 않는다. 사용자 변경을 보존한다.
- PRD 변경: 제품 의미와 영향 확인 → PRD 재검토 → 계획 업데이트·검증 → 실행 sync → 필수 검사 대응 검토 → 필요한 구현·검증·리뷰.
- 계획 변경: Markdown/JSON 동기화·검증 → 실행 sync → 변경된 태스크/의존성/필수 라벨 확인 → 재검증. sync는 계획 검증 자체를 수행하지 않는다.
- 구버전 execution 기록: sync로 정확한 경로 제외로 이관 → 태스크별 필수 라벨 등록 → 현재 코드에서 새 근거 확보. 이전 이력을 지우거나 verified를 손으로 입력하지 않는다.
- 코드/테스트/설정/lockfile 변경: `check --strict-fresh`가 알려 주는 낡은 태스크만 다시 실행한다. 해시에 없는 환경 변수·외부 서비스·DB·gitignore된 입력이 바뀌었으면 `--no-cache`로 다시 실행한다.
- blocked: 필요한 결정/접근 권한/외부 복구와 영향 ID를 기록한다. 독립 작업이 끝나면 부분 완료로 전달한다. 동일 장애를 이유 없이 무한 재시도하지 않는다.
