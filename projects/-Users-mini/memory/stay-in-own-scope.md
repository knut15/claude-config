---
name: stay-in-own-scope
description: "훅이 다른 프로젝트(예: mongrong)의 낡은 근거로 막아도 그 프로젝트는 건드리지 않고 내 작업만 한다"
metadata:
  node_type: memory
  type: feedback
  originSessionId: c56ae591-8432-43f3-af04-95d9e3664726
  modified: 2026-11-19T06:00:17.252Z
---

Stop 훅 등이 이번 세션과 무관한 다른 프로젝트의 실행 기록(낡은 근거 등)을 이유로 막아도, 그 프로젝트의 검사 재실행·상태 변경·수정을 하지 않는다. 내 작업 범위만 처리하고 무관하다고 한 줄로 보고한다.

**Why:** 사용자가 "mongrong은 신경쓰지마 니꺼나해"라고 함(2026-11-19). 다른 세션/도구가 작업 중인 프로젝트에 끼어들면 그 작업을 방해한다.

**How to apply:** 훅 경고가 이번 세션이 만들지 않은 변경 때문인지 확인하고, 그렇다면 손대지 않고 보고만 한다. 관련: [[report-stalls-proactively]]
