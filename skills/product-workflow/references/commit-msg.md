# 커밋 메시지 규칙 강제

인터뷰에서 "커밋 메시지 규칙 강제"를 고른 프로젝트에 적용한다. 규칙 출처는 [Commit 메시지 규칙 (wikidocs 332862)](https://wikidocs.net/332862)이다(2026-11-20 사용자가 붙여 준 본문 기준).

## 규칙

| 항목 | 기준 | 출처 |
| --- | --- | --- |
| 제목 형식 | `타입: 변경 내용` — 콜론 뒤 한 칸, 설명은 비우지 않음 | 문서 |
| 타입 | `feat`(새 기능), `fix`(버그 수정), `docs`(문서), `style`(기능 변경 없는 스타일), `refactor`(구조 개선), `test`(테스트), `chore`(빌드 설정 등 기타) — 소문자만 | 문서 |
| scope | 쓰지 않음(`feat(auth): …` 거부) | 문서에 없음 → 형식 그대로 |
| 모호한 메시지 | `update code`, `fix bug`, `fix: 버그 수정`, `feat: update` 같은 설명 거부 | 문서의 나쁜 예 |
| 본문 | 있으면 제목 다음 줄을 비움(꼬리말 `Co-Authored-By` 포함) | git 관례(추가) |
| 예외 | git이 만드는 `Merge …`, `Revert "…"`, `fixup!`, `squash!`, `amend!` | git 관례(추가) |

"한 Commit에 하나의 작업"처럼 의미에 관한 규칙은 도구로 판정하지 않는다. Claude가 커밋을 나눌 때 지킨다.

## 설치 절차

1. [검사기](../assets/commit-msg/commit-msg)를 저장소의 `.githooks/commit-msg`로 복사하고 실행 권한을 준다(`chmod +x`). 기존 훅 관리 도구가 있으면 그것을 우선한다.
   - husky: `.husky/commit-msg`에서 `.githooks/commit-msg "$1"`를 호출한다.
   - lefthook·pre-commit 등: 같은 방식으로 `commit-msg` 단계에 연결한다.
2. 훅 경로를 켠다: `git config core.hooksPath .githooks`(훅 관리 도구를 쓰면 생략). 이 설정은 각 사람의 로컬에만 저장되므로, JS 프로젝트이고 기존 `prepare` 스크립트·훅 도구가 없으면 `package.json`에 `"prepare": "git config core.hooksPath .githooks"`를 넣는다. 그 밖의 프로젝트는 `CLAUDE.md`와 README에 이 명령을 적는다.
3. 확인: 임시 파일로 훅을 직접 실행한다. 프로젝트에 시험 커밋을 만들지 않는다.
   ```bash
   printf 'update code\n' > /tmp/msg && .githooks/commit-msg /tmp/msg   # 오류 메시지와 함께 1로 끝나야 함
   printf 'feat: 로그인 기능 추가\n' > /tmp/msg && .githooks/commit-msg /tmp/msg   # 0으로 끝나야 함
   ```
4. CI가 있으면(`ci: GitHub Actions`) `--no-verify`로 건너뛴 커밋도 잡도록 PR 검사를 추가한다. checkout에 `fetch-depth: 0`이 필요하다.
   ```yaml
   - name: commit messages
     if: github.event_name == 'pull_request'
     run: .githooks/commit-msg --range "${{ github.event.pull_request.base.sha }}..${{ github.event.pull_request.head.sha }}"
   ```
5. `.githooks/`, `package.json` 변경, `CLAUDE.md` 기록을 **규칙을 지킨 메시지**로 커밋한다(예: `chore: 커밋 메시지 규칙 검사 훅 추가`).

## 이후 Claude의 커밋

이 프로젝트에서는 Claude가 만드는 모든 커밋도 이 규칙을 따른다. 기능 이름과 TASK ID는 설명에 넣는다(예: `feat: info-overlay TASK-001 사진 정보 반투명 레이어`). 설명은 한국어로 쓰고, `Co-Authored-By` 같은 꼬리말은 빈 줄 뒤에 둔다. 훅이 커밋을 거부하면 `--no-verify`로 우회하지 않고 메시지를 고쳐 다시 커밋한다.
