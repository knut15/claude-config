# JS/TS 프로젝트의 검사 연결

## 기본 경로와 허용 관계

| 계층 | 기본 경로 | 허용하는 내부 의존성 | 외부 패키지 | Node 내장 모듈 |
| --- | --- | --- | --- | --- |
| domain | src/domain | 자신 | 없음 | 금지 |
| application | src/application | 자신, domain | 없음 | 금지 |
| adapters | src/adapters | 자신, application, domain | 없음 | 금지 |
| infrastructure | src/infrastructure | 자신, adapters, application, domain | 런타임 의존성 전체 | 허용 |
| presentation | src/presentation | 자신, adapters, application, domain | 런타임 의존성 전체 | 금지 |
| bootstrap | src/bootstrap | 모든 계층 | 런타임 의존성 전체 | 허용 |

계층 간 접근은 대상 계층 경로의 index.* 공개 진입점으로 제한한다. 계층 내부에서는 직접 참조할 수 있다. adapters는 기본적으로 외부 패키지를 금지한다. ORM·SDK·HTTP 클라이언트는 infrastructure에 둔다. adapters나 코어에 꼭 필요한 순수 패키지는 근거를 기록하고 정확한 이름으로 `packages`에 추가한다. 백엔드 presentation(CLI 등)이 Node 모듈을 써야 하면 `node: true`를 명시적인 프로젝트 결정으로 바꾼다.

## 단일 설정: architecture.config.cjs

[architecture.config.cjs](../assets/architecture.config.cjs)가 계층 경로, 허용 의존성, 외부 패키지, 코어 계층, 분석 대상 sourceRoots, 분석기용 tsConfig를 한 곳에서 정의한다. dependency-cruiser 설정과 ESLint 설정은 이 파일을 읽어 규칙을 생성한다. tsconfig.core.json은 JS를 실행할 수 없으므로 검사 실행기가 `extends`와 `include`가 설정과 일치하는지 대조하고, 다르면 실패시킨다. 계층 경로를 바꿀 때는 이 파일과 tsconfig.core.json만 수정한다.

- `paths`에 여러 디렉터리를 지정해 기존 구조를 매핑한다. 경로가 겹치거나 sourceRoots 밖에 있으면 실패한다.
- 이 표를 기존 디렉터리에 매핑하며 필요한 계층만 만든다. 대규모 프로젝트는 bounded context별 public API로 세분화하고 fixture도 함께 바꾼다.

## 제공 템플릿

- [계층 설정](../assets/architecture.config.cjs): 프로젝트 루트에 복사한다.
- [dependency-cruiser 설정](../assets/dependency-cruiser.cjs): 루트의 .dependency-cruiser.cjs로 복사한다. 의존성 방향, public API, 계층별 외부 패키지·Node 모듈, 순환, 미해결 import, production → test, 개발 전용 패키지 참조를 검사한다.
- [검사 실행기](../assets/check-architecture.mjs): scripts/check-architecture.mjs로 복사한다. 설정 자체의 유효성, tsconfig.core.json 일치, 매핑되지 않은 소스, 분석 누락을 검사하고 로컬 dependency-cruiser를 Node로 직접 실행한다(PATH·셸 불필요, Windows 포함). 로컬 설치를 찾지 못하면 실패한다.
- [ESLint 설정](../assets/eslint.architecture.mjs): 루트에 두고 기존 flat config 배열에 펼쳐 넣는다(`...architecture`). 코어의 외부 전역·비결정적 접근과 전체 소스의 계산된 모듈 로딩을 검사한다. 이것만으로 기존 lint 설정을 대체하지 않는다. 규칙은 템플릿 안의 로컬 플러그인(`architecture/static-imports`, `architecture/core-syntax`, `architecture/core-globals`)으로 정의되어 있다. ESLint 공용 규칙(`no-restricted-syntax` 등)은 flat config에서 뒤 설정이 앞 설정을 덮어쓰므로, 이 검사를 그 규칙으로 옮기거나 디자인·프로젝트 규칙과 손으로 합치지 않는다. 함께 쓸 때의 차단 동작은 `design-quality/tests/eslint-templates.sh`로 확인한다.
- [any 차단 ESLint 설정](../assets/eslint.no-any.mjs): 프로젝트가 인터뷰에서 "any 차단"을 고른 경우(프로젝트 `CLAUDE.md`의 `typescript-any: 차단`) 루트에 두고 flat config 배열에 펼쳐 넣는다(`...noAny`). 모든 `.ts/.tsx/.mts/.cts`(선언 파일 포함)에서 `any` 타입(주석·`as any`·제네릭·배열)과 `@ts-ignore`·`@ts-nocheck`를 lint **오류**로 만든다. 로컬 플러그인(`no-any/*`)이라 다른 설정이 `@typescript-eslint/no-explicit-any`를 꺼도 유지된다. 앱 tsconfig에 `"strict": true`(최소 `"noImplicitAny": true`)를 함께 켜서 암시적 any를 `tsc` 오류로 만든다. 외부 타입에서 흘러 들어오는 any(`JSON.parse` 결과 등)는 타입 정보가 필요한 규칙이라 이 템플릿이 잡지 못하므로, 경계에서 `unknown`으로 받아 검증한다. 차단 동작은 `clean-architecture/tests/no-any.sh`로 확인한다. 기존 코드에 any가 있으면 몰래 고치거나 예외를 두지 말고, 정리 작업을 계획 태스크로 만든다.
- [코어 tsconfig](../assets/tsconfig.core.json): Domain/Application을 DOM·Node ambient 타입 없이 strict 검사한다. `crypto`, `performance`, `fetch`, `setTimeout` 등은 여기서 타입 오류가 되며 ESLint는 보조 방어다.

설정을 복사하기 전에 기존 설정과 diff를 확인한다. 검사 실행기는 프로젝트 루트에서 실행한다.

의존성은 프로젝트의 기존 패키지 매니저로 devDependencies에 추가하고 lockfile을 저장한다. 필요 패키지는 dependency-cruiser, typescript, eslint, @typescript-eslint/parser다. 기존 설치를 재사용하고 Node 및 ESLint 호환 버전을 확인한다. 전역 설치나 실행 시 자동 다운로드하는 npx를 CI 검사에 사용하지 않는다. Yarn PnP처럼 node_modules가 없는 환경은 실행기의 분석기 탐색을 조정하고 fixture로 검증한다.

## 프레임워크별 매핑

- **Vite:** 루트 tsconfig.json이 `files: []`와 `references`만 가진 solution 파일이면 alias가 해석되지 않는다. `tsConfig`와 tsconfig.core.json의 `extends`를 실제 앱 설정(보통 tsconfig.app.json)으로 바꾼다. `main.tsx`와 `vite-env.d.ts`는 src/bootstrap으로, assets와 전역 CSS는 src/presentation 하위로 옮기고 index.html의 진입 경로와 tsconfig include를 함께 수정한다. 외부 패키지를 허용하는 계층의 `.d.ts`는 `vite/client` 같은 dev 타입 패키지를 참조할 수 있다.
- **Next.js:** `src/app`(또는 `src/pages`)를 presentation의 `paths`에 추가한다. 루트 `app/`을 쓰면 `sourceRoots`에 `app`을 추가하고 같은 방식으로 매핑한다. 서버 액션·라우트 핸들러가 구체 구현을 조합해야 하면 bootstrap에 조합 함수를 두고 라우트는 그것만 호출한다.
- **FSD 프런트엔드**(`fe-architecture: FSD`): 위 계층 매핑을 쓰지 않는다. implement-plan의 [FSD 적용 기준](../../implement-plan/references/fsd.md)대로 Steiger를 `arch:check`에 연결한다. Next.js 폴더 이름도 그 문서의 "Next.js" 절을 따른다.
- 매핑을 바꾼 뒤에는 반드시 아래 차단 테스트를 다시 수행한다.

## 명령 연결

기존 스크립트와 hook을 보존하면서 아래 의미로 연결한다. npm을 사용하는 예:

```json
{
  "arch:check": "node scripts/check-architecture.mjs",
  "typecheck:core": "tsc -p tsconfig.core.json",
  "check": "npm run arch:check && npm run lint && npm run typecheck && npm run typecheck:core",
  "build": "npm run check && npm run build:app",
  "verify": "npm run build && npm run test:ci"
}
```

build:app에는 기존 프로덕션 빌드 명령, typecheck에는 실제 앱 타입 검사, test:ci에는 watch 없이 종료하는 실제 테스트 명령을 연결한다. 존재하지 않는 명령을 추가하고 완료했다고 보고하지 않는다. 순환 npm 스크립트나 prebuild 중복 실행도 피한다. pnpm/yarn/bun 저장소는 해당 매니저로 바꾼다.

build를 바꾸면 배포 빌드(Vercel·Netlify·Docker 등)도 검사를 실행한다. 배포 환경이 devDependencies를 설치하는지 확인한다. `npm ci --omit=dev`처럼 dev 의존성을 생략하는 Dockerfile은 검사 도구가 없어 실패하므로, 빌드 단계에서는 전체 설치 후 런타임 이미지에서만 prune하도록 조정하거나 배포 명령을 build:app으로 지정한 이유를 기록한다. 배포 설정을 확인하지 않고 build를 변경했다고 완료 보고하지 않는다.

CI는 lockfile 기반 설치 뒤 동일한 verify를 실행하고 오류를 그대로 전파한다. 변경된 워크스페이스 모두가 포함되는지 확인한다. CI 파일을 작성한 것과 원격 브랜치 보호의 필수 check로 지정된 것은 구별해 보고한다.

## 실제 차단 테스트

규칙을 처음 연결하거나 수정할 때 격리된 fixture로 다음을 검사한다. 정상 예제가 통과하고 위반 예제의 exit code가 0이 아닌 것을 확인한다. TypeScript 오류 때문에만 실패하는지, 의도한 아키텍처 규칙이 실패하는지 구분한다.

- 정상: Application이 Domain public API를 사용, Infrastructure가 안쪽 포트를 구현, Bootstrap에서 주입.
- 역방향 import: 상대경로와 tsconfig alias 각각.
- import type 및 export ... from으로 위반이 숨지 않는지.
- public API 우회, 순환, 없는 모듈, 외부 패키지/Node 모듈의 코어 유입.
- Presentation → Infrastructure, Presentation → Node 모듈, adapters → 허용되지 않은 패키지, production → test, 매핑되지 않은 고립 파일.
- 설정 불일치: tsconfig.core.json include 변경, 겹치는 계층 경로.
- 코어의 fetch/window/process/globalThis, Date.now/Math.random, 계산된 dynamic import.
- 루트 build 명령에서 위반이 실제 nonzero로 이어지는지.

## 환경별 조정과 한계

- 모든 경로 alias, workspace package, package exports, ESM/CJS 및 .vue/.svelte 등 실제 소스를 분석기가 해석하도록 설정한다. 이 템플릿은 단일 패키지의 JS/TS용이며 다른 확장자나 모노레포를 자동 지원한다고 주장하지 않는다.
- 생성 파일의 예외는 정확한 경로로 한정한다.
- tsPreCompilationDeps: true를 유지해 타입 전용 참조까지 검사한다. node_modules의 내부 탐색만 중단하고 외부 패키지로 향하는 참조 자체는 제거하지 않는다.
- 계산된 import/require, import.meta.glob 등 정적 분석이 놓칠 수 있는 로딩 방식을 실제 앱에서 조사한다. 계산된 import/require는 제공 lint에서 금지한다. 프레임워크 전용 glob은 구체 대상과 계층을 별도 검증하기 전에는 허용하지 않는다.
- 테스트는 기본적으로 tests/에 둔다. 코어의 무환경 타입 검사에 테스트 러너 타입을 주입하지 않는다. 코로케이션을 쓰는 저장소는 테스트 전용 설정으로 분리하고 production → test 금지는 유지한다.
- 유효한 순수 패키지의 도입, 공개 API 추가, 생성된 ambient 타입은 명시적인 설계 변경으로 검토한다. 실패를 없애기 위해 wildcard 예외를 만들지 않는다.
- 린트 오류는 TypeScript 컴파일 오류와 별개다. build가 검사를 먼저 실행하도록 연결해야 아키텍처 위반이 빌드 실패가 된다.

참조: [dependency-cruiser rules](https://github.com/sverweij/dependency-cruiser/blob/main/doc/rules-reference.md), [options](https://github.com/sverweij/dependency-cruiser/blob/main/doc/options-reference.md), [TypeScript lib](https://www.typescriptlang.org/tsconfig/lib.html), [types](https://www.typescriptlang.org/tsconfig/types.html).
