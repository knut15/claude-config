# React Native / Expo 연결

출처: docs.sentry.io/platforms/react-native/guides/expo/ (2026-11 확인). 설치된 버전이 다르면 공식 문서를 다시 확인한다.

## 요건과 패키지

- Expo SDK 50 이상: `@sentry/react-native`. Expo SDK 49 이하의 `sentry-expo`는 더 이상 쓰지 않는다.
- 설치: `npx expo install @sentry/react-native` (프로젝트의 패키지 매니저 규칙을 따른다).
- 마법사 `npx @sentry/wizard@latest -i reactNative`는 metro·app.json·Gradle·Xcode·`.env.local`·`sentry.properties`를 수정하고 토큰을 저장한다. 사용자 확인 후에만 실행하고, 실행 뒤 토큰 파일이 gitignore되었는지와 생성된 init이 아래 규칙을 지키는지 고친다.

## 구성 파일

| 파일 | 내용 |
| --- | --- |
| `app.json` / `app.config.(js|ts)` | `plugins`에 `["@sentry/react-native/expo", { "url": "https://sentry.io/", "project": "...", "organization": "..." }]`, 또는 `withSentry(config, {...})` |
| `metro.config.js` | `const { getSentryExpoConfig } = require("@sentry/react-native/metro"); const config = getSentryExpoConfig(__dirname);` |
| `app/_layout.tsx`(Expo Router 루트) | `Sentry.init({...})` 후 `export default Sentry.wrap(RootLayout)` |
| `.env.local`(gitignore) | `SENTRY_AUTH_TOKEN=...` — 로컬 소스맵 업로드용 |
| EAS 비밀값 | `eas env:set --name SENTRY_AUTH_TOKEN --value ... --visibility sensitive` (사용자가 실행) |

## init (이 스킬 규칙 반영)

```tsx
import * as Sentry from "@sentry/react-native";
import { scrubEvent, scrubBreadcrumb } from "@/infrastructure/sentry/scrub";

Sentry.init({
  dsn: process.env.EXPO_PUBLIC_SENTRY_DSN,          // 하드코딩 금지
  environment: process.env.EXPO_PUBLIC_APP_ENV,
  sendDefaultPii: false,                             // 공식 예시는 true — 따르지 않는다
  tracesSampleRate: __DEV__ ? 1.0 : 0.1,
  beforeSend: (event) => scrubEvent(event),
  beforeBreadcrumb: (crumb) => scrubBreadcrumb(crumb),
  // 리플레이·피드백·프로파일링은 필요할 때만 추가. 리플레이는 mobileReplayIntegration({ maskAllText: true, maskAllImages: true, maskAllVectors: true })로 시작한다.
});
export default Sentry.wrap(RootLayout);
```

어댑터(`SentryErrorReporter`)를 만들어 앱 의존성 주입 지점에서 포트로 넘긴다. 화면·훅·유스케이스는 `Sentry`를 직접 호출하지 않는다.

## 검증

1. 정적 검사, 타입 검사, Jest(포트·정리 함수 테스트).
2. 공식 문서 기준 테스트 에러는 **Release 빌드**에서 `Sentry.captureException(new Error("First error"))`로 보낸다(개발 빌드에서는 심볼·소스맵 확인이 불완전하다). 임시 버튼이나 개발 메뉴에서 호출하고 확인 후 제거한다.
3. `sentry_issues.py issues --query "First error" --period 1h`로 도착을 찾고 `event <ID>`에서 in-app 프레임이 원본 `.tsx` 파일·줄로 보이는지 확인한다. 난독화된 번들 경로만 보이면 소스맵 업로드(토큰·플러그인 설정)를 고친다.
4. iOS·Android 각각 확인했는지 기록한다. 한쪽만 했으면 다른 쪽은 미검증이다.
