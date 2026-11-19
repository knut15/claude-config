# React Native 검증

React Native는 브라우저가 없으므로 검증을 두 단계로 나눈다. 렌더링 트리로 확인할 수 있는 것(토큰, 접근성 속성, 상태별 동작)은 Jest에서 자동으로 막고, 레이아웃과 외관은 시뮬레이터·기기 캡처로 확인한다.

## 1. 정적 검사: 토큰과 primitive

[eslint.design.mjs](../assets/eslint.design.mjs)가 `StyleSheet.create`와 `style={{...}}`의 보호 속성 literal(예: `color: '#f00'`, `paddingTop: 13`)과 제한 import(예: `react-native`의 `Button`, `TouchableOpacity`)를 막는다. 테마 파일은 `tokens.sources`, 공통 컴포넌트는 `components.library`에 넣어 제외한다. `padding: space.md`처럼 토큰을 참조하거나 `space.md * 2`처럼 계산한 값은 통과한다.

## 2. 상태별 렌더링 검사

[design-states.test.tsx](../assets/react-native/design-states.test.tsx)가 design.config.cjs의 `reactNative.cases`를 상태별로 렌더링한다. 각 케이스의 렌더링과 상태별 기대 동작은 프로젝트가 tests/design/design.fixtures.tsx에 작성한다([예시](../assets/react-native/design.fixtures.example.tsx)).

템플릿이 모든 케이스에 자동으로 확인하는 항목:

- `accessible` 요소(Pressable 등)에 role이 있다.
- 그 요소에 접근 가능한 이름이 있다. 자신의 라벨, 자식 텍스트, 자식 라벨 중 하나다. 스크린리더가 묶인 요소를 읽는 방식과 같다.
- `Text`가 `allowFontScaling={false}`로 큰 글자 설정을 막지 않는다.
- 크기를 명시한 터치 영역이 `reactNative.minTouchTarget`(기본 24pt, WCAG 2.2 AA) 이상이거나 `hitSlop`이 있다.

fixture의 `expect`에는 상태가 실제로 동작하는지 적는다. 접근성 상태 표시만 확인하면 부족하다. 예를 들어 비활성 버튼은 `toBeDisabled()`와 함께, 눌렀을 때 `onPress`가 호출되지 않는지도 확인한다. 표시만 비활성이고 실제로 눌리는 버튼을 잡기 위해서다.

설정에 있는 상태에 fixture가 없으면 그 케이스는 실패한다. 실행은 `jest --json --outputFile=<report>` 뒤 `node scripts/check-design-report.mjs <report>`로 필수 케이스 전체 통과를 확인한다.

## 3. Jest 환경

- 기존 Jest 설정을 재사용한다. React Native 0.8x 후반 버전은 Jest preset이 별도 패키지(`@react-native/jest-preset`)로 분리되어 `preset: 'react-native'`가 동작하지 않을 수 있다. 설치된 버전의 문서와 템플릿 프로젝트를 확인한다.
- Expo 프로젝트는 `jest-expo` preset을 사용한다.
- 테스트 렌더러에는 레이아웃 엔진이 없다. 실제 크기·잘림·겹침은 이 단계에서 판단하지 않는다.

## 4. 레이아웃과 시각 확인

계약에 적은 기기·글자 크기·테마 조합에서 실제 화면을 캡처하고 직접 연다.

- iOS 시뮬레이터: `xcrun simctl io booted screenshot <file>.png`. 큰 글자는 `xcrun simctl ui booted content_size extra-extra-large`, 다크 모드는 `xcrun simctl ui booted appearance dark`.
- Android 에뮬레이터: `adb exec-out screencap -p > <file>.png`. 큰 글자는 `adb shell settings put system font_scale 1.3`, 다크 모드는 `adb shell cmd uimode night yes`.
- 반복 흐름은 프로젝트에 Maestro나 Detox가 있으면 그 스크린샷 기능을 재사용한다. 새로 도입하려면 SKILL.md의 도입 전 확인을 따른다.
- 기준 이미지 비교를 쓰면 기기 모델·OS 버전·글자 크기·시간·데이터를 고정한다. 기기마다 기준 이미지를 따로 둔다.
- 확인할 항목: 긴 한글 줄바꿈, 큰 글자에서의 잘림, 노치·홈 인디케이터 영역(safe area), 키보드가 입력창을 가리는지, 다크 모드 대비.
- 스크린리더 읽기 순서와 포커스 이동은 VoiceOver·TalkBack으로 직접 확인한다. 자동 검사가 보장하지 않는다.

시뮬레이터·기기를 쓸 수 없으면 Jest 검사 결과와 함께 시각 확인을 수행하지 못했다고 보고한다.
