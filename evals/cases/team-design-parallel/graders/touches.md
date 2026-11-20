---
type: llm
focus: { source: file, path: docs/plans/coupon.tasks.json }
---
This is the task manifest the team produced. PASS only if every object in its "tasks" array has a "touches" array with at least one path or glob string. FAIL if any task has no "touches" key or an empty one, or if the file is not a task manifest.
