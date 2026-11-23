# 외부에서 받아 설치한 스킬

| 스킬 | 출처 | 버전 | 백업 방식 | 다시 설치 |
| --- | --- | --- | --- | --- |
| eli5 | [dreambigou/eli5](https://github.com/dreambigou/eli5) `skills/eli5` (MIT) | 커밋 `a766623` | git에 포함 | `skills/eli5/SOURCE.md` 참고 |
| archify | [tt-a1i/archify](https://github.com/tt-a1i/archify) `archify/` (Apache-2.0, 렌더러 MIT) | 태그 `v3.2.0` (커밋 `208acba`) | git에서 제외(17MB, 다시 받을 수 있음) | 아래 명령 |
| ponytail (원문만) | [DietrichGebert/ponytail](https://github.com/DietrichGebert/ponytail) `skills/ponytail/SKILL.md` (MIT) | 커밋 `96608e0` | git에 포함 (`implement-plan/vendor/ponytail`) | `implement-plan/references/ponytail.md` 참고 |
| tdd·implement (원문만) | [mattpocock/skills](https://github.com/mattpocock/skills) `skills/engineering/tdd/`, `skills/engineering/implement/` (MIT) | 커밋 `abeeaf9` | git에 포함 (`implement-plan/vendor/mattpocock`) | `implement-plan/references/verification.md` 참고 |

archify 다시 설치:

```bash
git clone --depth 1 --branch v3.2.0 --filter=blob:none --sparse https://github.com/tt-a1i/archify.git /tmp/archify-src
git -C /tmp/archify-src sparse-checkout set archify
cp -R /tmp/archify-src/archify ~/.claude/skills/archify
node ~/.claude/skills/archify/bin/archify.mjs doctor
```

archify는 업데이트 알림용으로 고정 manifest를 GET한다(다운로드·설치는 하지 않음). 끄려면 `ARCHIFY_UPDATE_CHECK_DISABLED=1`.
