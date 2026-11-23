---
name: mongrong-branch-strategy
description: mongrong은 release가 배포 브랜치. 작업은 release에서 브랜치를 따서 하고 main·release에 직접 커밋하지 않는다
metadata:
  node_type: memory
  type: project
  originSessionId: 9a211bb1-b452-4a20-82e7-8c4064ae0a00
  modified: 2026-11-20T07:01:09.967Z
---

mongrong(~/workspace/mongrong, GitHub knut15/mongrong)의 배포 브랜치는 `release`다(2026-11-20 생성, 당시 main과 같은 af551f0). 기능·수정·시험 작업은 `release`에서 브랜치를 따서 한다(예: `test/sentry-routine-e2e`, 예약 작업의 `fix/sentry-<id>`). Sentry 자동 수정 예약 작업도 `release`를 기준 브랜치로 본다.

**Why:** 2026-11-20 시험용 버그를 main에 바로 커밋했다가 사용자가 "왜 main에 직접 작업해?"라고 지적하고 "release 브랜치를 만들고 release가 배포 브랜치 역할을 하도록해"라고 정했다.

**How to apply:** 커밋 전에 현재 브랜치를 확인하고, main이나 release면 먼저 브랜치를 딴다. 합치기는 PR로 하며 merge는 사용자가 한다. [[commit-per-task]]의 태스크 단위 커밋은 작업 브랜치에서 한다.
