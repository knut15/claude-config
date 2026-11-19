# React 구현 기준

React 웹 태스크에서 해당하는 절을 적용한다. 패키지 버전, 라우터(App/Pages), 빌드 도구와 기존 계약을 먼저 확인하고 버전 의존 동작은 공식 문서로 확인한다. 요청 범위를 넘어 프레임워크를 바꾸거나 기존 화면 전체를 재작성하지 않는다.

## 렌더링과 hydration

- 라우트별 SEO·초기 표시·개인화·데이터 최신성·상호작용을 기준으로 SSR/CSR/정적 생성/ISR을 선택한다. SSR은 요청 시 서버 렌더링, CSR은 클라이언트 렌더링, ISR은 캐시된 정적 결과의 재검증이다. ISR을 사용자마다 실시간으로 새 HTML을 만드는 방식으로 취급하지 않는다. 캐시 키·재검증 시점·실패 시 오래된 데이터 허용 여부를 기록한다.
- Server Component/Client Component 경계와 SSR/CSR을 혼동하지 않는다. 'use client'만으로 서버 초기 렌더링이 사라지지 않는다. 브라우저 API·이벤트·상태가 필요한 최소 경계를 Client Component로 두고 서버 전용 코드·비밀값은 클라이언트 번들로 보내지 않는다. 서버에서 클라이언트로 넘기는 props는 해당 프레임워크의 직렬화 계약을 따른다.
- 서버 HTML과 클라이언트 첫 렌더가 일치하도록 한다. Date.now/Math.random/로케일·시간대·window/localStorage 읽기로 첫 출력이 갈리지 않게 서버에서 확정한 초기값 또는 안정된 placeholder를 사용한다. 브라우저 전용 동작은 마운트 후 실행하고 초기 깜빡임도 확인한다. suppressHydrationWarning이나 SSR 끄기로 원인을 덮지 않는다.
- 인증·사용자별 응답은 다른 사용자와 캐시를 공유하지 않는다. SSR 상태 저장소와 QueryClient는 요청별로 격리하고, 서버 초기 데이터·dehydrate/hydrate·클라이언트 캐시의 키와 직렬화 규칙을 맞춘다. 서버에서 갱신한 데이터가 어느 캐시를 무효화하는지 구분한다.

## 상태 소유권과 데이터 변환

- 서버 상태는 TanStack Query, 공유 클라이언트 상태는 Zustand, 폼 상태는 React Hook Form, 지역 UI 상태는 useState/useReducer, 공유 가능한 탐색 조건은 URL을 기본 소유자로 둔다. 같은 데이터를 여러 저장소에 복제해 동기화하는 설계를 피한다.
- 같은 역할의 기존 라이브러리(SWR, Redux, Formik 등)가 있으면 그것을 따르고 같은 역할의 라이브러리를 하나 더 들이지 않는다. 해당 역할을 맡은 라이브러리가 없을 때만 세 라이브러리를 기본 선택으로 쓴다. 새 런타임 의존성은 계획에 태스크·검사로 들어 있거나 사용자가 확인한 경우에만 실제 패키지 매니저·lockfile과 호환 버전으로 추가하고 검증한다. 계획에 없으면 추가하지 말고 계획 수정(재검증·`sync`)이나 사용자 확인을 먼저 거친다. 해당 상태가 없는 태스크에 무의미한 store/query/form을 만들거나, 기존 기술 스택 전면 교체를 암묵적으로 진행하지 않는다. 큰 마이그레이션이 필요하면 영향과 범위를 명시한다.
- props/state로 계산 가능한 값은 렌더 중 순수하게 파생한다. useEffect로 복사한 상태를 또 저장하지 않는다. 비싼 계산은 측정하거나 명확한 비용 근거가 있을 때 메모화하며 useMemo/useCallback을 정확성 보장 장치로 삼지 않는다.
- API DTO → 도메인 → 화면 모델의 변환은 경계의 순수 매퍼로 분리한다. null/빈값, enum 미지값, 날짜·시간대, 단위·정밀도·ID 규칙을 계약에 명시하고 검증한다. TypeScript 타입 단언으로 런타임 검증을 대신하거나 누락·오류를 정상 빈 데이터로 숨기지 않는다.
- 불변 업데이트와 이전 상태 기반 갱신을 사용한다. 비동기 응답의 도착 순서가 사용자의 최신 의도를 덮지 않도록 요청 식별·취소·최신 응답 적용 조건을 정한다. Effect는 외부 시스템 동기화용이며 구독·타이머·요청의 정리와 Strict Mode 재실행에 안전해야 한다.

## 측정 기반 렌더링 성능 개선

- 실제 사용 흐름과 대표 데이터로 변경 전 기준을 측정한다. React DevTools Profiler로 비싼 계산과 방지 가능한 자식 재렌더를 구분하고, 지역 상태의 위치·구독 범위·불필요한 Effect 연쇄를 먼저 살핀다. 네트워크 지연·서버 캐시·브라우저 레이아웃 병목은 React 메모화와 구분해 해당 계층에서 해결한다.
- `useMemo`는 비용이 확인된 순수 계산 결과, `useCallback`은 메모화된 자식 등 실제 소비자가 참조 안정성을 활용하는 함수, `memo`는 동일 props에서 생략할 가치가 확인된 컴포넌트 렌더에 적용한다. 새 객체·배열·함수 props가 경계를 매번 깨는지 확인하고 필요한 경계만 안정화한다. `memo`도 자신의 state나 사용하는 Context 변경에 따른 렌더를 막지 않는다.
- 의존성 배열에는 읽는 반응형 값을 빠짐없이 넣고 stale closure를 만들지 않는다. 계산 안에 부수 효과를 넣거나 캐시 유지에 동작의 정확성을 의존하지 않는다. 모든 함수·컴포넌트에 일괄 적용하지 않고, 캐시·비교·유지보수 비용보다 실익이 없으면 추가하지 않는다.
- 같은 데이터·상호작용·기기·빌드 및 측정 조건으로 여러 번 비교한다. Profiler의 커밋별 렌더링 소요 시간(actualDuration 등) 또는 해당 사용자 상호작용의 지연 시간을 기록한다. 개발 모드/Strict Mode와 프로덕션·프로파일링 빌드 차이, 측정 자체의 비용을 구분하며 렌더 횟수 감소만으로 체감 개선을 주장하지 않는다.
- 변경 후 동일 동작·최신 값 반영·오류 처리를 기존 태스크 검증으로 재확인하고 측정 조건과 전후 결과를 근거에 연결한다. 별도 중복 테스트 목록을 만들지 않는다. 측정하지 못했으면 최적화 가설/미검증으로 보고하고 성능 향상을 확정하지 않는다.

### 예시: 검색 목록과 상세 선택의 렌더 경계

아래는 측정으로 목록 계산/재렌더 비용이 확인된 경우의 예시다. 모든 목록에 기본 적용하는 템플릿이 아니다. `applicants`는 호출자가 불변 데이터로 전달한다.

```tsx
'use client';

import { memo, useCallback, useMemo, useState } from 'react';

type Applicant = { id: number; name: string };
type ListProps = {
  applicants: readonly Applicant[];
  onSelect: (id: number) => void;
};

export const ApplicantList = memo(function ApplicantList({
  applicants, onSelect,
}: ListProps) {
  return (
    <ul aria-label="검색된 지원자">
      {applicants.map((applicant) => (
        <li key={applicant.id}>
          <button type="button" onClick={() => onSelect(applicant.id)}>
            {applicant.name}
          </button>
        </li>
      ))}
    </ul>
  );
});

export function ApplicantSearch({
  applicants,
}: { applicants: readonly Applicant[] }) {
  const [keyword, setKeyword] = useState('');
  const [selectedId, setSelectedId] = useState<number | null>(null);
  const filtered = useMemo(() => {
    const query = keyword.trim().toLowerCase();
    return applicants.filter((item) => item.name.toLowerCase().includes(query));
  }, [applicants, keyword]);
  // 안정적인 React setter만 사용하므로 빈 의존성 배열이 맞다.
  const selectApplicant = useCallback((id: number) => setSelectedId(id), []);
  const selected = selectedId === null
    ? null
    : applicants.find((item) => item.id === selectedId) ?? null;

  return (
    <section aria-label="지원자 검색">
      <label>
        이름 검색
        <input value={keyword} onChange={(event) => setKeyword(event.target.value)} />
      </label>
      <ApplicantList applicants={filtered} onSelect={selectApplicant} />
      <p role="status">
        {selectedId === null
          ? '지원자를 선택하세요.'
          : selected === null ? '선택한 지원자가 없습니다.' : `선택: ${selected.name}`}
      </p>
    </section>
  );
}
```

- 검색어 또는 `applicants` 참조가 바뀌면 필터 계산과 목록 렌더가 다시 일어나는 것이 정상이다. 상세 선택만 바뀌고 `applicants` 참조가 유지되면 `filtered`와 `selectApplicant` props가 같아서 목록 렌더를 생략할 수 있다. 부모가 매번 새 배열을 만들거나 원본을 제자리 변경하지 않는지 확인한다. `selectedId === null`로 검사하므로 ID `0`도 유효하다.
- 이 예시의 행 버튼 콜백은 목록 내부에 있어 부모→목록의 memo 경계를 깨지 않는다. 선택 표시를 행에도 추가한다면 선택 상태 역시 목록에 전달해야 하므로 필요한 재렌더를 막아서는 안 된다. 상태·props·Context를 콜백에서 새로 읽으면 의존성도 갱신한다.
- 비교 기준은 같은 목록·검색·상세 선택 흐름에서 `memo`를 제거하고 필터/콜백을 직접 계산하는 버전이다. 위 기준대로 Profiler 렌더 시간이나 상호작용 지연을 전후 비교하고 동작이 같은지 확인한다. 이 예시를 추가한 것만으로 실제 앱의 성능 향상을 입증한 것은 아니다.

## 인터페이스 중심 계약과 조합

- UI는 유스케이스/포트에 의존하고 HTTP·스토리지·서드파티 SDK는 어댑터로 분리한다. 입력/출력, 성공·실패 결과, 취소·재시도·멱등성 책임과 단위·nullable 의미를 명시한다. 도메인/애플리케이션에 React·Zustand·Query·폼 라이브러리 타입을 끌어들이지 않는다. 상위 조립 지점에서 구현을 주입한다.
- 인터페이스 중심이라는 말은 모든 함수에 interface 키워드나 범용 Repository를 추가하라는 뜻이 아니다. 교체·테스트가 필요한 외부 경계에 최소 계약을 두고, 구현이 계약을 지키는지 어댑터/통합 테스트로 확인한다.
- props는 기본적인 명시적 의존성 전달 수단이다. 전달만 하는 깊은 중간 계층이 반복되면 상태 위치 조정, children/slot 합성을 먼저 검토하고 범위가 좁은 Context나 selector 기반 Zustand를 선택한다. props drilling을 없애려고 모든 상태를 전역화하지 않는다.
- 재사용 로직은 custom hook을 기본 선택으로 하되 호출자마다 상태가 독립적임을 구분한다. render props는 호출자가 렌더링을 제어하는 조합에, HOC는 기존 라이브러리/횡단 관심사 계약에 맞을 때 사용한다. 새 HOC를 렌더 안에서 생성하지 않고 props 충돌·ref 전달·컴포넌트 정체성을 확인한다. 한 문제에 세 패턴을 겹쳐 쓰거나 hooks를 조건부 호출하지 않는다.

## 라이브러리별 구현 규칙

### Zustand
- UI/세션 내 공유 상태와 명시적 action만 둔다. 서버 응답 전체나 폼 입력을 습관적으로 복제하지 않는다. 컴포넌트는 필요한 조각만 selector로 구독하고 안정적인 selector 결과/equality를 사용해 불필요한 재렌더를 줄인다.
- SSR에서 프로세스 전역 singleton을 사용자 간 공유하지 않는다. 서버 초기값과 클라이언트 초기값을 일치시킨다. persist 저장소의 hydration 완료 전후 화면과 로그아웃/계정 전환 시 초기화·버전 마이그레이션을 확인한다. 비밀값을 localStorage에 저장하지 않는다.

### TanStack Query
- queryKey에 결과를 바꾸는 ID·필터·정렬·페이지·사용자 범위를 포함한다. queryFn에서 전달되는 signal을 네트워크 계층으로 전파한다. staleTime/gcTime/retry/refetch 정책은 제품 최신성·실패 비용에 맞춘다.
- mutation 성공 후 실제 변경 범위의 캐시를 갱신/무효화한다. 낙관적 갱신은 취소→이전값 확보→갱신→실패 복원→재검증을 구성하되 동시 mutation에서 오래된 rollback이 새 결과를 지우지 않도록 직렬화/버전/대상별 정책을 정한다. 비멱등 쓰기에는 무조건 재시도를 적용하지 않는다.
- loading/pending·빈 결과·실패·백그라운드 재조회·페이지 전환 상태를 구분한다. SSR prefetch와 클라이언트 queryKey를 맞추고 요청별 QueryClient 및 안전한 직렬화를 사용한다.

### React Hook Form
- register/Controller는 입력 컴포넌트의 controlled/uncontrolled 계약에 맞춘다. defaultValues와 서버 데이터 수신 후 reset 기준을 정해 사용자가 수정 중인 값을 재조회가 덮지 않게 한다.
- handleSubmit 경로에 검증과 제출을 모으고 Promise를 반환/await해 isSubmitting이 실제 요청 기간을 반영하게 한다. 버튼 onClick과 form onSubmit에서 같은 요청을 두 번 실행하지 않는다. 서버 필드 오류와 전체 오류를 구분하고 접근 가능한 label·오류 연결·첫 오류 포커스를 확인한다.
- 숫자/날짜/빈 문자열 변환과 스키마 검증의 순서를 정한다. 동적 필드는 stable key와 등록 해제 정책을 확인하고, 전체 watch 대신 필요한 구독만 사용한다. 저장 성공/취소/재진입의 dirty·touched·기본값 초기화 기준을 테스트한다.

## 중복 실행·경합 방지

- 제출 버튼 비활성화와 진행 상태 표시를 제공하되 React state 갱신만을 잠금으로 믿지 않는다. 같은 프레임의 빠른 클릭·Enter·클릭+submit·반복 이벤트에도 중복 mutation이 실행되지 않게 첫 await 전에 요청 경계에 동기적 잠금(ref 등)을 두고 finally에서 해제한다. handleSubmit/isSubmitting 자체가 중복 실행을 막아 준다고 가정하지 않는다. 검증 실패·네트워크 실패·취소 뒤 재시도 가능 상태를 복구한다.
- debounce는 검색 입력 최적화이지 결제/주문/저장의 중복 방지 보장이 아니다. 중요한 쓰기는 서버 멱등성 키/고유 제약/트랜잭션 등 서버 계약까지 연결한다. 클라이언트 잠금은 다른 탭·기기와 재전송을 막지 못한다. 취소가 서버 실행 취소를 보장하지 않으므로 결과가 불명확한 요청은 조회/멱등 재시도로 확인한다.
- 대상별 동시에 허용할 작업과 배타적으로 막을 작업을 구분한다. 페이지 이동·언마운트·오래된 응답·계정 전환 뒤 상태 업데이트나 캐시 오염을 막는다.

## 태스크 검증에 연결

관련 수용 기준과 계획의 checks에 실제 테스트를 연결한다. checks를 추가·변경할 때는 계획을 수정하고 다시 검증한 뒤 `sync`한다. 실행 기록을 직접 고치거나 계획에 없는 명령을 근거로 쓰지 않는다. 모든 태스크에 모든 테스트를 기계적으로 추가하지 말고 변경 위험에 맞춰 선택한다.

- 서버 출력과 첫 클라이언트 렌더 일치, hydration 경고, 요청 간 사용자 상태 격리, 캐시 재검증/실패 동작.
- 마우스 연타·Enter·클릭+submit 시 쓰기 횟수, 실패 후 재시도, 멱등키 재전송, 동시 요청/응답 역전과 낙관적 롤백.
- DTO 경계값·null·미지 enum·날짜 변환, 포트와 실제 어댑터 계약.
- 폼 검증/서버 오류/dirty 유지/리셋, Zustand persist hydration, queryKey 변화·재조회·계정 전환 캐시 격리.
- 사용자 상호작용·접근성·브라우저 콘솔과 실제 화면을 확인한다. 렌더 횟수나 memo 유무만으로 성능 개선을 주장하지 않고 필요한 경우 측정한다.

## 공식 문서 확인 지점

현재 설치 버전에 해당하는 문서를 사용한다. 아래 링크는 참고 시작점이며 패키지 설치·마이그레이션 완료의 근거가 아니다.

- React 상태/Effect: https://react.dev/learn/you-might-not-need-an-effect
- React hydration: https://react.dev/reference/react-dom/client/hydrateRoot
- Next.js 서버/클라이언트: https://nextjs.org/docs/app/getting-started/server-and-client-components
- Next.js ISR: https://nextjs.org/docs/app/guides/incremental-static-regeneration
- Next.js 캐시: https://nextjs.org/docs/app/guides/caching
- Zustand Next.js: https://zustand.docs.pmnd.rs/learn/guides/nextjs
- TanStack Query SSR: https://tanstack.com/query/latest/docs/framework/react/guides/ssr
- TanStack Query 스트리밍 SSR: https://tanstack.com/query/latest/docs/framework/react/guides/advanced-ssr
- React Hook Form: https://react-hook-form.com/docs/useform/handlesubmit
