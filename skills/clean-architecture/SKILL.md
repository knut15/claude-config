---
name: clean-architecture
description: Strict Clean Architecture for application code. Use automatically, without being named, whenever a task designs, implements, adds a feature to, fixes a bug in, refactors, restructures, or reviews frontend or backend application code (components, pages, routes, controllers, services, use cases, repositories, state, DB/API access), or touches imports, layers, folder structure, or dependency boundaries. Korean triggers include 기능 구현·추가, 버그 수정, 리팩터링, 코드 리뷰, 구조 설계, 폴더 구조, 의존성 정리. Sets up executable architecture checks and repairs violations through verification. Not for prose, docs, generated artifacts, one-off scripts, or machine administration.
---

# 엄격한 클린 아키텍처

소스 의존성이 안쪽 정책으로만 향하도록 설계하고, 이를 저장소의 실행 가능한 검사로 보장한다. 사용자가 달리 지정하지 않으면 아래 기준을 적용한다. 스킬을 설치한 것만으로 프로젝트에 검사나 CI가 설치되었다고 보고하지 않는다.

## 의존성 계약

- **Domain:** 업무 규칙, 엔티티, 값 객체. UI·프레임워크·HTTP·DB·파일 시스템과 무관하게 동작한다.
- **Application:** 유스케이스와 그 유스케이스가 소유한 입출력 포트. Domain만 의존하고 외부 구현은 주입받는다.
- **Adapters:** 컨트롤러·프레젠터·경계 데이터 변환. 안쪽에서 정의한 계약을 구현하며 구체 인프라를 역참조하지 않는다.
- **Infrastructure / Presentation:** DB·네트워크·프레임워크·UI 등 외부 구현. 두 영역은 서로 직접 참조하지 않는다.
- **Bootstrap:** 구체 구현 생성과 의존성 연결을 담당하는 composition root. 업무 규칙을 넣지 않는다.

이 폴더 구분은 기본 프로젝트 관례다. 기존 저장소의 이름과 프레임워크 진입점을 역할에 매핑해도 되지만 의존성 방향은 유지한다. 파일 이동만으로 설계가 개선되었다고 판단하지 않는다.

## 위반으로 처리할 사항

1. Domain → Application 또는 외부 계층, Application → 외부 구현. 타입 전용 import와 재수출도 같은 규칙을 적용한다.
2. Domain/Application에서 프레임워크·DB·HTTP 패키지, Node 런타임 모듈, 브라우저 API를 사용하거나 외부 SDK/ORM 타입을 포트에 노출하는 행위.
3. 안쪽에서 구체 저장소를 생성하거나 전역 서비스 로케이터로 찾아 쓰는 행위. 저장소·시계·ID 생성기 등 필요한 효과는 포트로 주입한다.
4. 순환 의존성, 해석되지 않는 import, public API를 건너뛴 외부 계층의 내부 파일 참조.
5. 업무 규칙을 UI 이벤트 핸들러·라우터·DB 모델에 배치하거나, shared/utils로 옮겨 경계 검사를 피하는 행위.
6. 검사 실패를 숨기기 위한 규칙 비활성화, ignore 범위 확대, 타입 단언/any/ts-ignore, 성공 종료 코드 강제.
7. 프로젝트가 `typescript-any: 차단`을 고른 경우(프로젝트 `CLAUDE.md`) `any` 타입과 `@ts-ignore`·`@ts-nocheck`의 모든 사용. [any 차단 ESLint 설정](assets/eslint.no-any.mjs)과 tsconfig `strict`로 lint·타입 검사 오류가 되게 한다.

엄격함은 의존성과 책임에 적용한다. 단순 기능에 불필요한 클래스·리포지터리·빈 계층을 만들지는 않는다. 순수 함수와 구조적 타입을 사용할 수 있다. 외부의 검증된 순수 라이브러리가 안쪽에 꼭 필요하면 근거와 허용 범위를 명시한 프로젝트 결정으로 다루며 임의로 예외를 추가하지 않는다.

**단일 책임(SRP)**: 계층 안에서도 모듈·컴포넌트·함수는 바뀌는 이유를 하나로 둔다. 업무 규칙, 데이터 변환, 외부 호출, 상태 관리, 화면 표시가 한 파일·함수에 섞여 서로 다른 이유로 함께 바뀌게 되면 나눈다. 반대로 한 번만 쓰는 코드를 미리 쪼개거나, 이유가 같은 코드를 파일 수 기준으로 흩지 않는다. SRP는 도구로 판정할 수 없으므로 구현 중 직접 확인하고 리뷰 항목으로 다룬다. `max-lines`·`complexity` 같은 크기 지표는 신호일 뿐 SRP 충족의 근거가 아니다.

## 작업 절차

1. 저장소 지침, 현재 diff, 패키지 매니저, 실제 빌드/CI 진입점과 기존 검사를 확인한다. 기존 코드와 사용자 변경을 보존한다.
2. 계층별 실제 경로, 허용 의존성, public API, composition root를 짧은 프로젝트 아키텍처 문서에 기록한다. 기존 구조와 충돌하면 범위를 설명하고, 요청과 무관한 전체 재작성을 하지 않는다.
3. 경계를 변경하는 개발 작업에서는 검사 설정부터 마련한다. JS/TS는 [검사 연결 절차](references/typescript-enforcement.md)를 읽고, 계층 매핑은 architecture.config.cjs 한 곳에서 관리한다. 다른 언어는 동등한 의존성 분석 도구를 사용하고 실제 위반 fixture로 검증한다. 검사 도구가 없는 기존 저장소에 devDependencies·build·CI·배포 설정 변경을 처음 도입하거나 대규모 파일 이동이 필요하면, 영향 범위를 설명하고 사용자 확인을 받은 뒤 진행한다. 확인 전에도 요청된 코드는 의존성 규칙에 맞게 작성한다.
4. 업무 규칙은 Domain, 조합은 Application, 입출력 변환은 Adapters에 배치한다. 외부 DTO는 경계에서 안쪽 모델로 변환한다. UI에는 표현과 사용자 입력 처리를 둔다.
5. 검증은 변경 종류에 맞춘다(implement-plan의 [검증 기준](../implement-plan/references/verification.md)). 계층·포트·의존성 방향을 바꿨으면 아키텍처 검사 → lint → 타입 검사 → 관련 테스트를 수행한다. 상태·로직만 바꿨으면 관련 테스트와 타입 검사만 한다. 화면·디자인만 바꿨으면 검증하지 않는다. 프로덕션 빌드는 기능 끝에 한 번이다. 아키텍처 검사는 실제 build 및 CI의 필수 선행 단계로 연결한다.
6. 실패하면 소유권·포트·의존성 방향을 수정하고 실패한 검사부터 다시 실행한다. 같은 실패에 진전이 없으면 원인과 필요한 결정을 보고하며 무한 반복하지 않는다.
7. 완료 보고에는 변경한 경계, 실행한 명령과 결과, 남은 위반을 적는다. 기존 위반이나 실행 불가가 있으면 엄격 검증 통과로 표시하지 않는다.

## FSD 프런트엔드

프런트엔드 구조는 프로젝트 `CLAUDE.md`의 `fe-architecture` 결정을 따른다. 결정은 product-workflow 도구 인터뷰에서 받는다.

- **`fe-architecture: FSD`이거나 저장소가 이미 FSD 구조인 경우**: 프런트엔드의 폴더 구조와 import 규칙은 implement-plan의 [FSD 적용 기준](../implement-plan/references/fsd.md)을 따르고 Steiger로 검사한다. 그 기준은 FSD 공식 문서를 따른다.
  - 이 스킬의 계층 폴더와 계층 검사 템플릿은 FSD 프런트엔드에 덮어씌우지 않는다. 슬라이스별 공개 API를 표현하지 못하기 때문이다.
  - 책임 규칙은 그대로 지킨다. 업무 규칙은 UI 이벤트 핸들러가 아니라 `model`에, 외부 호출과 DTO 변환은 `api` 세그먼트에 둔다. 순수 계산은 프레임워크·IO 없이 테스트한다.
  - FSD의 entities 폴더에 React UI가 있으면 그 슬라이스 전체를 순수 Domain으로 보지 않는다.
  - 백엔드와 별도 서버 코드는 이 스킬의 계층을 쓴다.
- **`fe-architecture: 클린 아키텍처 계층`인 경우**: 프런트엔드에도 위 계층을 쓴다.
- **결정도 FSD 구조도 없는 경우**: FSD를 자동으로 추가하지 않는다. 인터뷰에서 묻는다.

## 설계 검증

- Domain 테스트는 DOM·네트워크·DB 없이 실행한다.
- 유스케이스 테스트는 메모리 구현/가짜 포트를 주입하고 업무 결과와 오류를 검증한다.
- 어댑터는 경계 변환·계약을 테스트한다. 사용자 흐름은 필요한 통합/E2E 테스트로 확인한다.
- import 검사 통과만으로 책임 배치나 업무 규칙이 옳다고 간주하지 않는다.
- 테스트를 쓰는 곳과 mock 기준은 검증 기준 3절을 따른다. 포트가 mock을 두는 경계다.

근거: [Clean Architecture 원문](https://blog.cleancoder.com/uncle-bob/2012/08/13/the-clean-architecture.html). 구체적인 폴더명·public API·형제 외부 계층 분리는 이 스킬의 엄격한 기본 관례다.
