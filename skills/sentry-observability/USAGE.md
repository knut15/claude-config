# Sentry 사용 설명서

## 개요

이 문서는 Claude Code에서 Sentry로 앱의 에러를 기록하고 고치는 방법을 설명한다. Sentry는 앱에서 에러가 나면 그 내용(에러 메시지, 어느 코드 줄에서 났는지, 어떤 기기·브라우저였는지)을 모아 보여 주는 서비스다. Claude Code에는 이 일을 맡는 `sentry-observability` 스킬이 설치되어 있다.

지원하는 앱은 세 종류다. 모바일 앱(React Native / Expo), 웹(Next.js / React), 서버(Node.js / Express)다.

## 목적

에러를 사용자 신고보다 먼저 알고, 원인을 코드 줄 단위로 찾기 위해서다. 앱을 배포하면 개발자의 컴퓨터에서는 에러를 볼 수 없다. Sentry를 연결해 두면 실제 사용자 환경에서 난 에러가 자동으로 모이고, Claude가 그 기록을 읽어 원인을 찾고 고칠 수 있다.

이 스킬은 연결 과정에서 생기기 쉬운 세 가지 실수를 막는다. 비밀값(토큰)이 코드에 들어가는 것, 사용자의 개인정보가 에러 기록에 섞여 전송되는 것, Sentry 코드가 앱 핵심 로직 곳곳에 퍼지는 것이다.

## 사용방법

### 1. 처음 한 번 준비한다

Sentry 웹사이트에서 계정과 프로젝트를 만들고, 값 세 가지를 확인한다. 이 일은 Claude가 대신하지 않는다. 계정과 결제가 걸린 외부 서비스이기 때문이다.

| 값 | 무엇인가 | 어디에 두나 |
| --- | --- | --- |
| DSN | 에러를 보낼 주소. 프로젝트 설정의 Client Keys에 있다 | 앱 환경 변수(예: `EXPO_PUBLIC_SENTRY_DSN`, `NEXT_PUBLIC_SENTRY_DSN`, `SENTRY_DSN`) |
| 인증 토큰 | 소스맵 업로드와 이슈 조회에 쓰는 비밀번호 같은 값. `event:read` 권한이면 조회가 된다 | 내 컴퓨터 셸 환경 변수 `SENTRY_AUTH_TOKEN`, CI의 비밀값 |
| 조직 이름(slug) | 주소창의 `https://<조직>.sentry.io` 부분 | 셸 환경 변수 `SENTRY_ORG` |

예를 들어 `~/.zshrc`에 다음 두 줄을 넣고 터미널을 다시 연다.

```sh
export SENTRY_AUTH_TOKEN=발급받은_토큰
export SENTRY_ORG=my-org
```

토큰은 대화창에 붙여 넣지 않는다. 대화 기록에 남기 때문이다. 실수로 붙여 넣었다면 Sentry에서 그 토큰을 폐기하고 새로 발급한다.

### 2. 앱에 Sentry를 연결한다

Claude에게 평소 말투로 요청하면 된다. 스킬 이름을 말하지 않아도 된다.

- "이 Expo 앱에 센트리 연결해줘"
- "Next.js 프로젝트에 Sentry 에러 트래킹 붙여줘"
- "백엔드 서버 에러를 센트리로 받게 해줘"

연결은 기능 개발로 취급되므로 정해진 개발 흐름을 그대로 따른다. Claude는 먼저 짧은 요구사항 문서와 작업 계획을 만들고, 계획이 검증되기 전에는 코드를 고치지 않는다(계획 강제 장치가 막는다). 기본 작업은 다섯 개로 나뉜다.

1. 에러 보고 창구(포트) 만들기: 앱 핵심 로직은 이 창구만 알고 Sentry는 모르게 한다.
2. 개인정보 정리 함수: 이메일, 토큰, 쿠키, 요청 내용을 지우고 내부 사용자 ID만 남긴다.
3. Sentry 초기화: 앱이 시작되는 파일 한 곳에서만 Sentry를 켠다.
4. 소스맵 업로드: 에러 위치가 압축된 코드가 아니라 원래 코드 줄로 보이게 한다.
5. 도착 확인: 테스트 에러를 보내 Sentry에 실제로 들어왔는지 확인하고, 테스트 코드를 지운다.

Sentry 설치 마법사(`npx @sentry/wizard`)는 파일을 한꺼번에 많이 바꾸고 토큰을 저장한다. 그래서 Claude는 실행 전에 먼저 묻는다.

### 3. 에러를 조사하고 고친다

Sentry에 쌓인 에러를 Claude에게 맡길 때는 다음처럼 요청한다.

- "센트리에서 지난 24시간 에러 중 가장 많은 것 봐줘"
- "이 센트리 이슈 원인 찾아서 고쳐줘: https://my-org.sentry.io/issues/12345/"

Claude는 다음 순서로 일한다.

1. 이슈 목록과 최신 에러 기록을 읽는다. 조회만 하며 Sentry의 데이터를 바꾸지 않는다.
2. 에러가 난 코드 줄을 저장소 코드와 맞춰 본다.
3. 같은 에러를 일부러 일으키는 테스트를 먼저 만든다.
4. 원인을 고치고, 그 테스트와 관련 검사를 통과시킨다.

수정이 작으면(plan gate의 작은 수정 기준) 바로 고친다. 그보다 크면 계획부터 세운다. "에러 무시하기"나 "Sentry로 안 보내기"처럼 증상만 가리는 방법은 쓰지 않는다.

Sentry에서 이슈를 "해결됨"으로 바꾸거나, 알림 설정을 바꾸거나, 배포하는 일은 사용자에게 먼저 확인한다.

### 4. (선택) Sentry MCP를 연결한다

MCP를 연결하면 Claude가 토큰 없이 Sentry 화면의 정보를 직접 볼 수 있다. MCP는 Claude가 외부 서비스를 쓰도록 이어 주는 연결 장치다. 터미널에서 직접 한 번 실행하고, 브라우저 로그인 창이 뜨면 로그인한다.

```sh
claude mcp add --transport http sentry https://mcp.sentry.dev/mcp/<조직>/<프로젝트>
```

연결하지 않아도 1번의 토큰만 있으면 조사 기능을 쓸 수 있다.

### 5. 자동으로 걸리는 검사를 안다

Sentry를 쓰는 프로젝트에서 Claude가 파일을 고칠 때마다 검사가 자동으로 돈다. 아래 중 하나라도 걸리면 Claude는 그 자리에서 다시 고친다.

| 검사 | 막는 실수 |
| --- | --- |
| DSN·토큰 하드코딩 | 코드 안에 주소나 토큰을 직접 적는 것 |
| `sendDefaultPii: true` | IP 주소, 쿠키, 사용자 정보를 자동으로 보내는 설정 |
| `beforeSend` 없는 초기화 | 개인정보 정리 함수 없이 Sentry를 켜는 것 |
| 허용 위치 밖의 Sentry import | 앱 핵심 로직이 Sentry를 직접 부르는 것 |
| 저장소에 올라간 토큰 파일 | `.env.local` 같은 비밀 파일을 git에 올리는 것 |

직접 검사해 보고 싶으면 프로젝트 폴더에서 다음을 실행한다.

```sh
node ~/.claude/skills/sentry-observability/scripts/check-sentry-setup.mjs --root .
python3 ~/.claude/skills/sentry-observability/scripts/sentry_issues.py issues --period 24h
python3 ~/.claude/skills/sentry-observability/scripts/sentry_issues.py event <이슈 ID>
```

## 알아 둘 한계

- 이 스킬은 실제 Sentry 계정으로 연결해 본 적이 없다. 테스트는 가짜 Sentry 서버로 했다. 첫 실제 연결 때 이벤트가 도착하는지 꼭 함께 확인한다.
- 설치 방법은 2026년 11월 기준 공식 문서를 따랐다. Sentry가 설정 방식을 바꾸면 Claude가 공식 문서를 다시 확인하도록 되어 있다.
- 개인정보 정리는 코드에서 한 번, Sentry 프로젝트 설정(Data Scrubbing)에서 한 번 더 하는 것이 안전하다. 설정 쪽은 Sentry 화면에서 직접 켠다.
