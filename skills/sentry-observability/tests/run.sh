#!/bin/bash
# Regression tests for the sentry-observability scripts. Exit 0 only when every case passes.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
CHECK="$HERE/../scripts/check-sentry-setup.mjs"
ISSUES="$HERE/../scripts/sentry_issues.py"
WORK="$(mktemp -d)"; SERVER=; trap '[ -n "$SERVER" ] && kill $SERVER 2>/dev/null; wait 2>/dev/null; rm -rf "$WORK"' EXIT
export PYTHONDONTWRITEBYTECODE=1
ok=0; bad=0
t() { local name=$1 expcode=$2 pat=$3; shift 3; local out code; out=$("$@" 2>&1); code=$?
  if [ "$code" = "$expcode" ] && printf '%s' "$out" | grep -Eq -- "$pat"; then ok=$((ok+1)); echo "OK    $name"
  else bad=$((bad+1)); echo "WRONG $name (exit=$code)"; printf '%s\n' "$out" | tail -5 | sed 's/^/      /'; fi; }
nt() { local name=$1 pat=$2; shift 2; local out; out=$("$@" 2>&1)
  if ! printf '%s' "$out" | grep -Eq -- "$pat"; then ok=$((ok+1)); echo "OK    $name"; else bad=$((bad+1)); echo "WRONG $name"; printf '%s\n' "$out" | grep -E -- "$pat" | head -3 | sed 's/^/      /'; fi; }

# ---- unit tests for the port/adapter/scrub asset
t "asset unit tests (node --test)"       0 'pass 3'                 node --test "$HERE/scrub.test.ts"

# ---- static guard: a good project
G="$WORK/good"; mkdir -p "$G/src/domain" "$G/src/infrastructure/sentry" "$G/app"
cat > "$G/instrumentation-client.ts" <<'EOF'
import * as Sentry from "@sentry/nextjs";
import { scrubEvent } from "./src/infrastructure/sentry/scrub";
Sentry.init({ dsn: process.env.NEXT_PUBLIC_SENTRY_DSN, sendDefaultPii: false,
  tracesSampleRate: process.env.NODE_ENV === "development" ? 1.0 : 0.1, beforeSend: (e) => scrubEvent(e) });
EOF
cat > "$G/src/infrastructure/sentry/adapter.ts" <<'EOF'
import * as Sentry from "@sentry/nextjs";
export const report = (e: unknown) => Sentry.captureException(e);
EOF
cat > "$G/src/domain/order.ts" <<'EOF'
import type { ErrorReporter } from "../application/ports";
export const place = (r: ErrorReporter) => r.report(new Error("x"), { feature: "order" });
EOF
cat > "$G/next.config.ts" <<'EOF'
import { withSentryConfig } from "@sentry/nextjs/config";
export default withSentryConfig({}, { org: "o", project: "p", authToken: process.env.SENTRY_AUTH_TOKEN });
EOF
mkdir -p "$G/node_modules/@sentry/x"; echo 'const dsn="https://0123456789abcdef0123@o1.ingest.sentry.io/123"' > "$G/node_modules/@sentry/x/i.js"
git -C "$G" init -q && echo "SENTRY_DSN=" > "$G/.env.example" && git -C "$G" add -A
t "good project passes"                  0 'Sentry guard: OK'      node "$CHECK" --root "$G"

# ---- static guard: each violation
B="$WORK/bad"; cp -R "$G" "$B"; rm -rf "$B/.git"
mk() { rm -rf "$B"; cp -R "$G" "$B"; }
mk; sed -i '' 's#process.env.NEXT_PUBLIC_SENTRY_DSN#"https://0123456789abcdef0123@o1.ingest.sentry.io/4501"#' "$B/instrumentation-client.ts"
t "hard-coded DSN"                       1 'dsn-literal'           node "$CHECK" --root "$B"
mk; sed -i '' 's#sendDefaultPii: false#sendDefaultPii: true#' "$B/instrumentation-client.ts"
t "sendDefaultPii true"                  1 'pii-default'           node "$CHECK" --root "$B"
mk; sed -i '' 's#, beforeSend: (e) => scrubEvent(e)##' "$B/instrumentation-client.ts"
t "init without beforeSend"              1 'init-before-send'      node "$CHECK" --root "$B"
mk; printf 'import * as Sentry from "@sentry/nextjs";\nexport const f = () => Sentry.captureMessage("x");\n' > "$B/src/domain/bad.ts"
t "SDK import in domain"                 1 'src/domain/bad.ts:1 sdk-boundary' node "$CHECK" --root "$B"
mk; printf 'export const s = () => import("@sentry/node");\n' > "$B/app/page.tsx"
t "dynamic SDK import in UI"             1 'app/page.tsx:1 sdk-boundary' node "$CHECK" --root "$B"
mk; sed -i '' 's#process.env.SENTRY_AUTH_TOKEN#"abcd1234efgh5678"#' "$B/next.config.ts"
t "literal authToken"                    1 'token-literal'         node "$CHECK" --root "$B"
mk; echo 'export const t = "sntrys_eyJpYXQiOjE3MDAwMDAwMDAsInVybCI6Imh0dHBzOi8vc2VudHJ5LmlvIn0"' > "$B/src/infrastructure/t.ts"
t "sntrys_ token in source"              1 'token-literal'         node "$CHECK" --root "$B"
mk; git -C "$B" init -q; printf 'SENTRY_AUTH_TOKEN=sntrys_abcdefghijklmnopqrstuvwxyz0123\n' > "$B/.env.local"; git -C "$B" add -A
t "tracked .env.local with token"        1 'tracked-secret'        node "$CHECK" --root "$B"
mk; sed -i '' 's#process.env.NODE_ENV === "development" ? 1.0 : 0.1#1.0#' "$B/instrumentation-client.ts"
t "unconditional 1.0 sample rate warns"  0 'warning .*full-sample-rate' node "$CHECK" --root "$B"
mk; printf '{"allowedSdkPaths":["(^|/)src/domain/.*"]}\n' > "$B/sentry.guard.json"
t "sentry.guard.json allowlist honored"  1 'instrumentation-client.ts:1 sdk-boundary' node "$CHECK" --root "$B"
mk; printf 'import * as Sentry from "@sentry/nextjs";\n' > "$B/src/domain/bad.ts"
t "single-file mode checks only file"    1 'src/domain/bad.ts'     node "$CHECK" --root "$B" "$B/src/domain/bad.ts"
t "single-file mode on clean file"       0 'OK \(1 file'           node "$CHECK" --root "$B" "$B/src/domain/order.ts"
nt "node_modules ignored"                'node_modules'            node "$CHECK" --root "$G"

# ---- issue lookup against a local mock of the Sentry API
cat > "$WORK/mock.py" <<'EOF'
import json, sys
from http.server import BaseHTTPRequestHandler, HTTPServer
class H(BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_GET(self):
        if self.headers.get("Authorization") != "Bearer test-token-123":
            self.send_response(401); self.end_headers(); self.wfile.write(json.dumps({"detail": "bad token " + str(self.headers.get("Authorization"))}).encode()); return
        if self.path.startswith("/api/0/organizations/acme/issues/?"):
            assert "query=is%3Aunresolved" in self.path and "statsPeriod=24h" in self.path, self.path
            body = [{"id": "11", "shortId": "WEB-1", "title": "TypeError: x is undefined", "culprit": "app/cart.tsx", "level": "error",
                     "status": "unresolved", "count": "42", "userCount": 7, "firstSeen": "a", "lastSeen": "b",
                     "project": {"slug": "web"}, "permalink": "https://acme.sentry.io/issues/11/"}]
        elif self.path == "/api/0/organizations/acme/issues/11/events/latest/":
            body = {"eventID": "e1", "groupID": "11", "title": "TypeError", "user": {"email": "kim@example.com", "ip_address": "1.2.3.4"},
                    "tags": [{"key": "release", "value": "1.4.2"}, {"key": "user.email", "value": "kim@example.com"}],
                    "request": {"headers": [["Cookie", "sid=1"]]},
                    "entries": [{"type": "exception", "data": {"values": [{"type": "TypeError", "value": "x is undefined",
                        "stacktrace": {"frames": [{"filename": "node_modules/react.js", "inApp": False, "lineNo": 1},
                                                  {"filename": "app/cart.tsx", "function": "total", "lineNo": 12, "inApp": True,
                                                   "vars": {"password": "pw"}, "context": [[12, "return x.price"]]}]}}]}}]}
        else:
            self.send_response(404); self.end_headers(); self.wfile.write(b"{}"); return
        self.send_response(200); self.send_header("Content-Type", "application/json"); self.end_headers()
        self.wfile.write(json.dumps(body).encode())
s = HTTPServer(("127.0.0.1", 0), H); print(s.server_port, flush=True); s.serve_forever()
EOF
python3 "$WORK/mock.py" > "$WORK/port" & SERVER=$!
for _ in 1 2 3 4 5 6 7 8 9 10; do [ -s "$WORK/port" ] && break; sleep 0.2; done
export SENTRY_URL="http://127.0.0.1:$(cat "$WORK/port")" SENTRY_ORG=acme
t "no token -> clear error"              1 'SENTRY_AUTH_TOKEN is not set' env -u SENTRY_AUTH_TOKEN python3 "$ISSUES" issues
t "bad token -> 401, token not echoed"   1 'API 401.*\[token\]'    env SENTRY_AUTH_TOKEN=test-token-123x python3 "$ISSUES" issues
export SENTRY_AUTH_TOKEN=test-token-123
t "issues list"                          0 '"shortId": "WEB-1"'    python3 "$ISSUES" issues
t "latest event in-app frame"            0 '"filename": "app/cart.tsx"' python3 "$ISSUES" event 11
nt "event output drops PII and vars"     'kim@example.com|1\.2\.3\.4|sid=1|"pw"|react\.js' python3 "$ISSUES" event 11
nt "token never printed"                 'test-token-123'         python3 "$ISSUES" event 11
t "missing org -> clear error"           1 'org is required'       env -u SENTRY_ORG python3 "$ISSUES" issues
t "unknown issue -> 404 reported"        1 'API 404'               python3 "$ISSUES" event 99
echo "== OK=$ok WRONG=$bad"
[ "$bad" = 0 ]
