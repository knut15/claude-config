# Node.js 백엔드 연결 (Express 포함)

출처: docs.sentry.io/platforms/javascript/guides/node/ 와 /guides/express/ (2026-11 확인). Nest 등 다른 프레임워크와 번들러(Vite 등) 사용 시 공식 문서의 해당 페이지를 확인한다.

## 요건과 패키지

- Node 20.19.0 이상(22는 22.12+, 23은 23.2+).
- 설치: `@sentry/node`. 프로파일링이 필요할 때만 `@sentry/profiling-node`.
- Express는 별도 SDK가 없다. Node SDK의 `expressIntegration`이 라우트·미들웨어 에러를 잡는다. 기본은 3xx·4xx를 보고하지 않는다. 직접 만든 에러 미들웨어에서 보고한다면 `shouldHandleError: false`로 중복을 막는다.

## 구성

`instrument.mjs`(프로젝트 루트, 진입 파일)에서 init하고 앱보다 먼저 불러온다: `node --import ./instrument.mjs dist/main.js`. package.json의 start 스크립트와 Dockerfile·프로세스 매니저 설정도 같이 바꾼다.

```js
// instrument.mjs
import * as Sentry from "@sentry/node";
import { scrubEvent, scrubBreadcrumb } from "./dist/infrastructure/sentry/scrub.js";

Sentry.init({
  dsn: process.env.SENTRY_DSN,
  environment: process.env.APP_ENV,
  sendDefaultPii: false,
  // 설치된 버전에 dataCollection 옵션이 있으면 사용자 정보·요청 본문 수집을 끈다(공식 문서: 기본으로 사용자 식별 정보·HTTP 본문·쿼리를 보낸다).
  tracesSampleRate: process.env.APP_ENV === "production" ? 0.1 : 1.0,
  beforeSend: (event) => scrubEvent(event),
  beforeBreadcrumb: (crumb) => scrubBreadcrumb(crumb),
});
```

소스맵: TypeScript 빌드 결과의 소스맵을 업로드해야 스택이 원본 `.ts`로 보인다. 공식 마법사 `npx @sentry/wizard@latest -i sourcemaps`는 사용자 확인 후에 쓰고, 토큰은 `SENTRY_AUTH_TOKEN` 환경 변수로 CI에서만 주입한다.

컨트롤러·유스케이스는 `ErrorReporter` 포트로 보고하고, 예상된 4xx 실패는 보고하지 않는다.

## 검증

1. 정적 검사, 타입·lint·빌드, 포트·정리 함수 테스트, 에러 미들웨어가 5xx만 보고하는지 테스트.
2. 공식 문서 기준 테스트: 앱 시작 후 `Sentry.captureException(new Error("Sentry Node test"))` 1회(임시 코드), 또는 임시 라우트에서 에러를 던진다.
3. `sentry_issues.py issues --query "Sentry Node test" --period 1h` → `event <ID>`로 원본 파일·줄을 확인하고 임시 코드를 제거한다.
