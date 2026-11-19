---
name: korean-everywhere-lean-scope
description: All user-facing text including AskUserQuestion dialogs must be Korean; keep demo/small requests lean instead of running the full heavy workflow
metadata:
  node_type: memory
  type: feedback
  originSessionId: 0acc93cb-b356-4d7a-bbc4-12099ee8fb8a
  modified: 2026-11-19T02:13:59.245Z
---

Write every user-facing text in Korean, including AskUserQuestion questions/options and progress notes — not just the final reply. For small or demo requests, don't pile on extra tooling, docs, and verification layers without saying how big the work will get.

**Why:** On 2026-11-19, while building a CSR/SSR/ISR demo in ~/workspace/my-app, the question dialogs were written in English and the full workflow (PRD, plan, architecture/design checks, Playwright, many files) ran on a simple demo. The user said "왜 영어로 대답하고 있고.. 뭘 잔뜩 만드냐고. 한글로 말해".

**How to apply:** Write tool call descriptions (Bash `description`, Agent `description`, etc.) in Korean too — the user sees them on screen. On 2026-11-19 the user said "한국어로 하라고" again even after replies were in Korean, because the tool descriptions were in English. Check the language of every question dialog before sending it. For demo/learning projects, first share the scope in one or two lines in Korean (e.g. "pages 3 + simple tests") and get agreement before adding heavy tooling. Related: [[commit-per-task]], [[verification-scope]].
