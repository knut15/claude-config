# Next.js / React 웹 연결

출처: docs.sentry.io/platforms/javascript/guides/nextjs/manual-setup/ (2026-11 확인, App Router·Turbopack 기준). Pages Router·Webpack·Cloudflare는 공식 문서의 별도 페이지를 확인한다. Next.js가 아닌 React 단독 앱은 `@sentry/react` 가이드를 확인하고 같은 규칙(포트·PII·DSN env)을 적용한다.

## 요건과 패키지

- Next.js 14 이상, Node.js 20.19.0 이상. `onRequestError`는 `@sentry/nextjs` 8.28.0 이상과 Next.js 15가 필요하다.
- 설치: 프로젝트 패키지 매니저로 `@sentry/nextjs`.

## 구성 파일

| 파일 | 내용 |
| --- | --- |
| `next.config.ts` | `import { withSentryConfig } from "@sentry/nextjs/config"` 로 감싼다. `org`, `project`, `silent: !process.env.CI`, 소스맵 업로드용 `authToken: process.env.SENTRY_AUTH_TOKEN`, `widenClientFileUpload: true` |
| `instrumentation-client.ts` | 브라우저 init. `export const onRouterTransitionStart = Sentry.captureRouterTransitionStart;` |
| `sentry.server.config.ts` | 서버 init |
| `sentry.edge.config.ts` | 엣지 init |
| `instrumentation.ts` | `register()`에서 `process.env.NEXT_RUNTIME`에 따라 server/edge 설정을 동적 import. `export const onRequestError = Sentry.captureRequestError;` |
| `app/global-error.tsx` | `"use client"`, `useEffect`에서 `Sentry.captureException(error)` |

`SENTRY_AUTH_TOKEN`은 CI 비밀값과 로컬 `.env.local`(gitignore)에만 둔다.

## init (세 파일 공통 규칙)

```ts
import * as Sentry from "@sentry/nextjs";
import { scrubEvent, scrubBreadcrumb } from "@/infrastructure/sentry/scrub";

Sentry.init({
  dsn: process.env.NEXT_PUBLIC_SENTRY_DSN,                       // 서버 전용이면 SENTRY_DSN
  environment: process.env.NEXT_PUBLIC_APP_ENV,
  sendDefaultPii: false,
  tracesSampleRate: process.env.NODE_ENV === "development" ? 1.0 : 0.1,
  beforeSend: (event) => scrubEvent(event),
  beforeBreadcrumb: (crumb) => scrubBreadcrumb(crumb),
});
```

브라우저 리플레이를 쓰면 `Sentry.replayIntegration({ maskAllText: true, blockAllMedia: true })`로 시작하고 샘플링(`replaysSessionSampleRate`, `replaysOnErrorSampleRate`)을 사용자와 정한다. 광고 차단기 우회용 `tunnel`은 서버 경로가 생기므로 계획에 넣고 결정한다.

서버 액션·라우트 핸들러·유스케이스는 `ErrorReporter` 포트로 보고한다. `@sentry/nextjs` import는 위 진입 파일과 어댑터에만 둔다.

## 검증

1. 정적 검사, 타입·lint·`next build`(소스맵 업로드 경고 확인), 포트·정리 함수 단위 테스트.
2. 공식 문서 기준 테스트: 클릭 시 `throw new Error("Sentry Test Error")`하는 임시 버튼. 브라우저 개발자 도구 콘솔에서 던진 에러는 잡히지 않는다. 서버 쪽은 임시 라우트 핸들러에서 에러를 던져 확인한다.
3. `sentry_issues.py issues --query "Sentry Test Error" --period 1h` → `event <ID>`로 클라이언트·서버 이벤트 각각이 원본 파일·줄로 보이는지 확인한다. 확인 후 임시 코드를 제거하고 다시 빌드한다.
