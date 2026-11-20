#!/bin/bash
set -e
cat > package.json <<'J'
{ "name": "shop", "private": true, "type": "module", "scripts": { "test": "node --test" } }
J
mkdir -p src/domain src/presentation test docs/prd
cat > src/domain/cart.js <<'J'
export function total(items) {
  return items.reduce((sum, item) => sum + item.price * item.qty, 0);
}
J
cat > src/presentation/CartPage.jsx <<'J'
import { total } from "../domain/cart.js";
export function CartPage({ items }) {
  return <section><h1>장바구니</h1><p>합계 {total(items)}원</p></section>;
}
J
cat > docs/prd/coupon.md <<'J'
# 장바구니 쿠폰 brief
## 문제
장바구니에서 쿠폰을 쓸 수 없다.
## 범위
- 장바구니 화면에 쿠폰 코드 입력란과 적용 버튼을 둔다.
- 유효한 쿠폰은 정률 할인을 적용해 합계에 반영한다.
## 비범위
- 쿠폰 발급, 중복 적용
## 요구사항
- REQ-001: 유효한 쿠폰 코드를 적용하면 합계에 rate만큼 정률 할인이 반영된다.
  - AC-001: 10000원 장바구니에 rate 0.1 쿠폰을 적용하면 합계가 9000원으로 표시된다.
- REQ-002: 없는 코드나 만료된 쿠폰은 거절하고 이유를 보여준다.
  - AC-002: 없는 코드를 적용하면 입력란 아래에 "사용할 수 없는 쿠폰입니다"가 보이고 합계는 그대로다.
- REQ-003: 적용 중에는 버튼을 비활성화해 중복 요청을 막는다.
  - AC-003: 적용 버튼을 연속으로 눌러도 요청은 한 번만 간다.
## 미결정
없음
J
cat > CLAUDE.md <<'J'
## 0. 이 프로젝트의 규칙
- 스택: Node.js 20, React(JSX), JavaScript(ESM), 패키지 매니저 npm
- 명령: 테스트 `npm test`
- ponytail: 사용 안 함
- ci: 없음
- commit-msg: 강제 안 함
- team-mode: 사용 — worktree.baseRef head
J
git init -q -b main && git -c user.email=t@t -c user.name=t add -A && git -c user.email=t@t -c user.name=t commit -qm "chore: 초기 구조"
