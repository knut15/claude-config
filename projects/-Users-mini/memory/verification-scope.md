---
name: verification-scope
description: "Verify by kind of change: UI/design-only is not verified, state/logic verifies only the related part, full test once per feature, sweep once a day"
metadata:
  node_type: memory
  type: feedback
  originSessionId: 6c037fd0-ed5a-4b5c-a5a1-501ec262dd9f
  modified: 2026-11-23T02:23:08.544Z
---

Verify only as much as the change needs. A change that touches only screens or design (architecture unchanged) is not verified at all: no tests, screenshots, design-case runs, or builds. A change to state or logic verifies only the related part (the changed module's test file and types). The full test suite runs once at the end of a feature. Other finished features' records are re-verified once at the end of the day with `python3 ~/.claude/skills/implement-plan/scripts/execution.py sweep`.

**Why:** On 2026-11-18 the user found each small change took ~20 minutes because all 15 mongrong records were re-verified every time ("작은 수정은 그 기능의 검사와 전체 테스트 한 번만 돌리고, 15개 전체 재검증은 하루 작업을 마칠 때 한 번만"). On 2026-11-23, after a harness review showed 2,126 real check runs for 331 planned checks with about one real regression caught, the user said: "아키텍처가 변경되지 않고 ui만 바뀌거나 디자인적인 이슈는 검증하지 않는다. 상태를 변경하게된다면 관련된 부분만 검증한다. 전체적으로 검증을 줄이는데 목적이 있다."

**How to apply:** The rule lives in `~/.claude/skills/implement-plan/references/verification.md` (plan task `kind`: ui / state / architecture; `touches` limits what goes stale; `execution.py run` reuses a pass on identical content). Do not add verification on UI-only work "to be safe"; report "검증하지 않음" in one line instead. Verify exactly what the user asks to have checked. The automatic lint/architecture feedback from the edit hooks still applies (my reading: the user asked to cut verification runs, not to remove those hooks). The Stop hook blocks only for the active record and warns about others; report a pending sweep instead of running it. Related: [[commit-per-task]].
