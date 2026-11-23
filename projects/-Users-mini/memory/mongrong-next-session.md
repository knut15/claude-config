---
name: mongrong-next-session
description: mongrong 다음 세션 인계(2026-11-20 밤) — PR #4·#5 병합 완료, 아이폰 설치 완료, 남은 것은 일괄 재검증과 실기기 확인·정리
metadata:
  type: project
---

2026-11-20 밤 기준 인계다.

## 상태
- 저장소 `~/workspace/mongrong`, 배포 브랜치 `release`(`f555a47`, PR #5 병합). 작업은 release에서 브랜치([[mongrong-branch-strategy]]). 커밋 메시지 `타입: 변경 내용`, CI `pnpm verify`.
- **병합 완료**: PR #4(카메라 프레임 모델·노출), PR #5(와이드 위치·토이 필름 3종·접사·렌즈 필터 + 탭 다듬기 + 라벤더 테마 + ND 1/3 세기). 사용자가 "pr 병합까지 완료"라고 해서 이번에는 Claude가 Chrome으로 병합했다(평소에는 사용자가 병합).
- **아이폰**(iPhone 15 Pro, UDID 00008130-001474540C41001C)에 병합된 release의 Release 빌드를 설치했다. 사용자의 실기기 확인 결과는 아직 못 들었다.
- 문서: `docs/prd/toy-macro-lens-wide.md`, `docs/prd/tab-polish.md`, 각 `docs/plans/*.{md,tasks.json,execution.*,review.md}`, 캡처 `docs/verify/T1~T9`, `P1~P6`.
- 시안 캔버스: https://claude.ai/artifact/1MDreGAFkgqNrdXxidvJiD (셋째·넷째 줄).

## 남은 것
- `execution.py sweep`(모든 기능 기록 일괄 재검증): 2026-11-20 밤에 시작했는지와 결과를 확인한다. 전체 테스트가 여러 번 돌아 1시간 가까이 걸릴 수 있다. 결과로 바뀐 `docs/plans/*.execution.json`은 release에 직접 커밋하지 말고 브랜치 + PR로 올린다.
- 직접 확인 못 한 것: 밝은 테마·큰 글자 설정, 접사를 켠 저장 파일, 16:9보다 넓은 사진의 좌우 끌기, ND 약해진 화면.
- 정리(사용자 확인 필요): PR #3(Sentry 시험 Draft) 닫기, 시험용 원격 브랜치(test/sentry-routine-e2e, -2, fix/sentry-mongrong-5, -7), 병합된 작업 브랜치 삭제.
- Sentry 예약 작업 `trig_01SQD6PwCFqd34tdvnfCYuFm`: 기준 브랜치 release, 매시 21분.

## 사용자가 정한 것(되묻지 않는다)
- 필름 이름은 '토이'(상표 '홀가' 안 씀), 토이 3종. 접사 포인터 불투명도 점선 0.3·흰 점 안 0.1·흰 점 0.4·링 0.2. 접사 흐림 정도는 눈금 좌우 끌기도 됨.
- 탭 이름은 영어(Filter·Effect·Edit), 공유 아이콘은 원 세 개가 선으로 이어진 모양, 조작 카드는 이름 없이 값만 가운데·낮게, 카드와 탭 줄 간격 12.
- 접사 패드는 접사 타일을 볼 때만 뜨고(그동안 페이지 점 대신 "접사 편집 중에는 사진을 넘길 수 없어요"), 프레임 타일을 고르면 패드가 내려간다(효과는 유지).
- ND2·ND4·ND8 = 1/3·2/3·1스톱. 몽롱 테마 강조색 라벤더 `#B9A5F7`(날짜 각인은 주황 그대로).

## 작업하며 배운 것
- `execution.py init`은 반드시 `--root ../..`를 준다(안 주면 `docs/plans`가 루트가 된다).
- 렌더 테스트(`tests/infrastructure`)가 들어간 검사는 10분 넘게 걸린다. 백그라운드로 돌린다. 코드를 또 바꿀 거면 돌던 검사는 멈추고 마지막에 한 번 돌린다.
- 사용자가 시뮬레이터를 같이 쓸 때가 있다. 상태는 접근성 값(`idb ui describe-all`)으로 확인한다.
- RNTL에서 `role="radiogroup"`만 있는 View는 `queryByRole`로 잡히지 않는다(빈 확인이 된다). 이름으로 찾는다.

**How to apply:** 새 세션에서 mongrong을 이어갈 때 이 문서를 먼저 읽고, 실기기 확인 결과와 sweep 결과부터 확인한다. 끝나면 갱신하거나 지운다.
