# CI 설정 (GitHub Actions)

인터뷰에서 "CI: GitHub Actions"를 고른 프로젝트에 적용한다. 목표는 로컬과 같은 `verify` 진입점이 push·PR마다 원격에서 돌고, 실패가 실패로 남는 것이다.

## 절차

1. **진입점 확인**: `package.json`에 `verify`가 없으면 clean-architecture의 [명령 연결](../../clean-architecture/references/typescript-enforcement.md) 의미대로 만든다. 기본은 `check`(arch → lint → typecheck → typecheck:core) → (있으면) `build` → `test:ci`다. 없는 명령을 이어 붙이지 않는다. 네이티브 빌드처럼 리눅스 러너에서 돌 수 없는 단계는 넣지 않고 그 사실을 `CLAUDE.md`와 보고에 적는다.
2. **로컬 실행**: `verify`를 로컬에서 실행해 통과(또는 현재 실패 원인)를 확인한다. 실패하는 상태로 CI를 켜면 그 실패를 정리 태스크로 계획에 넣는다.
3. **워크플로우 추가**: [템플릿](../assets/ci/github-verify.yml)을 `.github/workflows/verify.yml`로 복사하고 `# PACKAGE MANAGER`·`# NODE` 표시 줄만 프로젝트에 맞춘다. lockfile 고정 설치(`--frozen-lockfile`·`npm ci`·`--immutable`)를 유지한다. `.nvmrc`가 없으면 `node-version`에 로컬과 같은 메이저 버전을 적는다. 기본 브랜치가 `main`이 아니면 `branches`를 바꾼다.
4. **템플릿 액션 버전**: 템플릿은 2026-11-20에 확인한 메이저 버전(`actions/checkout@v7`, `actions/setup-node@v7`, `pnpm/action-setup@v6`)이다. 적용할 때 `gh api repos/<owner>/<repo>/releases/latest`로 최신 메이저를 확인하고 템플릿도 함께 갱신한다.
5. **비밀값**: 워크플로우에 토큰·DSN을 적지 않는다. 필요하면 GitHub 저장소 Secrets 이름만 참조하고, 값 등록은 사용자가 한다.
6. **커밋**: `verify` 스크립트·워크플로우·`CLAUDE.md` 기록을 한 커밋으로 남긴다. 실행 기록이 있는 저장소라면 필수 검사 전에 마친다.

## 외부 동작은 따로 확인

- **push**: 워크플로우는 push해야 돈다. push는 사용자 요청이나 확인이 있을 때만 한다.
- **원격 실행 확인**: push 후 `gh run list --workflow verify.yml --limit 1`·`gh run view <id>`로 실제 결과를 확인한다. 확인 전에는 "CI 파일 작성"까지만 보고하고 "CI 통과"라고 하지 않는다.
- **브랜치 보호**: `verify`를 필수 check로 지정하는 일은 GitHub 설정 변경이므로 사용자 확인을 따로 받는다. 지정하지 않았으면 "필수 check 아님"이라고 보고한다.

## 금지

`continue-on-error`, `|| true`, 실패 무시 옵션, 테스트 0개 통과 옵션, 로컬과 다른 약한 명령을 CI에서만 쓰기. 테스트가 flaky하면 CI 재시도로 숨기지 말고 원인을 고친다.
