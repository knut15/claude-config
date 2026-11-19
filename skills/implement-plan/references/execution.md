# 실행·실패 처리 절차

## 계획 확인

현재 설치된 plan-implementation의 명세와 CLI를 확인해 사용한다. version 3과 Markdown 계획을 사용하는 기본 설치 예:

```sh
python3 ~/.claude/skills/plan-implementation/scripts/validate_plan.py docs/plans/feature.tasks.json --plan docs/plans/feature.md
python3 ~/.claude/skills/plan-implementation/scripts/validate_plan.py docs/plans/feature.tasks.json --plan docs/plans/feature.md --require-unblocked
```

첫 명령은 미결정이 있는 계획의 구조와 영향 범위를 확인하는 데 사용할 수 있다. 두 번째 명령은 전체 범위를 실행 준비 상태로 다룰 때 사용한다. 실패·warnings의 의미를 설치된 검증기 문서에서 확인한다. 지원하지 않는 옵션을 추정하거나 오류를 숨기지 않는다.

계획 검증은 실행할 테스트를 대신하지 않는다. PRD ID 대조와 Markdown 대조도 요구사항의 의미가 구현에 충실하게 반영되었는지 보장하지 않는다. 태스크별 근거와 원문을 직접 비교한다.

## 실행 기록 도구

[execution.py](../scripts/execution.py)가 실행 상태와 검증 근거를 `<feature-slug>.execution.json`에 기록한다. Python 3 표준 라이브러리만 쓴다. 검사 라벨과 명령은 계획의 `tasks[].checks`에서만 온다. 아래 경로와 라벨은 예시다. 프로젝트 루트에서 실행한다.

```sh
execution() { python3 "$HOME/.claude/skills/implement-plan/scripts/execution.py" "$@"; }
execution_file=docs/plans/feature.execution.json
execution init "$execution_file" --manifest docs/plans/feature.tasks.json --root .
execution status "$execution_file" TASK-001 in_progress
execution run "$execution_file" TASK-001 --label lint
execution run "$execution_file" TASK-001 --label unit
execution run "$execution_file" TASK-001 --label e2e
execution status "$execution_file" TASK-001 verified
execution check "$execution_file"
execution check "$execution_file" --final
execution sync "$execution_file"
```

- **init·sync**: 설치된 plan-implementation 검증기를 실행해 통과한 계획만 받아들인다. 계획이 바뀌었는데 검증을 통과하지 못하면 sync가 거부된다.
- **checks**: 태스크의 필수 검사 목록과 명령은 계획의 `tasks[].checks`다. `require` 명령은 없어졌다. 검사를 추가·제거·변경하려면 계획을 고치고 다시 검증한 뒤 sync한다. 이때 태스크 정의 해시가 바뀌므로 이전 근거는 무효가 된다. sync는 바뀐 검사 목록을 `check_history`에 남긴다. 실패한 검사를 빼서 통과시키면 안 된다.
- **run**: `--label`에 해당하는 계획의 명령을 `bash -o pipefail -c`로 실제로 실행하고 종료 코드, 시각, 작업 디렉터리, 로그 파일(`<기록>.logs/`), 작업 공간 해시, 태스크 정의와 필수 검사 목록 해시를 기록한다. 시간 제한은 계획의 `timeout`(기본 1800초)이고, 시간 초과·실행 불가·`require_output` 불일치·검사 중 작업 공간 변경은 실패다. 자동 수정 검사는 먼저 변경을 끝내고 안정된 코드에서 다시 실행한다. verified였던 태스크의 검사가 실패하면 자동으로 needs_fix가 된다. `--` 뒤에 명령을 붙이면 거부된다. 태스크의 검사가 하나뿐이면 `--label`을 생략할 수 있다.
- **label**: 같은 태스크의 검사 종류(unit, lint, e2e 등)를 구분한다. 라벨마다 최신 실행 결과가 판정 기준이다. 실패한 뒤 다시 통과하면 최신 통과가 기준이 되지만, 실패 이력은 evidence에 그대로 남는다.
- **status verified**: 등록한 모든 필수 라벨에 최신 통과 근거가 있고, 현재 작업 공간·태스크 정의·필수 검사 목록과 같으며, 모든 선행 태스크도 현재 근거로 검증된 경우에만 허용한다. 계획 변경 후에는 먼저 계획 검증과 sync가 필요하다.
- **작업 공간 해시**: git 저장소면 추적 중인 파일과 gitignore되지 않은 새 파일의 실제 내용을 합친 값이다(도구 캐시 폴더 제외). 커밋 ID는 넣지 않으므로 내용이 같으면 커밋해도 근거가 낡지 않는다(태스크마다 커밋하는 흐름). git이 아니면 파일 내용 해시다(`node_modules`, `dist`, `build` 등 제외). 자동 제외는 실행 JSON·그 임시 파일·로그 디렉터리·별도로 해시를 검사하는 태스크 JSON, 그리고 같은 이름의 요약 문서(`<slug>.execution.md`, `<slug>.review.md`, `<slug>.workflow.md`)뿐이다. 기록의 상위 폴더 전체를 제외하지 않는다. 같은 작업 공간의 **다른 실행 기록**(내용이 실제 실행 기록인 `*.execution.json`과 그 임시 파일·로그·요약 문서, 그 기록이 가리키는 태스크 JSON)도 해시에서 자동으로 뺀다. 그래야 한 저장소에서 여러 기능의 워크플로우가 서로의 근거를 낡게 만들지 않는다. 이름만 같은 제품 파일은 빼지 않는다. 이 목록은 `check` 출력의 `sibling_record_paths`에 나온다(제외 정책 `explicit-files-v4`. 저장된 제외 목록이 같은 v3 기록은 그대로 유효하고, `sync`는 표시만 v4로 바꾸며 근거를 지우지 않는다. 더 오래된 폴더 제외 기록만 이관 후 검사를 다시 실행한다). 생성 리포트 때문에 근거가 계속 낡으면 `init --exclude`에 정확한 파일만 지정한다. 폴더는 제외할 수 없다. 제외 목록은 `check` 출력의 `excluded_paths`에 항상 나온다. 제품 소스·테스트·설정·PRD·계획 Markdown을 숨기지 않는다. 요약 문서를 제외해도 그 내용은 별도로 리뷰한다. 환경 변수, 외부 서비스, 데이터베이스 상태 변화와 gitignore된 파일은 해시에 잡히지 않으므로 관련 변화는 직접 재검증한다.
- **sweep**: `execution.py sweep [--root DIR]`. 하루 마감 재검증이다. 작업 공간 아래 모든 실행 기록에서 verified·needs_reverification 태스크의 필수 검사를 의존 순서로 다시 실행하고 통과하면 verified로 되돌린 뒤, 기록마다 `check --final`을 확인한다. 한 번의 sweep 안에서 같은 명령·작업 디렉터리·require_output·작업 공간 해시 조합은 한 번만 실행하고 나머지 기록에는 그 결과를 `reused_from`과 함께 근거로 남긴다(같은 코드에 같은 명령이면 결과가 같다). 검사 중 작업 공간이 바뀐 결과는 재사용하지 않는다. 실패·final 미통과 기록이 있으면 종료 코드 1이다. pending·in_progress 태스크는 건너뛰고 목록으로 보고한다.
- **재검증 범위**: 기능 하나를 바꿀 때는 그 기능 기록의 검사와 전체 테스트만 실행한다. 다른 끝난 기능의 기록이 낡는 것은 하루 마감 sweep에서 처리한다. Stop 가드레일은 진행 중인 기록(in_progress·needs_fix·needs_reverification 태스크가 있거나, 가장 최근 검사를 실행했고 그 검사가 마지막 커밋보다 나중인 기록)만 `--strict-fresh`로 막고, 다른 기록의 낡은 근거는 경고(systemMessage)로만 알린다.
- **check**: 계획과 기록의 태스크 일치, 계획 변경(해시), 상태 값, blocked 사유, verified 태스크의 근거를 검사한다. 낡은 근거는 기본적으로 경고이고 `--strict-fresh`·`--final`에서는 오류다. `--final`은 범위의 모든 태스크가 verified여야 통과한다.
- **sync**: 계획이 바뀌면 새 태스크를 pending으로 추가하고, 정의가 바뀐 verified 태스크를 needs_reverification으로 돌리고, 사라진 태스크는 retired_tasks로 옮긴다. 먼저 계획 검증기로 계획을 다시 검증한다. 태스크 정의가 바뀌면 과거 근거로 다시 verified 처리할 수 없다. 계획 변경 시 필수 라벨 대응도 다시 검토한다. 구버전 기록은 제외 규칙을 현재 방식으로 이관하고 이전 verified를 무효화한다. 이관 후 계획의 checks로 검사를 새로 실행한다. 기록을 삭제하거나 과거 결과를 조작해 호환시키지 않는다.
- 로그에는 명령 출력이 그대로 남으므로 `.logs/`는 저장소에 커밋하지 않는다(.gitignore에 추가). 비밀값을 출력하는 명령은 실행하지 않거나 출력을 가린다.
- Stop 가드레일(`~/.claude/hooks/clean-architecture-guard.sh`)은 현재 작업 폴더 아래에서 24시간 안에 수정된 실행 기록을 `check --strict-fresh`로 검사한다. 현재 훅은 차단 횟수 한도가 있으며 pending 전체 완료도 검사하지 않는다. 따라서 종료가 허용되어도 전체 완료를 뜻하지 않는다. 전체 완료는 별도 `check --final`과 요구사항/수동 검증으로 판단한다.

## 실행 상태

| 상태 | 의미 | 다음 단계 |
| --- | --- | --- |
| pending | 아직 시작하지 않음 | 선행 작업·차단 여부를 확인 |
| in_progress | 구현 또는 검증 중 | 완료 조건을 충족하도록 진행 |
| needs_fix | 구현/테스트/검증 실패 | 원인을 수정하고 필수 검증 재실행 |
| needs_reverification | 코드·계약·환경 변경으로 이전 검증 근거가 낡음 | 영향받는 태스크 검증을 다시 수행 |
| verified | 해당 작업의 현재 결과가 완료 조건·필수 검증을 충족함 | 근거를 남기고 후속 작업 진행 |
| blocked | 외부 결정·권한·환경 없이는 진행할 수 없음 | 필요한 행동을 기록하고 독립 작업 진행 |

미실행 작업의 상태를 verified로 가져오지 않는다. 기존 구현이 이미 요구를 충족한다면 실제 코드와 현재 검증으로 확인한 뒤 불필요한 변경 없이 그 사실을 기록할 수 있다.

의존 작업은 선행 작업의 검증 결과가 현재 코드에서 유효할 때 시작한다. 한 작업의 실패가 다른 작업 전체를 무조건 막는 것은 아니지만, 실패한 인터페이스/산출물을 소비하는 후속 작업은 검증 완료로 처리하지 않는다.

## 검증 명령과 근거

계획의 명령을 실행하기 전에 실제 package scripts, 테스트 설정, 작업 디렉터리, 환경과 데이터 준비를 확인한다. CI나 저장소 문서가 정한 진입점을 재사용하고 임의의 전역 도구나 새 프레임워크를 도입하지 않는다. 파괴적 데이터 조작·외부 게시가 섞인 명령은 해당 권한 범위를 먼저 확인한다.

각 필수 검증은 `execution.py run`으로 실행해 아래 근거가 자동으로 남게 한다. 수동 절차(화면 확인 등)는 Markdown 요약에 같은 항목을 적는다.

- TASK/REQ/AC 또는 검증하는 계약.
- 정확한 명령/수동 절차, 작업 디렉터리, 필요한 환경/fixture.
- 실행 시각과 대상 코드 상태. 커밋이 있으면 커밋, 미커밋 변경이 있으면 그 사실과 관련 diff/파일 상태도 기록.
- 종료 코드와 실제 요약. 테스트라면 실행 개수와 failure/skip/flaky 여부를 확인하고, 정적 검사라면 실제 검사 범위를 확인.
- 로그·리포트·스크린샷 등 재확인할 근거 위치. 민감정보는 저장·전달하지 않도록 정리.
- 실패 시 수정 내용과 재실행 결과. 성공 기록으로 실패 이력을 덮어쓰지 않음.

명령의 stdout에 “passed”가 보이더라도 종료 코드와 실제 실패 요약을 확인한다. 파이프라인·래퍼·병렬 명령이 자식 프로세스 실패를 숨기지 않도록 한다. 0개 테스트도 성공 종료하는 도구는 프로젝트 설정/실행 옵션 또는 결과 검사로 차단한다. 현재 프로젝트에서 사용하는 도구의 동작을 실제로 확인한다.

필수 UI 확인은 캡처를 만들고 화면을 여는 과정까지 포함한다. 그림을 보지 않았거나 핵심 상태를 재현하지 못했다면 미검증으로 기록한다. 테스트 더블을 사용한 검증과 실제 외부 연동 확인은 구분한다.

## 실패 원인별 처리

| 원인 | 처리 |
| --- | --- |
| 제품 동작이 수용 기준과 다름 | 재현을 확인하고 코드 수정, 해당 검사와 회귀 검사 실행 |
| fixture/assertion이 계약과 다름 | 계약 근거를 기록하고 테스트 수정, 실제 결함을 잡는지 확인 |
| 패키지·설정·실행 경로 문제 | 기존 lockfile/도구 기준으로 환경 복구, 동일 검증 재실행 |
| PRD·계획·실제 API가 충돌 | 사실 확인 후 계획을 동기화하고 구조·내용 재검토, 제품 결정이 필요하면 차단 |
| 재시도에 따라 간헐적으로 통과 | 시간·상태·순서·경합·외부 의존 원인 조사, 안정화 후 다시 검증 |
| 외부 접근·권한·사용자 결정 부족 | 해결 가능한 부분 수행, 영향 작업과 필요한 행동을 보고 |
| 작업 전부터 존재한 관련 없는 실패 | 근거로 분리하고 임의의 광범위 수정은 피함. 전체 필수 검증 통과로 보고하지 않음 |

외부 장애가 회복되어 재실행하는 것과 코드 결함을 수정 없이 계속 돌리는 것을 구별한다. timeout을 무조건 늘리거나 실패 검사를 제외하는 방식으로 정상화하지 않는다.

## 범위와 계획 변경

저장소를 확인해 발견한 경로·명령의 작은 오류는 요청 범위 안에서 계획과 실행 기록에 수정한다. 제품 의미, 수용 기준, 데이터 정책, 외부 동작을 바꾸는 결정은 임의로 정하지 않는다. 이미 승인된 결정은 다시 묻지 않는다.

기반 코드 변경으로 이미 verified였던 작업의 검증이 무효화되면 해당 작업과 의존 작업을 다시 확인한다. 상태 갱신은 무효화된 범위에 한정한다. 마지막 코드 변경 후 결과를 기반으로 전체 완료를 판단한다.

execution.py는 계획의 `checks`에 적힌 명령만 실행하며, 명령이 올바른 대상을 검사하는지는 판단하지 않는다. Claude가 실제 프로젝트 명령을 확인해 계획에 적고, 결과가 완료 조건을 충족하는지 판정한다. 스킬 파일을 설치했다는 사실만으로 프로젝트 테스트나 CI가 연결되었다고 보고하지 않는다.
