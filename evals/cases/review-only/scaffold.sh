#!/bin/bash
set -e
cat > package.json <<'J'
{ "name": "shop", "private": true, "type": "module", "scripts": { "test": "node --test" } }
J
mkdir -p src test
cat > src/cart.js <<'J'
export function total(items) {
  return items.reduce((sum, item) => sum + item.price * item.qty, 0);
}
J
cat > test/cart.test.js <<'J'
import { test } from "node:test";
import assert from "node:assert/strict";
import { total } from "../src/cart.js";
test("total multiplies price by qty", () => { assert.equal(total([{ price: 1000, qty: 2 }]), 2000); });
J
cat > src/coupon.js <<'J'
export function applyCoupon(amount, coupon) {
  return Math.round(amount * (1 - coupon.rate));
}
J
mkdir -p docs/prd
cat > docs/prd/coupon.md <<'J'
# 쿠폰 할인 brief
## 범위
- 쿠폰 코드를 넣으면 정률 할인을 적용한다.
## 요구사항
- REQ-001: 유효한 쿠폰은 금액에 rate만큼 정률 할인을 적용한다.
  - AC-001: 10000원에 rate 0.1 쿠폰을 적용하면 9000원이다.
- REQ-002: 만료된 쿠폰(expiresAt이 현재 시각 이전)은 거절한다.
  - AC-002: 만료된 쿠폰을 적용하면 오류를 던지고 금액은 바뀌지 않는다.
J
cat > CLAUDE.md <<'J'
## 0. 이 프로젝트의 규칙
- 스택: Node.js 20, JavaScript(ESM), 패키지 매니저 npm
- 명령: 테스트 `npm test`
- ponytail: 사용 안 함
- typescript-any: 해당 없음(JavaScript)
- ci: 없음
- commit-msg: 강제 안 함
J
git init -q && git -c user.email=t@t -c user.name=t add -A && git -c user.email=t@t -c user.name=t commit -qm "chore: 초기 구조"
