---
name: verification-scope
description: Per change run only that feature's checks plus the full test once; re-verify all records once a day with execution.py sweep
metadata:
  type: feedback
---

For a change, run only that feature's planned checks and the full test suite once (about 3–4 minutes). Do not re-run every other feature's execution record after each change; run `python3 ~/.claude/skills/implement-plan/scripts/execution.py sweep` once at the end of the day's work and commit the result.

**Why:** On 2026-11-18 the user found each small change took ~20 minutes because all 15 mongrong records were re-verified every time, and said "작은 수정은 그 기능의 검사와 전체 테스트 한 번(3~4분)만 돌리고, 15개 전체 재검증은 하루 작업을 마칠 때 한 번만".

**How to apply:** The Stop hook now blocks only for the active record and warns about others; report pending sweep instead of running it. Save screenshots into the repo before running the final checks. Related: [[commit-per-task]].
