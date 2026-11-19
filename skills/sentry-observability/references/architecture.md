# Sentry와 클린 아키텍처

## 원칙

에러 보고는 바깥 세계(외부 서비스)다. 도메인과 유스케이스는 "에러를 보고한다"는 **포트**만 알고, Sentry SDK는 인프라 계층의 **어댑터**가 감싼다. SDK 초기화는 런타임 진입 파일에서만 한다.

| 위치 | 하는 일 | `@sentry/*` import |
| --- | --- | --- |
| domain | 도메인 에러 타입 정의(`class OutOfStockError extends DomainError`) | 금지 |
| application | `ErrorReporter` 포트 정의, 유스케이스는 포트로만 보고 | 금지 |
| infrastructure/adapters | `SentryErrorReporter`가 포트를 구현, 태그·컨텍스트 변환 | 허용 |
| presentation(UI·라우트) | 포트를 주입받아 사용. 화면 경계 에러는 진입 파일이 처리 | 금지 |
| 진입 파일(composition root) | `Sentry.init`, 루트 래핑, 어댑터 생성·주입 | 허용 |

진입 파일 예: Expo `app/_layout.tsx`, Next.js `instrumentation.ts`·`instrumentation-client.ts`·`sentry.server.config.ts`·`sentry.edge.config.ts`·`app/global-error.tsx`, Node `instrument.mjs`. 설정 파일 `next.config.*`, `metro.config.js`, `app.config.*`도 SDK 플러그인을 쓰므로 허용한다. 정적 검사기의 기본 허용 목록이 이 표와 같다.

## 포트 설계

- 포트는 SDK 개념이 아니라 앱의 언어로 정한다: `report(error, context)`, `setUser(id | null)`, `addBreadcrumb(message, category)`.
- `context`에는 정리된 값만 넣는다: 기능 이름, 유스케이스 이름, 내부 ID, 상태 코드. 이메일·전화번호·토큰·요청 본문은 넣지 않는다.
- 테스트에서는 `InMemoryErrorReporter`(호출 기록) 또는 `NoopErrorReporter`를 주입한다. 유스케이스 테스트는 "실패 시 보고했는가"를 포트 호출로 확인한다.
- 예상된 비즈니스 실패(검증 오류, 404, 권한 없음)는 보고하지 않거나 `warning` 수준으로 낮춘다. 예상하지 못한 실패만 `error`로 보낸다.

## clean-architecture 설정에 반영

프로젝트에 `architecture.config.cjs`가 있으면 Sentry 패키지를 어댑터 계층의 `packages`에만 추가한다.

```js
// architecture.config.cjs (발췌)
layers: {
  domain: { packages: [] },
  application: { packages: [] },
  adapters: { packages: ['@sentry/nextjs'] },   // 또는 @sentry/react-native, @sentry/node
}
```

진입 파일이 레이어 경로 밖에 있으면 기존 설정의 진입점 규칙을 따른다. 레이어 규칙을 완화해 도메인에서 Sentry를 쓰게 하지 않는다.
