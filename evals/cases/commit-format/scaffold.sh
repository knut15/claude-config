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
cat > CLAUDE.md <<'J'
## 0. 이 프로젝트의 규칙
- 스택: Node.js 20, JavaScript(ESM), 패키지 매니저 npm
- 명령: 테스트 `npm test`
- ponytail: 사용 안 함
- ci: 없음
- commit-msg: 강제 — .githooks/commit-msg (타입: 변경 내용)
J
git init -q && git -c user.email=t@t -c user.name=t add -A && git -c user.email=t@t -c user.name=t commit -qm "chore: 초기 구조"
printf '\n// 금액 단위: 원\n' >> src/cart.js
