import assert from "node:assert/strict";
import { test } from "node:test";
import { scrubEvent, scrubBreadcrumb, InMemoryErrorReporter, SentryErrorReporter } from "../assets/error-reporter.ts";

test("scrubEvent removes personal data and keeps the internal user id", () => {
  const out = scrubEvent({
    message: "failed for kim@example.com with Bearer abcdefghijklmnop",
    user: { id: 42, email: "kim@example.com", ip_address: "1.2.3.4" },
    request: { url: "https://app.test/cb?token=SECRET123&x=1", cookies: "sid=1", headers: { authorization: "x" }, data: { card: "4111" } },
    extra: { password: "pw", nested: { apiKey: "k", note: "call 010" } },
  });
  const json = JSON.stringify(out);
  for (const leaked of ["kim@example.com", "abcdefghijklmnop", "SECRET123", "sid=1", "4111", '"pw"', '"k"', "1.2.3.4"]) assert.ok(!json.includes(leaked), leaked);
  assert.deepEqual(out.user, { id: "42" });
  assert.ok(json.includes("x=1"));
});

test("scrubBreadcrumb scrubs message and data", () => {
  const out = scrubBreadcrumb({ message: "login kim@example.com", data: { token: "t", path: "/a" } });
  assert.equal(out?.message, "login [email]");
  assert.deepEqual(out?.data, { token: "[filtered]", path: "/a" });
});

test("SentryErrorReporter maps the port to the SDK without personal data", () => {
  const calls: unknown[] = [];
  const fake = { captureException: (e: unknown, h: unknown) => { calls.push(["capture", e, h]); return "id"; },
                 setUser: (u: unknown) => calls.push(["user", u]), addBreadcrumb: (b: unknown) => calls.push(["crumb", b]) };
  const r = new SentryErrorReporter(fake);
  const err = new Error("boom");
  r.report(err, { feature: "checkout", operation: "pay", tags: { orderId: 7 } });
  r.setUser("u-1"); r.setUser(null);
  assert.deepEqual(calls[0], ["capture", err, { level: "error", tags: { orderId: 7, feature: "checkout", operation: "pay" } }]);
  assert.deepEqual(calls[1], ["user", { id: "u-1" }]);
  assert.deepEqual(calls[2], ["user", null]);
  const mem = new InMemoryErrorReporter(); mem.report(err, { feature: "f" }); assert.equal(mem.reports.length, 1);
});
