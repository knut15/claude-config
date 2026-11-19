# 프로젝트에 디자인 검증 연결하기

이 문서는 절차다. 전역 스킬 설치만으로 lint, 브라우저 테스트, CI가 구성되지는 않는다. 실제 프로젝트를 확인한 뒤 기존 도구와 명령에 연결한다.

## 제공 템플릿

모든 설정 파일은 프로젝트 루트에 두고, 실행기는 scripts/, 테스트는 tests/design/에 둔다. 복사 전에 기존 설정과 diff를 확인하고 기존 설정 배열에 합친다.

| 파일 | 복사 위치 | 역할 |
| --- | --- | --- |
| [design.config.cjs](../assets/design.config.cjs) | 루트 | 토큰 속성·허용값·토큰 원본, 제한 import, 화면 크기·테마·케이스 행렬의 단일 원본 |
| [design-cases.cjs](../assets/design-cases.cjs) | 루트 | 설정을 검증하고 필수 케이스 목록(`[design:<id>--<viewport>--<theme>]`)으로 펼침. 빈 행렬, 중복 id, ready 선택자 누락은 오류 |
| [eslint.design.mjs](../assets/eslint.design.mjs) | 루트 | JS/TS 스타일 객체(StyleSheet, style prop, CSS-in-JS 객체)의 보호 속성 literal, className의 임의 utility 값(`p-[13px]`), 제한 primitive import 금지. 토큰 원본과 컴포넌트 라이브러리 경로는 제외. 규칙은 로컬 플러그인 `design/token-literals`·`design/restricted-imports`라서 아키텍처 템플릿이나 프로젝트의 `no-restricted-*` 규칙과 함께 펼쳐 넣어도 서로 덮어쓰지 않는다. 첫 항목이 모든 소스(토큰 파일 포함)에 TS 파서를 건다. 편집 훅은 이 파일 하나만으로 lint하기 때문이다. 차단 테스트: `tests/eslint-templates.sh` |
| [stylelint.design.cjs](../assets/stylelint.design.cjs) | 루트 | CSS/SCSS 보호 속성에 `var(--...)` 참조만 허용. stylelint-declaration-strict-value 필요 |
| [web/design-matrix.spec.ts](../assets/web/design-matrix.spec.ts) | tests/design/ | 케이스마다 화면 크기·테마 적용, 페이지 가로 넘침, 화면 밖 컨트롤, axe(WCAG A/AA 태그), 기준 이미지 비교 |
| [web/playwright.config.ts](../assets/web/playwright.config.ts) | 기존 설정에 병합 | forbidOnly, retries 0, failOnFlakyTests, updateSnapshots none, JSON 리포트 |
| [check-design-report.mjs](../assets/check-design-report.mjs) | scripts/ | Playwright/Jest JSON 리포트에서 필수 케이스가 정확히 한 번, 첫 시도에 통과했는지 확인. 누락·skip·실패·flaky·중복·0개 실행·설정에 없는 케이스는 실패 |

필요 패키지(devDependencies): @playwright/test, @axe-core/playwright, eslint, @typescript-eslint/parser, 그리고 CSS 파일이 있으면 stylelint, stylelint-declaration-strict-value. Playwright 브라우저 설치는 수백 MB를 내려받으므로 SKILL.md의 도입 전 확인 규칙을 따른다.

명령 연결 예(npm):

```json
{
  "lint:design": "eslint src && stylelint \"src/**/*.css\"",
  "test:design": "playwright test",
  "check:design": "node scripts/check-design-report.mjs test-results/design-report.json",
  "verify:design": "npm run lint:design && npm run build && npm run test:design && npm run check:design"
}
```

각 단계는 실패를 nonzero로 전파한다. `check:design`은 `test:design`이 통과한 뒤에도 누락·skip된 케이스를 잡기 위해 반드시 실행한다. 기존 아키텍처 verify가 있으면 그 안에 합친다.

템플릿이 다루지 않는 것: styled-components 등 tagged template CSS, CSS Modules의 :global 우회, 키보드 순서·포커스 복귀·스크린리더 읽기, 모션. 이 항목은 프로젝트 문법에 맞는 검사를 추가하거나 직접 확인한다.

## 1. 실행 가능한 계약 만들기

토큰과 컴포넌트 원본, 적용 속성/파일, 지원 기기, UI 상태, 비교 기준을 프로젝트 계약에서 읽는다. 기본값으로 특정 라이브러리나 색상 체계를 설치하지 않는다. 기존 패키지 매니저와 lockfile을 사용하고 필요한 도구만 프로젝트 devDependency로 추가한다.

정적 검사와 브라우저 검사의 책임을 구별한다.

| 대상 | 연결할 검사 |
| --- | --- |
| CSS/SCSS의 토큰 사용 | 프로젝트에 맞는 Stylelint 규칙 또는 CSS AST 기반 검사 |
| CSS-in-JS/JSX 스타일 | 해당 문법을 해석하는 ESLint/AST 규칙 |
| utility CSS | 프로젝트 preset·테마·허용 utility와 임의 값 규칙을 이해하는 검사 |
| 컴포넌트 import | 허용된 공개 경로와 직접 사용 금지 primitive를 검사하는 규칙 |
| 상호작용·상태 | 프로젝트 브라우저/컴포넌트 테스트 |
| 접근성 | 자동 검사와 키보드·포커스 등 직접 확인 |
| 외관·반응형 | 실제 화면 확인, 레이아웃 assertion, 기준 이미지 비교 |

정규식으로 모든 스타일 문법을 검사할 수 있다고 가정하지 않는다. 단순 문자열 검색만으로 토큰 준수를 보장하지 않는다. 사용하는 문법·alias·컴포넌트 래퍼가 검사 대상에 포함되는지 확인한다. 모든 숫자·inline style·arbitrary utility를 무조건 금지하지 말고 프로젝트에서 정한 속성과 허용값에 한정한다.

import 검사만으로 컴포넌트 복제나 잘못된 variant 설계를 모두 찾을 수는 없다. 구현과 기존 카탈로그를 직접 비교한다.

## 2. 상태·반응형·접근성 검사

변경 범위와 영향을 받는 화면의 상태/기기 행렬을 만든다. 핵심 사용자 행동과 기대 결과를 assertion으로 표현한다. 정해진 시간만 기다리거나 페이지가 열렸다는 사실만 확인하는 테스트로 완료하지 않는다.

- 실제 컴포넌트를 렌더링하고 입력·클릭·제출·닫기·재시도 등 필요한 흐름을 실행한다.
- loading/empty/error/disabled 같은 상태는 제어된 fixture로 재현한다. 실제 서비스의 우연한 응답에 의존하지 않는다.
- viewport별로 잘림, 가로 넘침, 가려진 버튼, 의도하지 않은 스크롤을 검사한다. 정당한 가로 스크롤은 해당 컨테이너로 한정한다.
- 접근성 자동 검사는 정상 화면뿐 아니라 열린 모달, 오류 메시지 등 변경된 상태에도 적용한다.
- 키보드 순서, 포커스 표시·이동·복귀, accessible name의 적절성, 읽기 순서, 확대/줄바꿈 등 자동 도구가 보장하지 않는 부분은 직접 확인한다.
- 자동 접근성 도구가 지원하는 WCAG 규칙 범위를 확인한다. 자동 위반 0개를 WCAG 전체 준수로 표현하지 않는다.

## 3. 시각 검증과 기준 이미지

프로젝트에 Playwright 등의 시각 회귀 도구가 있으면 재사용한다. 화면마다 필요한 상태·뷰포트·테마를 명시하고 변경 영역 및 주변 레이아웃을 확인한다.

- 캡처의 OS·브라우저·폰트·배율을 고정한다. 폰트/이미지 준비와 UI 안정 상태를 기다린다.
- 기준 이미지는 CI와 같은 환경에서 만든다. Playwright는 파일 이름에 OS를 붙이므로(`-darwin.png`, `-linux.png`) macOS에서 만든 기준은 Linux CI에서 쓰이지 않고 누락으로 실패한다. CI가 Linux면 같은 버전의 공식 Playwright Docker 이미지에서 `--update-snapshots`를 실행해 기준을 만들고, 로컬 macOS 기준은 커밋하지 않거나 별도로 관리한다.
- 최초 기준 생성과 의도한 변경 반영은 `--update-snapshots=missing` 또는 `=changed`로 해당 케이스만 실행한다. 생성 후 이미지를 직접 열어 확인한 뒤 갱신 없이 다시 실행해 통과를 확인한다.
- 데이터·시간·네트워크 응답을 제어한다. 정지 스크린샷에서 애니메이션을 안정화하더라도 모션과 reduced-motion 동작은 별도로 확인한다.
- 기존 기준 이미지와 다르면 actual/expected/diff를 열어 의도적 변경과 결함을 구분한다. 픽셀 차이를 읽기 순서·가독성·상태 등 실제 사용자 결과와 연결한다.
- 최초 기준 이미지가 없으면 실제 화면을 검토해 계약과 일치함을 확인하고 기준을 생성한다. 이후 비교를 다시 실행해 통과를 확인한다. 최초 자동 캡처 자체가 디자인 품질을 증명하지 않는다.
- 요청된 디자인 변경으로 기준을 바꾸는 경우 관련 파일만 갱신하고 변화의 근거를 기록한다. 전체 snapshot 자동 갱신이나 허용 오차 증가는 실패 해결책으로 사용하지 않는다.
- 마스크는 제어 불가능한 비핵심 동적 영역에만 이유와 함께 사용한다. 검증 대상 버튼·텍스트·레이아웃 결함을 마스킹하지 않는다.

## 4. 빌드·CI에 연결

기존 스크립트를 보존하면서 다음 의존 순서를 구성한다. 실제로 존재하고 종료하는 명령을 사용한다.

1. token/component 검사, lint, 타입 검사 등 정적 check.
2. 정적 check가 선행하는 프로덕션 build.
3. 준비된 앱에 대한 동작·접근성·시각 검사.
4. 위 과정을 묶고 실패를 전파하는 verify. CI에서 같은 진입점을 실행.

브라우저 검사와 빌드가 서로 재귀 호출되지 않게 한다. 테스트 앱이 build 결과를 사용한다면 build 후 테스트 서버를 시작한다. 기존 아키텍처 verify에 통합하고, 디자인 검사를 붙이면서 다른 검사를 빠뜨리지 않는다.

CI에서 failure를 무시하는 옵션, 무조건 성공하는 종료 처리, 테스트가 없어도 통과하는 옵션을 두지 않는다. `skip`/`only`와 누락된 필수 케이스를 확인한다. 재시도를 쓰는 저장소는 flaky 결과를 엄격한 완료 조건에서 실패로 다루도록 해당 도구에 맞게 설정한다.

캡처·실행 리포트는 성공/실패 여부와 관계없이 원인 확인에 필요한 범위를 보존한다. 로그인 정보나 비밀값은 결과물에 포함하지 않는다. 원격 필수 check/브랜치 보호는 설정·검증한 경우에만 적용되었다고 보고한다.

## 5. 검사 자체의 차단 동작 확인

검사를 새로 만들거나 규칙을 바꿀 때 정상 사례와 의도적인 위반 사례를 격리된 fixture로 실행한다. 위반을 제품 코드에 남기지 않는다. 프로젝트에서 사용하는 문법을 대표해야 한다.

- 정상 토큰/컴포넌트가 통과하고, 보호된 속성의 임의 값·없는 토큰·금지 import는 의도한 규칙에서 실패하는지.
- fixture의 레이블 누락·키보드 조작 결함·좁은 화면 넘침이 해당 검사에서 실패하는지. 자동 도구가 잡지 못하는 항목은 직접 확인 절차로 남기는지.
- 의도적인 시각 변화가 회귀 검사를 실패시키고, 기준 이미지가 자동으로 덮어써지지 않는지.
- 필수 테스트가 0개이거나 누락되면 통과하지 않는지.
- 하위 검사 실패가 최상위 verify 및 CI의 nonzero 결과로 전파되는지.

차단을 확인한 후 정상 코드를 복원하고 전체 관련 verify를 다시 실행한다. 검사 도구의 실행 오류와 실제 UI 결함을 구분하여 수정한다.

## 참고

- [Playwright 시각 비교](https://playwright.dev/docs/test-snapshots)
- [Playwright 접근성 검사](https://playwright.dev/docs/accessibility-testing)
- [WCAG 2.2 기준](https://www.w3.org/WAI/WCAG22/quickref/)
- [W3C 접근성 평가: 자동 검사와 사람의 확인](https://www.w3.org/WAI/test-evaluate/)

도구 API와 설정 문법은 프로젝트에 설치된 버전의 공식 문서로 확인한다. 위 절차를 검증되지 않은 범용 코드로 대체하지 않는다.
