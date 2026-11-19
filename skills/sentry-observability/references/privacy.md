# 개인정보 보호

에러 이벤트에는 스택 변수, 요청 URL·헤더·본문, 쿠키, 사용자 정보, 브레드크럼(직전 동작 기록), 리플레이가 담길 수 있다. 기본은 "보내지 않는다"이고, 필요한 값만 정리해서 보낸다.

## 반드시 할 것

1. `sendDefaultPii: false`를 명시한다. 공식 예시 코드에 `true`가 들어 있어도 따르지 않는다(정적 검사가 `true`를 오류로 본다). Node·Next.js SDK에 `dataCollection` 옵션이 있으면 사용자 정보 수집(`userInfo`)도 끈다. 옵션 이름은 설치된 SDK 버전 문서로 확인한다.
2. 모든 `Sentry.init`(클라이언트·서버·엣지·모바일)에 같은 정리 함수를 넣는다.
   ```ts
   import { scrubEvent, scrubBreadcrumb } from "./scrub"; // assets/error-reporter.ts의 scrub 부분
   Sentry.init({
     dsn: process.env.NEXT_PUBLIC_SENTRY_DSN,
     sendDefaultPii: false,
     beforeSend: (event) => scrubEvent(event),
     beforeBreadcrumb: (crumb) => scrubBreadcrumb(crumb),
   });
   ```
   로그·스팬·트랜잭션을 보내면 `beforeSendLog`·`beforeSendSpan`·`beforeSendTransaction`에도 같은 정리를 적용한다.
3. 사용자 식별은 `setUser({ id })`만 쓴다. 이메일·이름·전화번호를 태그나 컨텍스트에 넣지 않는다. 민감한 태그 값은 해시한다.
4. 세션 리플레이를 쓰면 모든 텍스트·입력·미디어 가리기를 켠 상태로 시작하고, 꺼야 할 화면이 있으면 사용자와 정한다. 결제·인증·개인정보 화면은 리플레이에서 제외한다.
5. 서버 측 데이터 정리(Sentry 프로젝트 설정의 Data Scrubbing)도 켜져 있는지 사용자에게 확인을 요청한다. 클라이언트 정리를 대신하지는 않는다.

## 검증

- 정리 함수 단위 테스트: 이메일·Bearer 토큰·`?token=`·`password` 키·쿠키·요청 본문이 지워지고 내부 사용자 ID는 남는지.
- 테스트 이벤트를 실제로 보낸 뒤 `sentry_issues.py event <ID>` 출력에서 개인정보가 없는지 확인한다(조회 도구 자체도 출력에서 사용자 정보를 지우므로, 원본 확인이 필요하면 사용자에게 Sentry 화면 확인을 요청한다).
- 로그·에러 메시지 문자열에 개인정보를 넣는 코드(`new Error("user " + email)`)를 리뷰에서 찾는다.
