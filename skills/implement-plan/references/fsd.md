# FSD 적용 기준

프로젝트 `CLAUDE.md`의 `## 0`에 `fe-architecture: FSD`가 있으면, 프런트엔드 코드는 [Feature-Sliced Design 공식 문서](https://feature-sliced.design/docs)를 따른다. 기준 버전은 v2.1이다. 결정은 product-workflow의 "프로젝트 도구 인터뷰"에서 받는다. 아래는 공식 문서의 요약이다. 판단이 갈리거나 여기에 없는 경우는 공식 문서를 직접 읽고 따른다. 공식 문서에 없는 규칙을 FSD 규칙이라고 만들지 않는다.

## 구조

- **레이어**: 위에서 아래로 `app` → `pages` → `widgets` → `features` → `entities` → `shared` 순서다. `processes`는 폐지됐으므로 만들지 않고, 그 내용은 `features`와 `app`에 둔다. 새 레이어를 추가하지 않는다. 폴더 이름은 소문자다. ([Layers](https://feature-sliced.design/docs/reference/layers))
- **슬라이스**: 슬라이스는 업무 단위 폴더다. `pages`·`widgets`·`features`·`entities`는 슬라이스를 먼저 만들고 그 안에 세그먼트를 둔다. `app`·`shared`는 슬라이스 없이 세그먼트를 바로 둔다. ([Slices and segments](https://feature-sliced.design/docs/reference/slices-segments))
- **세그먼트**: 세그먼트는 슬라이스 안에서 코드를 목적별로 나눈 폴더다. 표준 이름은 `ui`·`api`·`model`·`lib`·`config`다. 이름은 무엇에 쓰는지를 나타낸다. `components`·`hooks`·`types`·`utils`·`helpers`처럼 코드의 종류로 나누지 않는다.
- **import 규칙**: 슬라이스 안의 파일은 **자기보다 아래 레이어**의 슬라이스만 import한다. 같은 레이어의 다른 슬라이스는 import하지 않는다. `app`·`shared` 안의 세그먼트끼리는 자유롭게 import한다.
  - entities끼리 꼭 참조해야 할 때만 `@x` 표기를 쓴다. 엔티티 A가 `entities/A/@x/B.ts`로 B 전용 공개 API를 두고, B가 그것을 import한다. entities 밖에서는 쓰지 않는다. ([Public API](https://feature-sliced.design/docs/reference/public-api))
- **공개 API**:
  - 슬라이스마다 `index.ts`를 둔다. 슬라이스가 없는 `app`·`shared`는 세그먼트마다 둔다. 여기에 밖에서 쓸 것만 이름으로 re-export하고, 밖에서는 이 공개 API로만 import한다.
  - `export *`는 쓰지 않는다.
  - 슬라이스가 있는 레이어에서는 세그먼트 안에 index 파일을 두지 않는다(예: `features/comments/ui/index.ts` 금지).
  - `shared/ui`·`shared/lib`가 번들을 키우면 컴포넌트·라이브러리마다 index를 따로 둔다.

## 클린 아키텍처와의 관계

- FSD 프런트엔드에는 clean-architecture의 계층 폴더(`src/domain`·`application`…)와 계층 검사 템플릿(`architecture.config.cjs`·dependency-cruiser)을 덮어씌우지 않는다. 그 템플릿은 계층 폴더 하나에 공개 API 하나를 두는 구조라, FSD의 슬라이스별 공개 API를 표현하지 못한다. 의존성 방향은 FSD의 import 규칙이 정하고, 검사는 Steiger가 한다.
- clean-architecture의 책임 규칙은 그대로 지킨다.
  - 업무 규칙은 UI 이벤트 핸들러가 아니라 `model`(필요하면 `lib`)에 둔다.
  - 서버·외부 호출은 `api` 세그먼트에 두고, 외부 DTO는 그곳에서 앱 모델로 바꾼다.
  - 순수 계산은 프레임워크·IO 없이 테스트한다.
  - 실패를 숨기는 변경을 하지 않는다. `typescript-any` 결정을 따르고, 단일 책임(SRP)을 지킨다.
  - entities 슬라이스에 UI가 있다고 그 슬라이스 전체를 순수 Domain으로 보지 않는다.
- 백엔드와 별도 서버 코드는 clean-architecture 계층을 쓴다.

## Next.js

Next.js는 라우팅 폴더로 `app/`(App Router)이나 `pages/`(Pages Router)를 쓴다. 이 이름이 FSD 레이어 `app`·`pages`와 겹친다. 처리 방식은 인터뷰에서 받은 `fsd-nextjs` 기록대로 한다.

### `_app·_pages` 방식 (권장)

공식 [Usage with Next.js](https://feature-sliced.design/docs/guides/tech/with-nextjs) 가이드의 방식이다.

1. Next.js 라우팅 폴더(`app/` 또는 `pages/`)는 프로젝트 루트에 두고, `src/`에는 FSD 코드만 둔다.
2. FSD의 두 레이어 이름을 라우터 종류와 관계없이 둘 다 `src/_app`·`src/_pages`로 바꾼다.
3. 라우트 파일에는 `src/_pages`의 페이지를 re-export하는 한 줄만 둔다.
   - App Router: `export { HomePage as default, metadata } from '@/_pages/home'`
   - Pages Router: `export { Home as default } from '@/_pages/home'`
4. 나머지 위치는 이렇다.
   - Pages Router의 커스텀 `_app`은 `src/_app/custom-app`에 두고 `pages/_app.tsx`가 re-export한다.
   - 라우트 핸들러는 `src/_app/api-routes`에 두고 라우트 파일이 re-export한다. 엔드포인트가 많으면 공식 가이드대로 별도 패키지로 뺀다.
   - middleware·instrumentation은 루트에 둔다.
   - 서버 전용 export는 슬라이스의 `index.server.ts`로 분리한다.
5. Steiger는 `_app`·`_pages`를 레이어 이름 오타로 본다(`fsd/typo-in-layer-name` 오류). 이 두 폴더에서만 그 규칙을 끈다(아래 설정 참고). 다른 규칙은 그대로 적용되고, `_pages`도 `pages` 레이어로 검사된다. Steiger 0.10.0에서 확인했다.

### 이름 유지 방식

1. FSD 레이어는 `src/app`·`src/pages` 그대로 두고, Next.js 라우팅 폴더는 루트에 둔다.
2. 쓰지 않는 쪽 라우팅 폴더도 루트에 빈 폴더로 만든다. App Router면 `pages/`, Pages Router면 `app/`이다.
   - 빈 폴더가 git에 남도록 `.gitkeep`을 넣는다.
   - 이유는 프로젝트 `CLAUDE.md`의 `## 0` 기록에 남긴다.
3. 빈 폴더가 필요한 이유는 Next.js의 폴더 탐색 방식 때문이다. Next.js는 `app`·`pages`를 각각 루트에서 먼저 찾고, 없을 때만 `src/`에서 찾는다. 두 폴더가 서로 다른 위치에서 잡히면 오류를 낸다(Next.js `packages/next/src/lib/find-pages-dir.ts`). 그래서 빈 폴더를 지우면 `src/pages`나 `src/app`이 라우팅 폴더로 잡혀 오류가 난다.
4. 공식 FSD 가이드에 없는 방식이다. 처음 연결할 때 `next build`를 실행해 라우트가 루트 폴더에서만 만들어지는지 확인한다.

## Steiger 검사 연결

Steiger는 FSD 공식 검사 도구(linter)다. 뼈대·검사 연결 태스크(`kind: architecture`)에서 연결한다.

1. 프로젝트 패키지 매니저로 `steiger`와 `@feature-sliced/steiger-plugin`을 devDependencies에 추가하고 lockfile을 저장한다. 실행할 때 자동으로 내려받는 npx는 쓰지 않는다.
2. 루트에 `steiger.config.mjs`를 둔다. `steiger.config.ts`·`steiger.config.js`도 읽는다.

   ```js
   import { defineConfig } from 'steiger'
   import fsd from '@feature-sliced/steiger-plugin'

   export default defineConfig([
     ...fsd.configs.recommended,
     // fsd-nextjs: _app·_pages 일 때만 둔다
     { files: ['./src/_app/**', './src/_pages/**'], rules: { 'fsd/typo-in-layer-name': 'off' } },
   ])
   ```

3. `arch:check` 스크립트를 `steiger ./src --fail-on-warnings`로 연결하고, clean-architecture의 [명령 연결](../../clean-architecture/references/typescript-enforcement.md)처럼 `check`와 `build`가 먼저 실행하게 한다. Steiger는 오류가 있으면 종료 코드 1로, 경고만 있으면 0으로 끝난다. 그래서 경고도 실패가 되도록 `--fail-on-warnings`를 붙인다.
4. 처음 연결할 때 위반 예제 셋이 각각 종료 코드 1로 끝나고, 정상 구조는 0으로 끝나는지 확인한다.
   - 아래 레이어에서 위 레이어를 import한 경우(`Forbidden import from higher layer`)
   - 같은 레이어의 다른 슬라이스를 import한 경우(`Forbidden cross-import`)
   - 공개 API를 거치지 않고 내부 파일을 import한 경우(`Forbidden sidestep of public API`)
5. `recommended` 규칙은 모두 오류다. 규칙을 끄거나 경고로 낮춰서 통과시키지 않는다. 규칙이 프로젝트에 맞지 않아 보이면 근거를 들어 사용자에게 묻고, 답을 `## 0`에 기록한 뒤에만 바꾼다. 기본 예외는 위의 `_app`·`_pages` 오타 규칙 하나다.
   - 한 곳에서만 쓰이는 슬라이스는 `fsd/insignificant-slice` 오류가 된다. 이때 규칙을 끄지 말고 그 슬라이스를 쓰는 곳에 합친다. 같은 코드를 쓰는 곳이 둘 이상 생기면 그때 아래 레이어로 뽑는다.

## 계획과 기존 코드

- 계획의 태스크마다 만들거나 고칠 레이어·슬라이스·세그먼트를 적고, 그 경로를 `touches`에 넣는다. 화면만 바꾸면 `ui`, 슬라이스 사이 의존성이나 공개 API를 바꾸면 `architecture`이고 `arch:check`를 넣는다.
- 기존 프런트엔드가 FSD가 아니면 이전 작업을 별도 계획으로 잡는다. 공식 [이전 가이드](https://feature-sliced.design/docs/guides/migration/from-custom)대로 점진적으로 한다. 먼저 코드를 pages로 나누고 나머지를 `app`·`shared`로 옮긴 다음 단계적으로 진행한다. 이전이 끝나기 전의 작은 수정은 기존 구조를 따른다.

## 출처

다음 문서는 2026-11-25에 확인했다.

- FSD 공식 문서 v2.1: [Overview](https://feature-sliced.design/docs/get-started/overview), [Layers](https://feature-sliced.design/docs/reference/layers), [Slices and segments](https://feature-sliced.design/docs/reference/slices-segments), [Public API](https://feature-sliced.design/docs/reference/public-api), [Usage with Next.js](https://feature-sliced.design/docs/guides/tech/with-nextjs), [Migration from a custom architecture](https://feature-sliced.design/docs/guides/migration/from-custom)
- [Steiger](https://github.com/feature-sliced/steiger): README는 베타라고 밝힌다. 종료 코드·설정 형식·`_pages` 검사는 `steiger` 0.10.0과 `@feature-sliced/steiger-plugin` 0.8.2를 직접 실행해 확인했다.
- Next.js의 `app`·`pages` 탐색 규칙은 `vercel/next.js` canary 브랜치의 `packages/next/src/lib/find-pages-dir.ts`에서 확인했다.
