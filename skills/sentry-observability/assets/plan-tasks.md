# Sentry 연결 태스크 분해 예시

plan-implementation이 version 3 계획을 만들 때 참고하는 기본 분해다. 실제 런타임·경로·명령은 저장소를 확인해 바꾼다. `checks`의 명령은 예시이며 프로젝트의 실제 스크립트를 쓴다.

| 태스크 | 내용 | 선행 | checks 예시 |
| --- | --- | --- | --- |
| TASK-001 에러 보고 포트 | `ErrorReporter` 포트, 테스트 더블, 유스케이스 한 곳에 주입 | 없음 | `unit`: 포트 사용 유스케이스 테스트 / `arch`: `node scripts/check-architecture.mjs` |
| TASK-002 정리 함수 | `scrubEvent`·`scrubBreadcrumb`와 단위 테스트(이메일·토큰·쿠키·본문 제거, 내부 ID 유지) | 없음 | `unit`: scrub 테스트 (`require_output`으로 실행 개수 확인) |
| TASK-003 SDK 어댑터·초기화 | 런타임별 진입 파일 init, 루트 래핑, 어댑터 주입, DSN env, `sendDefaultPii: false` | 001, 002 | `sentry-guard`: `node ~/.claude/skills/sentry-observability/scripts/check-sentry-setup.mjs --root .` / `types` / `build` |
| TASK-004 소스맵·디버그 심볼 | 빌드 플러그인·CI 비밀값 `SENTRY_AUTH_TOKEN`·gitignore | 003 | `build`: 프로덕션 빌드 / `sentry-guard` |
| TASK-005 도착 확인 | 개발 DSN으로 테스트 에러 → Sentry 도착·원본 파일 줄 확인 → 임시 코드 제거 | 003, 004 | 명령 검사: `sentry-guard`, `build`. 도착 확인은 `verification`에 수동 절차로 적고 실행 기록 Markdown에 결과를 남긴다 |

PRD(또는 짧은 요구사항 문서)에는 최소한 다음 REQ/AC를 둔다: 처리되지 않은 에러가 보고된다(런타임별), 개인정보가 전송되지 않는다, 스택 트레이스가 원본 코드로 보인다, 도메인 코드가 SDK를 모른다, 비밀값이 저장소에 없다.
