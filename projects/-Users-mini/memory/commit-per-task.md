---
name: commit-per-task
description: "User wants a git commit after every finished task, with tasks defined in the plan before work starts"
metadata:
  node_type: memory
  type: feedback
  originSessionId: 9a211bb1-b452-4a20-82e7-8c4064ae0a00
  modified: 2026-11-18T07:46:08.093Z
---

Commit after each finished (verified) task, and make sure the work is broken into tasks before starting. This overrides the default "commit only when asked" for app work such as ~/workspace/mongrong.

**Why:** On 2026-11-18 the user found nothing had been committed across many mongrong features and said "하나의 작업마다 커밋하고 테스크 만들어".

**How to apply:** For each change, write the plan tasks (docs/plans/<feature>.tasks.json) first. When a task reaches verified, commit only that task's files with a message naming the feature and TASK ID. Pushing still needs a separate request.
