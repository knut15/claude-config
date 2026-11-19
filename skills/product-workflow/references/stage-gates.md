# 단계 검증과 재개 절차

하위 스킬의 현재 파일과 프로젝트 계약이 상세 기준이다. 이 문서는 산출물을 넘기는 방법과 검증 실패 후의 연결만 정의한다.

## PRD → 계획

write-prd의 문서 검토를 수행한다. 안정적인 REQ/AC, 범위/비범위, 확인된 사실과 가정, 결정되지 않은 정책과 영향 범위를 확인한다. 문서 검토를 이해관계자의 승인으로 기록하지 않는다. 기존 문서를 사용해도 최신 요청과 맞는지 검토한다.

plan-implementation에서 실제 저장소를 조사해 계획 Markdown과 version 3 태스크 명세를 작성한다. 태스크마다 실제 저장소 명령으로 `checks`를 적는다. 비범위 ID에는 실제 제외 이유가 필요하다. 프로젝트 경로·명령·완료 조건·의존성을 구체화하고 정상/실패/경계 동작을 검증에 연결한다. 검증기의 warnings가 있으면 생략된 검사가 무엇인지 확인하고 필요한 직접 검토를 기록한다.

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

태스크의 필수 명령 검사는 계획 단계에서 `checks`로 정해 둔다. 라벨은 예시이며, 작업에 필요한 architecture/design/lint/type/unit/integration/e2e/build 등을 실제 계약에서 정한다. 테스트가 불필요한 문서 작업에 의미 없는 테스트를 만들지 않는다. 대신 필요한 링크·형식 등 실제 검사를 지정하고 의미 검토를 별도 수행한다.

```sh
execution status "$execution_file" TASK-001 in_progress
execution run "$execution_file" TASK-001 --label unit
```

`run <기록> <TASK> --label <계획의 라벨>`로 각 검사를 실행한다. 명령은 계획에서 오며 직접 붙일 수 없다. 테스트 개수와 skip/flaky를 검증하는 프로젝트 결과 검사기를 우선한다. `require_output`을 쓸 경우 실제 해당 테스트 요약에 맞추고 0개/실패 사례를 차단하는지 확인한다. 임의의 “passed” 출력, 테스트 스위트 개수만 있는 줄, 단순 종료 코드로 테스트 실행을 증명하지 않는다.

실패는 재현·원인 수정·같은 검사·영향 회귀 검사 순으로 해결한다. 필수 라벨 전부의 최신 근거, 수동 확인과 완료 조건까지 충족한 후 verified 처리한다. 다음 태스크에서 코드가 바뀌면 앞선 근거도 낡을 수 있다. 후속 태스크를 검증 완료로 올리기 전에 필요한 선행 근거를 갱신한다.

```sh
execution status "$execution_file" TASK-001 verified
execution check "$execution_file"
```

## 구현 → 리뷰 → 최종 판정

개발 단계의 요구사항과 필수 검증이 통과하면 review-implementation을 읽어 리뷰한다. PRD 원문에서 시작해 모든 REQ/AC가 실제 진입점·동작과 테스트에 연결되는지 확인한다. 리뷰에서 검증 누락을 찾으면 필수 검사 목록을 보강하고 계약 변경 이유를 남긴다. 확인된 버그의 수정·회귀 검사도 execution.py로 기록한다. 리뷰용 Markdown에는 근거 번호, 수동 확인, 발견사항과 해결 상태를 남긴다.

리뷰 수정 때문에 코드가 바뀌면 관련 기록을 needs_fix/needs_reverification으로 바꾸고 새 코드에서 검사를 수행한다. 필수 검사 목록을 바꿔야 하면 계획의 `checks`를 고치고 이유를 계획 Markdown에 적은 뒤 다시 검증하고 `sync`한다. 태스크 정의가 바뀌므로 이전 근거는 무효가 되고 필요한 검사를 새로 실행한다. 새 문제를 발견하면 같은 수정·재검증·재리뷰 절차를 반복한다.

최종 코드가 안정되면 필수 검증을 완료하고 의존 순서로 verified 처리한다. 전체 완료 전에:

```sh
python3 "$HOME/.claude/skills/plan-implementation/scripts/validate_plan.py" \
  docs/plans/feature.tasks.json --plan docs/plans/feature.md --require-unblocked
execution check "$execution_file" --final
```

두 명령의 통과, 의미 검토, 필수 수동 확인, 확인된 결함의 수정·재리뷰가 모두 필요하다. 다른 버전의 도구라면 현재 `--help`와 문서를 확인한다. 필수 도구가 없거나 깨졌으면 도구 복구 또는 검증 불가 상태를 명확히 남기며 통과를 꾸미지 않는다.

## 중단 후 재개 및 변경 전파

- workflow.md는 위치 안내다. 실제 PRD·계획·코드·실행 JSON·로그·리뷰와 대조한 뒤 현재 단계를 정한다. 사용자 변경을 보존한다.
- PRD 변경: 제품 의미와 영향 확인 → PRD 재검토 → 계획 업데이트·검증 → 실행 sync → 필수 검사 대응 검토 → 필요한 구현·검증·리뷰.
- 계획 변경: Markdown/JSON 동기화·검증 → 실행 sync → 변경된 태스크/의존성/필수 라벨 확인 → 재검증. sync는 계획 검증 자체를 수행하지 않는다.
- 구버전 execution 기록: sync로 정확한 경로 제외로 이관 → 태스크별 필수 라벨 등록 → 현재 코드에서 새 근거 확보. 이전 이력을 지우거나 verified를 손으로 입력하지 않는다.
- 코드/테스트/설정/lockfile 변경: `check --strict-fresh`와 실제 영향 분석 → 낡은 근거 갱신 → 재리뷰. 해시에 없는 환경 변수·외부 서비스·DB·gitignore된 입력 변경도 직접 고려한다.
- blocked: 필요한 결정/접근 권한/외부 복구와 영향 ID를 기록한다. 독립 작업이 끝나면 부분 완료로 전달한다. 동일 장애를 이유 없이 무한 재시도하지 않는다.
