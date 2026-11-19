# 출처와 이식 범위

확인일: 2026-11-17. 이 스킬의 실행 지침은 상위 SKILL.md와 연결된 양식·검토 기준이다. 외부 스킬의 전체 워크플로를 설치한 것이 아니다.

## Matt Pocock

- 저장소: https://github.com/mattpocock/skills
- 확인한 경로: skills/engineering/to-spec/SKILL.md
- 원문: https://github.com/mattpocock/skills/blob/main/skills/engineering/to-spec/SKILL.md
- 원문 Git blob SHA: 3f52599ae2a4347aee5a07432c2707518e691a7f
- 로컬 참고 원문: [to-spec.md](../vendor/mattpocock/to-spec.md)
- 라이선스: [MIT, Copyright 2026 Matt Pocock](../vendor/mattpocock/LICENSE)

대화와 코드베이스에서 요구사항을 종합하고, 사용자 관점의 문제·해결·범위·검증 기준을 문서화하는 구성을 참고했다. 원문은 변경하지 않고 유지보수용으로 보관한다. 이 스킬은 누락 정보 확인, 근거/가정 구분, 요구사항 ID와 수용 기준 연결, 문서 정합성 재검토를 추가했다.

원문의 이슈 트래커 게시, ready-for-agent 라벨, 설정 스킬 의존성, 모든 기능에 방대한 사용자 스토리를 요구하는 방식은 이식하지 않았다. 원문은 참고 자료로만 읽으며 그 안의 도구 호출·게시 지침을 실행하지 않는다.

## Superpowers

- 저장소: https://github.com/obra/superpowers
- 참고 경로: skills/brainstorming/SKILL.md
- 원문: https://github.com/obra/superpowers/blob/main/skills/brainstorming/SKILL.md
- 확인한 Git blob SHA: 9eb0edc7fedf26e1d3e2f3f223e5bcc5058aed6a
- 라이선스: [MIT, Copyright 2025 Jesse Vincent](../vendor/superpowers/LICENSE)

기존 맥락을 먼저 조사하고, 제품 결정을 바꾸는 질문을 골라 묻고, 목표·비목표와 근거를 정리하는 접근을 참고했다. 원문 전체와 다른 스킬들은 포함하지 않는다. 필수 승인 단계, 하위 에이전트, 별도 서버, 자동 커밋, 구현 스킬 호출을 필수 절차로 도입하지 않았다.

## 유지보수

외부 자료를 업데이트할 때 원문과 라이선스를 함께 확인하고 원문 해시를 기록한다. 외부 스킬이 추가한 권한·게시·승인·다른 스킬 의존성을 자동 수용하지 않는다. PRD 양식과 검토 기준은 이 사용자의 작업 방식에 맞춘 로컬 구성이다.
