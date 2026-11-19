---
name: report-stalls-proactively
description: "Monitor long background jobs and tell the user immediately when they stall or fail, without waiting to be asked"
metadata:
  node_type: memory
  type: feedback
  originSessionId: 44e67fb2-b856-44bc-80a5-f226ff644135
  modified: 2026-11-18T01:28:04.840Z
---

Watch long-running background work (builds, installs) and tell the user right away when it stalls, fails or needs a decision. Do not end the turn and sit idle until the user asks.

**Why:** On 2026-11-18 an iOS build sat stuck in `pnpm install` for 35 minutes. The user found out only by asking, and called that unacceptable ("멈췄으면 알려줘야지... 왜 꼭 물어보기 전까지 멍청히 있어").

**How to apply:** After starting a long background job, attach a Monitor or until-loop that checks for progress or a stall, or check back yourself within a few minutes. When there is no progress, diagnose and act, then report what happened and the next step without being asked.
